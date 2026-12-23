defmodule Foreman.Runner.Commands do
  @moduledoc false

  alias Foreman.Command

  def repos(opts) do
    cwd = Keyword.fetch!(opts, :cwd)

    with {:ok, rows} when is_list(rows) <-
           dispatch(opts, cwd, "ready-repos.py", [Keyword.fetch!(opts, :discovery_root)]) do
      Enum.reduce_while(rows, {:ok, []}, fn
        %{"tracker" => "files", "repo" => repo}, {:ok, paths} when is_binary(repo) ->
          # ready-repos also walks legacy and unregistered checkouts.
          if File.regular?(Path.join(repo, "docket.toml")) do
            case docket(opts, repo, ["repo", "status", "--json"]) do
              {:ok, %{"status" => "Added"}} -> {:cont, {:ok, [repo | paths]}}
              {:ok, %{"status" => status}} when is_binary(status) -> {:cont, {:ok, paths}}
              error -> {:halt, {:error, {:repo_status, repo, error}}}
            end
          else
            {:cont, {:ok, paths}}
          end

        %{"tracker" => "untracked"}, acc ->
          {:cont, acc}

        _, _ ->
          {:halt, {:error, :bad_registry_entry}}
      end)
      |> case do
        {:ok, paths} -> {:ok, Enum.uniq(Enum.reverse(paths))}
        error -> error
      end
    else
      reason -> {:error, {:registry, reason}}
    end
  end

  def docket(opts, cwd, args) do
    effect =
      case args do
        ["new", title | _] ->
          {:may_act, "docket ticket #{title}"}

        # These query verbs can retire stale holds as incidental docket upkeep.
        [verb | _] when verb in ["ready", "hold", "release", "capacity", "pull"] ->
          {:may_act, "docket #{verb} records for #{Path.basename(cwd)}"}

        _ ->
          :read_only
      end

    json(opts, cwd, Keyword.get(opts, :docket, ["docket"]) ++ args, effect)
  end

  def dispatch(opts, cwd, script, args \\ []) do
    directory = Keyword.fetch!(opts, :dispatch)
    effect = {:may_act, "docket records queried by #{script}"}
    json(opts, cwd, ["python3", Path.join(directory, script) | args], effect)
  end

  def go_state(opts, cwd) do
    case script(opts, cwd, "go-state.py", [], {:may_act, "Docket records read by go-state.py"}) do
      {:ok, %{stdout: stdout}} -> JSON.decode(stdout)
      {:failed, %{status: 4, stdout: stdout}} -> JSON.decode(stdout)
      error -> error
    end
  end

  def script(opts, cwd, script, args, effect) do
    path = Path.join(Keyword.fetch!(opts, :dispatch), script)
    timeout = Map.get(Keyword.get(opts, :script_timeouts, %{}), script)
    opts = if timeout, do: Keyword.put(opts, :command_timeout, timeout), else: opts
    run(opts, cwd, ["python3", path | args], effect)
  end

  def argv(opts, cwd, args, effect), do: run(opts, cwd, args, effect)

  def line(opts, cwd, command, effect), do: command(opts, cwd, command, effect)

  def tally(opts, cwd, paths), do: loop_record(opts, cwd, ["tally", "--json" | paths], :read_only)

  def watch(opts, cwd, ticket, fields) do
    loop_record(
      opts,
      cwd,
      ["runner", ticket, "watch", JSON.encode!(fields)],
      {:may_act, "builds/#{ticket}/loop.md watch #{fields["entry_at"]}"}
    )
  end

  defp loop_record(opts, cwd, args, effect) do
    script = Path.join(Keyword.fetch!(opts, :dispatch), "loop_record.py")
    run(opts, cwd, ["python3", script | args], effect)
  end

  def terminals(opts, cwd, ticket, labels \\ []) do
    args = ["ls", "--json" | Enum.flat_map(["ticket=#{ticket}" | labels], &["--label", &1])]
    json(opts, cwd, Keyword.get(opts, :hc, ["hc"]) ++ args)
  end

  def all_terminals(opts, cwd),
    do: json(opts, cwd, Keyword.get(opts, :hc, ["hc"]) ++ ["ls", "--all", "--json"])

  def terminal(opts, cwd, address),
    do: json(opts, cwd, Keyword.get(opts, :hc, ["hc"]) ++ ["get", address, "--json"])

  def send_answer(opts, cwd, address, text) do
    args = Keyword.get(opts, :hc, ["hc"]) ++ ["send", "--json", address, text]

    with {:ok, %{"started" => started, "status" => status, "turn" => turn}}
         when (started == true or (is_nil(started) and is_nil(status))) and is_integer(turn) and
                turn >= 0 <- json(opts, cwd, args, {:may_act, "relay answer to #{address}"}) do
      :ok
    else
      _ -> :unconfirmed
    end
  end

  def screen(opts, cwd, address),
    do:
      json(
        opts,
        cwd,
        Keyword.get(opts, :hc, ["hc"]) ++ ["read", "--json", "--lines", "30", address]
      )

  def pull(opts, cwd, url) do
    case docket(opts, cwd, ["pull", "show", url, "--json"]) do
      {:failed, %{status: 1, stdout: stdout}} ->
        # Docket can return a structured refusal on a non-zero exit. It is evidence,
        # not approval and not equivalent to a command without a response.
        case JSON.decode(stdout) do
          {:ok, %{"version" => 1, "pull" => ^url, "approved" => false} = reply} -> {:ok, reply}
          _ -> {:error, :pull_lookup_failed}
        end

      result ->
        result
    end
  end

  def yaml(opts, cwd, path, parser) do
    # Use the same small YAML dialect as the factory checker and generator.
    script = """
    import json, pathlib, runpy, sys
    parse = runpy.run_path(sys.argv[1])[sys.argv[2]]
    print(json.dumps(parse(pathlib.Path(sys.argv[3]).read_text(encoding='utf-8'))))
    """

    checker = Path.join([Keyword.fetch!(opts, :skills_checkout), "scripts", "check_factory.py"])
    json(opts, cwd, ["python3", "-IB", "-c", script, checker, parser, path])
  end

  defp json(opts, cwd, argv, effect \\ :read_only) do
    with {:ok, %{stdout: stdout}} <- run(opts, cwd, argv, effect), do: JSON.decode(stdout)
  end

  defp run(opts, cwd, argv, effect),
    do: command(opts, cwd, Enum.map_join(argv, " ", &quote_arg/1), effect)

  defp command(opts, cwd, command, effect) do
    options =
      opts
      |> Keyword.get(:command, [])
      |> Keyword.merge(
        cwd: cwd,
        timeout: Keyword.get(opts, :command_timeout, 10_000),
        effect: effect
      )

    Command.run(command, options)
  end

  defp quote_arg(arg), do: "'" <> String.replace(arg, "'", "'\\''") <> "'"
end
