defmodule Foreman.Connect.Runner do
  @moduledoc false

  alias Foreman.{Connect.Blueprint, Connect.Execution, Connect.RunnerCommands, Runs}

  @default_agent {"pi", ["--model", "openai-codex/gpt-6.2-sol"]}

  def prepare(opts, factory, offer) do
    ticket = offer["ticket"]

    with true <- Runs.valid_ticket_id?(ticket),
         {:ok, checkout} <- checkout(offer["checkout"]),
         {:ok, stage, worker} <- Blueprint.entry(factory),
         {:ok, command} <- agent_command(opts, factory.manifest, worker.frontmatter),
         {:ok, base} <- origin_head(opts, checkout),
         origin = "refs/remotes/origin/#{base}",
         {:ok, _} <-
           run(opts, checkout, "git", [
             "fetch",
             "--no-tags",
             "origin",
             "+refs/heads/#{base}:#{origin}"
           ]),
         {:ok, output} <-
           run(opts, checkout, "git", ["rev-parse", "--verify", "#{origin}^{commit}"]) do
      nonce = Base.encode16(:crypto.strong_rand_bytes(8), case: :lower)
      {name, branch} = Runs.launch_names(ticket, nonce)

      workspace = %{
        "worktree" => Path.join(checkout <> "-worktrees", name),
        "branch" => branch,
        "base_commit" => String.trim(output),
        "base_branch" => base,
        "terminals" => []
      }

      if Runs.valid_workspace?(workspace) do
        launch = %{"checkout" => checkout, "name" => name, "workspace" => workspace}

        {:ok, launch,
         {command,
          prompt(
            opts,
            factory,
            offer,
            checkout,
            workspace,
            stage,
            worker,
            root_role(factory, stage)
          ), stage}}
      else
        {:error, "Git did not return a commit for origin/#{base}."}
      end
    else
      false -> {:error, "The ticket ID cannot be used in a branch name."}
      {:error, _} = error -> error
    end
  end

  defp origin_head(opts, checkout) do
    with {:ok, output} <- run(opts, checkout, "git", ["ls-remote", "--symref", "origin", "HEAD"]),
         [branch] <-
           for(
             "ref: refs/heads/" <> line <- String.split(output, "\n"),
             [branch, "HEAD"] <- [String.split(line, "\t")],
             do: branch
           ),
         true <- Runs.valid_base_branch?(branch) do
      {:ok, branch}
    else
      _ -> {:error, "Could not determine origin's default branch."}
    end
  end

  def launch(opts, launch, offer, {invocation, prompt, stage}, permit_terminal) do
    %{"checkout" => checkout, "name" => name, "workspace" => workspace} = launch
    %{"worktree" => path, "branch" => branch, "base_commit" => pin} = workspace

    with {:tree, {:ok, _}} <-
           {:tree, run(opts, checkout, "git", ["worktree", "add", "-b", branch, path, pin])},
         {:permit, :ok} <- {:permit, permit_terminal.()},
         {:ok, terminal} <-
           start_terminal(
             opts,
             checkout,
             path,
             name,
             name,
             offer["ticket"],
             nil,
             invocation,
             prompt
           ) do
      {:ok, %{workspace | "terminals" => [terminal]}, stage}
    else
      {:tree, {:error, reason}} ->
        {:error, reason}

      {:permit, {:error, reason}} ->
        {:error, "Could not authorize terminal startup: #{inspect(reason)}."}

      {:error, _} = error ->
        error

      {:error, _, :no_terminal} = error ->
        error
    end
  end

  def launch_child(opts, factory, %{"workspace" => workspace, "execution" => execution}) do
    [child, parent | _] = execution["stack"]
    offer = execution["offer"]
    worker = factory.workers[child["worker"]]
    path = workspace["worktree"]
    checkout = Path.expand(offer["checkout"])

    with %{frontmatter: fields} <- worker,
         {:ok, invocation} <- agent_command(opts, factory.manifest, fields) do
      prompt = prompt(opts, factory, offer, checkout, workspace, child["path"], worker, :child)
      prompt = if child["revision"], do: prompt <> "\n" <> child["revision"], else: prompt

      start_terminal(
        opts,
        checkout,
        path,
        child["name"],
        Path.basename(path),
        offer["ticket"],
        parent["terminal"],
        invocation,
        prompt
      )
    else
      nil -> {:error, "The child worker is not in the loaded factory."}
      {:error, _} = error -> error
    end
  end

  defp start_terminal(opts, checkout, path, name, space, ticket, parent, {program, args}, prompt) do
    parent_args = if parent, do: ["--parent", parent], else: ["--no-parent"]
    extra_args = opts |> Keyword.get(:agent_args, %{}) |> Map.get(program, [])

    arguments =
      ["run", "--json", "--bg", "--no-notify", "--name", name, "--cwd", path] ++
        parent_args ++
        labels(name, space, ticket, opts) ++
        ["--", program | args] ++
        extra_args ++ [prompt]

    with {:ok, output} <- command(opts, checkout, "hc", arguments),
         {:ok, %{"address" => terminal, "state" => "live", "name" => ^name, "cwd" => ^path}} <-
           JSON.decode(output),
         true <- local_terminal?(terminal) do
      {:ok, terminal}
    else
      {:error, :enoent, _} -> {:error, "Could not find hc.", :no_terminal}
      {:error, status, output} -> failure("hc run", status, output)
      _ -> {:error, "Herdr did not return a live local terminal."}
    end
  end

  def child_attempt(opts, cwd, record) do
    [child | _] = record["execution"]["stack"]
    find_attempt(opts, cwd, child["name"], record["workspace"]["worktree"])
  end

  def deliver(opts, cwd, notice) do
    %{"terminal" => terminal, "id" => id, "message" => message, "attempted" => attempted} = notice
    label = if attempted, do: "Reminder of the same notice", else: "Foreman notice"
    text = "#{label} #{JSON.encode!(id)} (act only once per notice ID): #{message}"
    result(run(opts, cwd, "hc", ["send", "--json", terminal, text]))
  end

  def rollback(opts, %{"checkout" => repo, "name" => name, "workspace" => workspace}, terminal?) do
    path = workspace["worktree"]
    branch = "refs/heads/" <> workspace["branch"]

    with :ok <- if(terminal?, do: end_attempt(opts, repo, name, path), else: :ok),
         {:ok, listing} <- run(opts, repo, "git", ["worktree", "list", "--porcelain", "-z"]),
         :ok <- remove_tree(opts, repo, path, branch, listing),
         {:ok, refs} <- run(opts, repo, "git", ["for-each-ref", "--format=%(refname)", branch]),
         :ok <- remove_branch(opts, repo, branch, workspace["base_commit"], refs) do
      # The daemon may have accepted the launch before the hc client died.
      # Check again after removing its cwd, which also prevents any later spawn.
      if terminal?, do: end_attempt(opts, repo, name, path), else: :ok
    end
  end

  # An unsuccessful hc run may have registered a terminal. Require the token,
  # name and cwd before killing a terminal not yet in the workspace snapshot.
  defp end_attempt(opts, repo, name, path) do
    with {:ok, terminals} <- find_attempt(opts, repo, name, path),
         do: end_terminals(opts, terminals, repo)
  end

  defp find_attempt(opts, repo, name, path) do
    with {:ok, output} <-
           run(opts, repo, "hc", ["ls", "--json", "--label", "foreman.launch=#{name}"]),
         {:ok, %{"terminals" => entries}} when is_list(entries) <- JSON.decode(output) do
      terminals =
        for %{"name" => ^name, "cwd" => ^path, "address" => terminal} <- entries, do: terminal

      if Enum.all?(terminals, &local_terminal?/1),
        do: {:ok, Enum.uniq(terminals)},
        else: {:error, "Herdr returned a non-local terminal."}
    else
      {:error, reason} when is_binary(reason) -> {:error, reason}
      _ -> {:error, "Could not read Herdr's terminal list."}
    end
  end

  def saved_terminals(opts, cwd, record) do
    known = record["workspace"]["terminals"] || []

    attempt =
      case record["launch"] do
        %{"terminal_requested" => true, "name" => name, "workspace" => %{"worktree" => path}} ->
          find_attempt(opts, cwd, name, path)

        _ ->
          if Execution.child_effect(record) == :find_child,
            do: child_attempt(opts, cwd, record),
            else: {:ok, []}
      end

    with {:ok, extra} <- attempt, do: {:ok, Enum.uniq(known ++ extra)}
  end

  # Herdr kills dependent children when their parent ends. Its kill API has no
  # non-cascading mode, so refuse if the live listing shows another run's child.
  def check_saved_terminal_children(_opts, _cwd, [], _owned), do: :ok

  def check_saved_terminal_children(opts, cwd, parents, owned) do
    with {:ok, output} <- run(opts, cwd, "hc", ["ls", "--json"]),
         {:ok, %{"terminals" => entries}} when is_list(entries) <- JSON.decode(output) do
      child =
        Enum.find(entries, fn
          %{"parent" => parent, "address" => address} ->
            parent in parents and address not in owned

          _ ->
            false
        end)

      case child do
        nil ->
          :ok

        %{"parent" => parent, "address" => address} ->
          {:error,
           "Herdr terminal #{address} is a child of #{parent} but is not part of this run."}
      end
    else
      {:error, reason} when is_binary(reason) -> {:error, reason}
      _ -> {:error, "Could not read Herdr's terminal list."}
    end
  end

  def terminal_status(opts, cwd, terminal) do
    case agent_status(opts, cwd, terminal) do
      {:done, _, _} -> :live
      status -> status
    end
  end

  def quiet_notice(opts, cwd, source, expected, target, text) do
    if agent_status(opts, cwd, source) == expected,
      do: result(run(opts, cwd, "hc", ["send", "--json", target, text])),
      else: :changed
  end

  def agent_status(opts, cwd, terminal) do
    if local_terminal?(terminal) do
      case command(opts, cwd, "hc", ["get", "--json", terminal]) do
        {:ok, output} ->
          case JSON.decode(output) do
            {:ok, %{"address" => ^terminal, "state" => "finished"}} ->
              :ended

            {:ok,
             %{
               "address" => ^terminal,
               "state" => "live",
               "status" => %{"state" => "done"},
               "turn" => turn,
               "status_ms" => timestamp
             }}
            when is_integer(turn) and is_integer(timestamp) ->
              {:done, turn, timestamp}

            {:ok, %{"address" => ^terminal, "state" => "live"}} ->
              :live

            _ ->
              :unknown
          end

        {:error, 3, output} ->
          case JSON.decode(output) do
            {:ok, %{"error" => %{"kind" => "not_found"}}} -> :ended
            _ -> :unknown
          end

        {:error, :timeout, _} ->
          :timeout

        _ ->
          :unknown
      end
    else
      :unknown
    end
  end

  def end_terminals(opts, terminals, cwd) do
    Enum.reduce_while(terminals, :ok, fn terminal, :ok ->
      case end_terminal(opts, terminal, cwd) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp end_terminal(opts, terminal, cwd) do
    if local_terminal?(terminal) do
      case command(opts, cwd, "hc", ["kill", "--json", terminal]) do
        {:ok, _} ->
          :ok

        {:error, status, output} when status in [3, 11] ->
          case JSON.decode(output) do
            {:ok, %{"error" => %{"kind" => kind}}} when kind in ["not_found", "finished"] -> :ok
            _ -> failure("hc kill", status, output)
          end

        {:error, status, output} ->
          failure("hc kill", status, output)
      end
    else
      {:error, "Not a local Herdr terminal: #{inspect(terminal)}."}
    end
  end

  defp local_terminal?(address),
    do: is_binary(address) and Regex.match?(~r/\At[a-z0-9]+\z/, address)

  defp remove_tree(opts, repo, path, branch, listing) do
    entries = String.split(listing, <<0, 0>>, trim: true)

    case Enum.find(entries, &String.starts_with?(&1, "worktree #{path}\0")) do
      nil ->
        # The path is unique to the persisted attempt. A dying Git can leave
        # it behind before its worktree registration is visible.
        case File.rm_rf(path) do
          {:ok, _} -> :ok
          {:error, reason, _} -> {:error, "Could not remove partial worktree: #{reason}."}
        end

      entry ->
        if "branch #{branch}" in String.split(entry, <<0>>) do
          result(run(opts, repo, "git", ["worktree", "remove", "--force", path]))
        else
          {:error, "Worktree #{path} no longer belongs to the launch branch."}
        end
    end
  end

  defp remove_branch(opts, repo, branch, pin, refs) do
    if branch in String.split(refs, "\n", trim: true),
      do: result(run(opts, repo, "git", ["update-ref", "-d", branch, pin])),
      else: :ok
  end

  defp result({:ok, _}), do: :ok
  defp result(error), do: error

  defp checkout(path) do
    if Path.type(path) == :absolute and path != "/" and not String.contains?(path, <<0>>),
      do: {:ok, Path.expand(path)},
      else: {:error, "The offered checkout must be an absolute repository path."}
  end

  defp labels(name, space, ticket, opts) do
    (Keyword.get(opts, :labels, []) ++
       ["ticket=#{ticket}", "herdr.space=#{space}", "foreman.launch=#{name}"])
    |> Enum.flat_map(&["--label", &1])
  end

  defp agent_command(opts, manifest, fields) do
    {default_program, default_args} = Keyword.get(opts, :agent_command, @default_agent)
    defaults = manifest["workerDefaults"] || manifest["agentDefaults"] || %{}
    inherited = defaults["harness"] || %{}
    overrides = fields["harness"] || %{}
    harness = Map.merge(inherited, Map.reject(overrides, fn {_, value} -> is_nil(value) end))
    model = fields["model"] || harness["model"] || defaults["model"]

    case {harness["type"], model} do
      {nil, nil} ->
        {:ok, {default_program, default_args}}

      {nil, model} ->
        {:ok, {default_program, replace_model(default_args, model)}}

      {"pi", model} ->
        {:ok, {"pi", replace_model([], model || "openai-codex/gpt-6.2-sol")}}

      {type, model} when type in ["claude", "claude-code"] ->
        {:ok, {"claude", replace_model([], model || "sonnet")}}

      {type, _} ->
        {:error, "Cannot start a worker with harness #{inspect(type)}."}
    end
  end

  defp replace_model(["--model", _ | rest], ""), do: rest
  defp replace_model(["--model", _ | rest], model), do: ["--model", model | rest]
  defp replace_model([arg | rest], model), do: [arg | replace_model(rest, model)]
  defp replace_model([], ""), do: []
  defp replace_model([], model), do: ["--model", model]

  defp root_role(factory, stage) do
    root = Blueprint.root_worker(factory)

    case Blueprint.stage(factory, stage) do
      %{"worker" => worker} when worker != root -> :waiting_root
      _ -> :root
    end
  end

  defp role_instructions(:waiting_root, cli, base),
    do:
      "Foreman starts the initial child for you. Wait for its result before moving on.\n" <>
        role_instructions(:root, cli, base)

  defp role_instructions(:root, cli, base),
    do: """
    Use `#{cli} done '<summary>'` at a blueprint exit. If the work needs merging,
    push this run's branch and open a pull request into #{base} in its origin repo first.
    Make sure the pull request head matches this worktree's HEAD. Foreman checks the
    branch, asks for approval of that exact commit in Docket, and handles the merge.
    Name the project's required checks as separate quoted shell commands after the summary,
    for example `#{cli} done '<summary>' 'mix precommit'`. Foreman runs them at the exact
    pull request head in a clean worktree; do not edit until it returns control.
    Wait for Foreman without editing; it will finish the run or tell you what needs attention.
    If a sent-back pull request restarts a child, wait for that child's result before editing.
    """

  defp role_instructions(:child, cli, _base),
    do: """
    Work only within your initial stage. At its exit, use `#{cli} done '<summary>'`;
    Foreman ends this terminal and gives your result to the parent, not Docket.
    Use `#{cli} ask-lead '<question>'` to ask your lead about files, publishing or who edits what.
    You can keep working or wait. You are the only worker who may edit while you own the active stage.
    """

  defp prompt(opts, factory, offer, checkout, workspace, stage, worker, role) do
    cli = opts |> Keyword.get(:agent_cli, "foreman") |> shell_word()

    path_note =
      if opts[:agent_cli],
        do: "Use the full path shown here, not a bare `foreman` command.\n",
        else: ""

    """
    Foreman run #{offer["run"]}: #{offer["ticket"]} — #{offer["title"]}
    Project: #{offer["project"]}
    Checkout: #{checkout}
    Worktree: #{workspace["worktree"]}
    Branch: #{workspace["branch"]} (base #{workspace["base_commit"]})
    Initial stage: #{if stage == [], do: "root", else: Enum.join(stage, "/")}

    Worker instructions:
    #{String.trim(worker.prompt)}

    Factory blueprint (stage routes, ownership and gates):
    #{JSON.encode!(factory.manifest["blueprint"])}

    Ticket:
    #{offer["body"]}

    Manage this run from this terminal with `#{cli} stage <stage/path>`,
    `#{cli} ask question '<question>'` or `#{cli} ask pictures <choices.json>`.
    If you cannot continue, use `#{cli} abort '<reason>'` to stop the run.
    #{path_note}#{role_instructions(role, cli, Runs.base_branch(workspace))}
    Stop editing before entering a stage owned by a different worker: Foreman starts a child.
    Do not edit the worktree while your child runs.
    You may edit again only after Foreman returns the child's result.
    Then choose the outgoing route from that stage.
    Answer your child's routine questions yourself with `#{cli} answer-child <question-id> '<answer>'`.
    Only send a question to the owner when the owner has a real choice to make.
    If your child is active, tell it to use `#{cli} ask question` for that choice.
    Wait for Foreman's owner answer after asking; act only once per notice ID.
    Do not use Docket directly, start child agents yourself, bypass a gate,
    or merge from this terminal.
    """
  end

  defp shell_word(path) do
    if Regex.match?(~r{\A[a-zA-Z0-9/._-]+\z}, path),
      do: path,
      else: "'" <> String.replace(path, "'", "'\"'\"'") <> "'"
  end

  def run(opts, cwd, program, args, on_timeout \\ &{:error, &1}) do
    action = "#{program} #{List.first(Enum.drop_while(args, &String.starts_with?(&1, "--")))}"

    case command(opts, cwd, program, args) do
      {:ok, _} = ok -> ok
      {:error, :timeout, _} -> on_timeout.("#{action} timed out.")
      {:error, status, output} -> failure(action, status, output)
    end
  end

  def shell(opts, cwd, text, timeout) do
    case shell_result(opts, cwd, text, timeout) do
      {:ok, _} ->
        :ok

      {:error, status, output} ->
        result = if status == :timeout, do: "timed out", else: "failed (#{status})"
        {:error, String.trim("#{inspect(text)} #{result}. #{output_tail(output)}")}
    end
  end

  def shell_result(opts, cwd, text, timeout) do
    {module, arg} = Keyword.get(opts, :commands, {RunnerCommands.System, nil})

    arg =
      if module == RunnerCommands.System, do: Keyword.put(arg || [], :timeout, timeout), else: arg

    module.run(arg, "sh", ["-c", text], cwd)
  end

  def output_tail(output),
    do: output |> String.replace_invalid() |> String.trim() |> String.slice(-500..-1//1)

  def command(opts, cwd, program, args) do
    {module, arg} = Keyword.get(opts, :commands, {RunnerCommands.System, nil})
    module.run(arg, program, args, cwd)
  end

  defp failure(command, :timeout, _output), do: {:error, "#{command} timed out."}
  defp failure(_command, :missing_timeout, _output), do: {:error, "Could not find timeout."}

  defp failure(command, status, output) do
    detail =
      if String.valid?(output),
        do: output |> String.trim() |> String.slice(0, 300),
        else: "non-UTF-8 output"

    {:error, String.trim("#{command} failed (#{status}). #{detail}")}
  end
end
