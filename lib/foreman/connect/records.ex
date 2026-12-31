defmodule Foreman.Connect.Records do
  @moduledoc false
  alias Foreman.Connect.{PullRequest, RecordsCheckout, RecordsGate, Runner}

  def workspace(record) do
    token = RecordsGate.gate(record)["token"]
    checkout = Path.expand(record["execution"]["offer"]["checkout"])

    %{
      checkout: checkout,
      base: Foreman.Runs.base_branch(record["workspace"]),
      branch: "chore/#{record["ticket"]}-records",
      tree: Path.join(checkout <> "-worktrees", "records-#{token}"),
      token: token
    }
  end

  def snapshot(opts, record, excluded) do
    ws = workspace(record)
    git = git(opts, ws.checkout)

    with true <- Regex.match?(~r/\Arefs\/heads\/chore\/[a-z0-9][a-z0-9.-]*-records\z/, ref(ws)),
         {:ok, root} <- git.(["rev-parse", "--show-toplevel"]),
         true <- String.trim_trailing(root, "\n") == ws.checkout,
         {:ok, candidates} <- candidates(opts, ws.checkout, excluded) do
      case {File.lstat(ws.tree), candidates} do
        {{:error, :enoent}, []} -> :empty
        {_, _} -> snapshot(opts, ws, candidates, record["merge"]["merge_commit"], git)
      end
    else
      false -> {:error, "Records require a valid ticket ID and the project checkout's root path."}
      error -> error
    end
  end

  defp candidates(opts, checkout, excluded) do
    with {:ok, output} <-
           git(opts, checkout).([
             "status",
             "--porcelain=v1",
             "-z",
             "--no-renames",
             "--untracked-files=all",
             "--",
             "tickets/",
             "builds/"
           ]) do
      paths =
        for <<status::binary-size(2), " ", path::binary>> <- split(output),
            status not in ~w(DD AU UD UA DU AA UU),
            valid_path?(path),
            owner(path) not in excluded,
            do: path

      {:ok, Enum.uniq(paths)}
    end
  end

  defp snapshot(opts, ws, candidates, work_merge, git) do
    with :ok <- ensure_tree(opts, ws, work_merge, git),
         {:ok, head} <- oid(git(opts, ws.tree).(["rev-parse", "HEAD"])),
         {:ok, message} <- git(opts, ws.tree).(["show", "-s", "--format=%B", head]) do
      if String.trim(message) == commit_message(ws) do
        with {:ok, paths} <- changes(opts, ws.tree, head), do: {:ok, head, paths}
      else
        commit(opts, ws, candidates, head)
      end
    end
  end

  defp ensure_tree(opts, ws, work_merge, git) do
    case File.lstat(ws.tree) do
      {:error, :enoent} ->
        origin = "refs/remotes/origin/#{ws.base}"

        with {:ok, _} <-
               git.([
                 "fetch",
                 "--no-tags",
                 "--no-write-fetch-head",
                 "origin",
                 "+refs/heads/#{ws.base}:#{origin}"
               ]),
             {:ok, base} <- oid(git.(["rev-parse", origin])),
             {:ok, _} <- git.(["merge-base", "--is-ancestor", work_merge, base]),
             {:ok, _} <- git.(["worktree", "add", "--detach", ws.tree, base]),
             do: :ok

      {:ok, %{type: :directory}} ->
        if own_tree?(opts, ws), do: :ok, else: {:error, "The records worktree path is occupied."}

      _ ->
        {:error, "The records worktree path is unavailable."}
    end
  end

  defp commit(opts, ws, candidates, head) do
    git = git(opts, ws.tree)

    with {:ok, _} <- git.(["read-tree", head]),
         {:ok, dir} <- git.(["rev-parse", "--absolute-git-dir"]),
         {:ok, drift} <-
           git(opts, ws.checkout).([
             "diff",
             "--name-only",
             "--no-renames",
             "-z",
             "HEAD",
             head,
             "--",
             "tickets/",
             "builds/"
           ]),
         :ok <-
           stage(
             opts,
             ws,
             candidates,
             split(drift),
             Path.join(String.trim_trailing(dir, "\n"), "foreman-record")
           ),
         {:ok, paths} <- git.(["diff", "--cached", "--name-only", "-z", "--no-renames", head]) do
      case split(paths) do
        [] ->
          :empty

        paths ->
          if Enum.all?(paths, &(&1 in candidates)) do
            with {:ok, _} <- git.(["commit", "--no-gpg-sign", "-m", commit_message(ws)]),
                 {:ok, pin} <- oid(git.(["rev-parse", "HEAD"])),
                 {:ok, paths} <- changes(opts, ws.tree, pin),
                 do: {:ok, pin, paths}
          else
            {:error, "The records index contains paths outside the snapshot."}
          end
      end
    end
  end

  defp stage(opts, ws, paths, drift, tempfile) do
    git = git(opts, ws.tree)

    Enum.reduce_while(paths, :ok, fn path, :ok ->
      result =
        with :yes <- included(opts, ws.checkout, path),
             {:ok, bytes, mode} <- RecordsCheckout.read(ws.checkout, path),
             :ok <- File.write(tempfile, bytes),
             {:ok, blob} <- oid(git.(["hash-object", "-w", "--no-filters", "--", tempfile])),
             :ok <- safe_to_stage(git, drift, path, mode, blob, ws.base),
             {:ok, _} <- git.(["update-index", "--add", "--cacheinfo", "#{mode},#{blob},#{path}"]) do
          :ok
        else
          :no -> :ok
          :skip -> :ok
          error -> error
        end

      case result do
        :ok -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, "Could not snapshot #{inspect(path)}: #{reason}"}}
      end
    end)
  end

  defp safe_to_stage(git, drift, path, mode, blob, base) do
    if path in drift do
      expected = "#{mode} #{blob} 0\t#{path}" <> <<0>>

      case git.(["ls-files", "--stage", "-z", "--", path]) do
        {:ok, ^expected} ->
          :ok

        _ ->
          {:error,
           "origin/#{base} also changed this path; reconcile it in the project checkout first."}
      end
    else
      :ok
    end
  end

  defp commit_message(ws), do: "Save ticket records (foreman #{ws.token})"

  def publish(opts, record) do
    ws = workspace(record)
    pin = RecordsGate.gate(record)["pin"]
    run = commands(opts, ws.tree)

    with {:ok, repo} <- PullRequest.origin_repository(run),
         :ok <- push(opts, ws, pin),
         {:ok, ^repo, target, state} <- PullRequest.records_target(run, branches(ws), pin) do
      case {target, state} do
        {nil, nil} -> open(run, ws, pin, repo)
        {target, "OPEN"} -> {:ok, target}
        _ -> {:error, "The records pull request is already closed."}
      end
    end
  end

  defp open(run, ws, pin, repo) do
    # Discover again even if the write returned an error. The forge may have created the PR.
    created =
      run.("gh", [
        "pr",
        "create",
        "--repo",
        "github.com/#{repo}",
        "--base",
        ws.base,
        "--head",
        ws.branch,
        "--title",
        "Save docket records",
        "--body",
        "Save ticket and build records from the project checkout."
      ])

    case PullRequest.records_target(run, branches(ws), pin) do
      {:ok, ^repo, target, "OPEN"} -> {:ok, target}
      _ when elem(created, 0) == :error -> created
      _ -> {:error, "GitHub did not confirm creation of the records pull request."}
    end
  end

  defp push(opts, ws, pin) do
    git = git(opts, ws.tree)

    with true <- own_tree?(opts, ws),
         {:ok, ^pin} <- oid(git.(["rev-parse", "HEAD"])),
         {:ok, remote} <- remote_ref(git, ws) do
      case remote do
        ^pin ->
          :ok

        nil ->
          with {:ok, _} <- git.(push_args(ws, "", "#{pin}:#{ref(ws)}")), do: :ok

        _ ->
          {:error, "The records branch already exists at another commit; left it alone."}
      end
    else
      {:error, _} = error -> error
      _ -> {:error, "The records worktree does not match the saved commit."}
    end
  end

  def merge(opts, record, action, delay, permit) do
    ws = workspace(record)
    target = RecordsGate.gate(record)["target"]

    cmd = fn
      "gh", ["api" | _] = args ->
        Runner.run(opts, ws.checkout, "gh", args, &{:verify_later, &1})

      program, args ->
        commands(opts, ws.checkout).(program, args)
    end

    case action do
      :merge -> PullRequest.check_records(cmd, branches(ws), target, delay, permit)
      :verify -> PullRequest.verify(cmd, branches(ws), target, delay)
    end
  end

  def cleanup(opts, record) do
    ws = workspace(record)
    gate = RecordsGate.gate(record)
    pin = gate["pin"]
    git = git(opts, ws.checkout)

    pull = if pin && !gate["merged"], do: close(opts, ws, gate), else: :ok
    branch = if pin, do: delete_branch(git, ws, pin), else: :ok
    tree = remove_tree(opts, ws, git)
    parked = if gate["merged"], do: RecordsCheckout.retire(opts, record), else: :ok

    for {:error, reason} <- [pull, branch, tree, parked], do: reason
  end

  defp close(opts, ws, gate) do
    run = commands(opts, ws.checkout)

    if gate["target"] do
      PullRequest.close_records(run, branches(ws), gate["target"])
    else
      case PullRequest.records_target(run, branches(ws), gate["pin"]) do
        {:ok, _, target, "OPEN"} -> PullRequest.close_records(run, branches(ws), target)
        {:ok, _, _, _} -> :ok
        error -> error
      end
    end
  end

  defp branches(ws), do: {ws.branch, ws.base}

  defp delete_branch(git, ws, pin) do
    case remote_ref(git, ws) do
      {:ok, ^pin} ->
        with {:ok, _} <- git.(push_args(ws, pin, ":#{ref(ws)}")), do: :ok

      {:ok, nil} ->
        :ok

      {:ok, _} ->
        {:error, "The records branch moved; left it alone."}

      error ->
        error
    end
  end

  defp remove_tree(opts, ws, git) do
    case File.lstat(ws.tree) do
      {:error, :enoent} ->
        :ok

      _ ->
        if own_tree?(opts, ws) do
          with {:ok, _} <- git.(["worktree", "remove", "--force", ws.tree]), do: :ok
        else
          {:error, "Could not identify the records worktree at #{ws.tree}; left it alone."}
        end
    end
  end

  defp own_tree?(opts, ws) do
    with {:ok, %{type: :directory}} <- File.lstat(ws.tree),
         {:ok, %{type: :regular}} <- File.lstat(Path.join(ws.tree, ".git")),
         {:ok, worktrees} <- git(opts, ws.checkout).(["worktree", "list", "--porcelain", "-z"]),
         [_, <<"HEAD ", _::binary>>, "detached" | _] <-
           Enum.drop_while(split(worktrees), &(&1 != "worktree #{ws.tree}")) do
      true
    else
      _ -> false
    end
  end

  defp remote_ref(git, ws) do
    ref = ref(ws)

    case git.(["ls-remote", "--refs", "origin", ref]) do
      {:ok, ""} ->
        {:ok, nil}

      {:ok, output} ->
        case String.split(output, ["\t", "\n"], trim: true) do
          [pin, ^ref] -> oid({:ok, pin})
          _ -> {:error, "Could not identify the remote records branch."}
        end

      error ->
        error
    end
  end

  def changes(opts, cwd, pin) do
    with {:ok, out} <-
           git(opts, cwd).([
             "diff-tree",
             "--no-commit-id",
             "--no-renames",
             "-r",
             "--name-status",
             "-z",
             "#{pin}^",
             pin
           ]) do
      entries = split(out) |> Enum.chunk_every(2)

      if Enum.all?(entries, fn
           [status, path] when status in ~w(A M) -> valid_path?(path)
           _ -> false
         end),
         do: {:ok, Enum.map(entries, &List.last/1)},
         else: {:error, "The records commit contains non-record paths or non-file changes."}
    end
  end

  defp ref(ws), do: "refs/heads/#{ws.branch}"

  defp push_args(ws, expected, refspec),
    do: [
      "push",
      "--no-follow-tags",
      "--no-recurse-submodules",
      "--force-with-lease=#{ref(ws)}:#{expected}",
      "origin",
      refspec
    ]

  def owner(path) do
    case String.split(path, "/") do
      ["tickets", file] ->
        if String.ends_with?(file, ".md"), do: String.replace_suffix(file, ".md", "")

      ["builds", id, _ | _] ->
        id

      _ ->
        nil
    end
  end

  defp valid_path?(path) do
    String.valid?(path) and
      Enum.all?(String.split(path, "/"), &(&1 not in ["", ".", "..", ".git"])) and
      case String.split(path, "/") do
        [kind, _ | _] when kind in ~w(tickets builds) -> true
        _ -> false
      end
  end

  def included(opts, cwd, path) do
    case Runner.command(opts, cwd, "git", ["check-ignore", "--no-index", "-q", "--", path]) do
      {:ok, _} -> :no
      {:error, 1, _} -> :yes
      _ -> {:error, "Git could not check ignore rules."}
    end
  end

  defp split(bytes), do: :binary.split(bytes, <<0>>, [:global, :trim_all])

  defp oid({:ok, output}) do
    value = String.trim(output)

    if PullRequest.valid_oid?(value),
      do: {:ok, value},
      else: {:error, "Git did not return a commit or object ID."}
  end

  defp oid(error), do: error

  def git(opts, cwd), do: &commands(opts, cwd).("git", &1)

  defp commands(opts, cwd) do
    fn
      "git", args ->
        Runner.run(opts, cwd, "git", [
          "--no-optional-locks",
          "--no-replace-objects",
          "--literal-pathspecs",
          "-c",
          "core.hooksPath=/dev/null" | args
        ])

      program, args ->
        Runner.run(opts, cwd, program, args)
    end
  end
end
