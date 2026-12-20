defmodule Foreman.Command do
  @moduledoc """
  The runner's shell entry point. Commands are trusted factory command lines, not
  arbitrary user input. Each attempt checks and executes the same Bash text in
  the same working directory and environment.

  Like pi's house-guard, first send `{command, cwd}` JSON on stdin to
  `python3 -I check-file.py <hooks_dir>/docket-owner.py`. The observed pass is
  exit 0 with `allow` on stdout; a policy refusal exits 1 with its reason on stderr.
  Then send `{tool_name: "Bash", tool_input: {command}, cwd}` JSON on stdin to
  `block-dangerous-shell.sh` and `block-sensitive-commit.sh`, in that order.
  Both exit 0 for allow; a refusal exits 2 with a `BLOCKED:` diagnostic on stderr.
  The merge-approval check runs inside `block-dangerous-shell.sh`. Any other
  status, missing hook, watchdog failure, timeout, or unexpected destination
  reply stops the attempt. Each guard gets 15 seconds, as in pi.

  A Python standard-library watchdog owns the monotonic deadline outside the
  BEAM. It starts each hook or command in its own OS session and uses SIGKILL on
  that process group, including on port EOF (client or BEAM death). It keeps the
  leader unreaped until signaling, so it cannot hit a reused group ID. On Linux
  it adopts and reaps orphaned children in that group; on macOS init reaps them.
  It also cleans the group after normal exit. Commands must not detach from the
  session or start new process groups. Services that deliberately outlive an
  invocation must be launched through their service manager.
  """

  @external_resource watchdog = Path.join(__DIR__, "command_watchdog.py")
  @watchdog File.read!(watchdog)
  @hooks ["block-dangerous-shell.sh", "block-sensitive-commit.sh"]
  @hook_timeout 15_000

  @type output :: %{stdout: binary(), stderr: binary()}
  @type effect :: :read_only | {:may_act, String.t()}
  @type result ::
          {:ok, output()}
          | {:refused, String.t(), String.t()}
          | {:hook_unavailable, String.t(), term()}
          | :timeout
          | {:result_unknown, String.t()}
          | {:transient_exhausted, output()}
          | {:failed, term()}

  @doc """
  Requires `:cwd`, a positive `:timeout` in milliseconds (per command attempt,
  apart from the hooks), and `:effect`. A may-act command runs once; after
  `:result_unknown` the caller must look up the named target before repeating it.
  A signal (including Bash's signal-style exit status) or a lost watchdog after
  launch is inconclusive. Ordinary nonzero exits are failures.

  A successful read-only response with top-level JSON `mergeable: "UNKNOWN"`
  is tried up to three times with 100 and 200 ms backoff, through the hooks each
  time. Other successful output is returned as raw stdout and stderr. Each
  stream is capped at 8 MiB; overflow kills the group without returning partial
  output (inconclusive if the command may have acted).

  Trusted runner configuration can override `:hooks_dir` (default
  `~/.claude/hooks`, or `HOUSE_GUARD_HOOKS_DIR`) in the `:foreman` application
  environment or per invocation. The destination checker path comes from the
  per-call `:destination_checker` option, the same key in the `:foreman`
  application environment, or `HOUSE_GUARD_CHECK_FILE`, in that order. A missing
  path or checker file refuses the attempt. The optional `:env` contains trusted
  environment overrides; `nil` removes a variable. Shell startup files are
  disabled so the executed text matches the checked text.
  """
  @spec run(String.t(), keyword()) :: result()
  def run(command, opts) when is_binary(command) do
    timeout = Keyword.fetch!(opts, :timeout)

    unless is_integer(timeout) and timeout > 0 do
      raise ArgumentError, "command timeout must be a positive number of milliseconds"
    end

    effect = opts |> Keyword.fetch!(:effect) |> validate_effect()

    config = %{
      cwd: opts |> Keyword.fetch!(:cwd) |> Path.expand(),
      hooks_dir: configured_path(opts, :hooks_dir, hooks_dir()),
      checker: checker_path(opts),
      env: port_environment(Keyword.get(opts, :env, [])),
      python: System.find_executable("python3")
    }

    attempt = fn ->
      with :ok <- check_hooks(command, config) do
        ["/bin/bash", "--noprofile", "--norc", "-c", command]
        |> execute("", timeout, config)
        |> outcome(effect)
      end
    end

    case effect do
      :read_only -> retry_transient(attempt, [100, 200])
      {:may_act, _} -> attempt.()
    end
  end

  defp hooks_dir, do: System.get_env("HOUSE_GUARD_HOOKS_DIR", "~/.claude/hooks")

  defp configured_path(opts, key, default),
    do: opts |> Keyword.get(key, Application.get_env(:foreman, key, default)) |> Path.expand()

  defp checker_path(opts) do
    env_path = System.get_env("HOUSE_GUARD_CHECK_FILE")
    app_path = Application.get_env(:foreman, :destination_checker, env_path)

    case Keyword.get(opts, :destination_checker, app_path) do
      nil -> nil
      path -> Path.expand(path)
    end
  end

  defp port_environment(env) do
    env
    |> Map.new()
    |> Map.merge(%{"BASH_ENV" => nil, "ENV" => nil})
    |> Enum.map(fn {key, val} ->
      {String.to_charlist(key), if(val, do: String.to_charlist(val), else: false)}
    end)
  end

  defp validate_effect(:read_only), do: :read_only

  defp validate_effect({:may_act, check} = effect) when is_binary(check) do
    if String.trim(check) == "",
      do: raise(ArgumentError, "may-act commands require a lookup target")

    effect
  end

  defp retry_transient(attempt, delays) do
    case attempt.() do
      {:ok, %{stdout: stdout} = output} = result ->
        case JSON.decode(stdout) do
          {:ok, %{"mergeable" => "UNKNOWN"}} -> retry_after(attempt, delays, output)
          _ -> result
        end

      result ->
        result
    end
  end

  defp retry_after(_attempt, [], output), do: {:transient_exhausted, output}

  defp retry_after(attempt, [delay | remaining], _output) do
    receive do
    after
      delay -> retry_transient(attempt, remaining)
    end
  end

  defp outcome(:timeout, :read_only), do: :timeout
  defp outcome(:timeout, {:may_act, check}), do: unknown(check)
  defp outcome({:watchdog_error, _}, {:may_act, check}), do: unknown(check)

  defp outcome({:exit, status, _, _}, {:may_act, check}) when status < 0 or status >= 128,
    do: unknown(check)

  defp outcome({:exit, 0, out, err}, _effect), do: {:ok, %{stdout: out, stderr: err}}

  defp outcome({:exit, status, out, err}, _effect),
    do: {:failed, %{status: status, stdout: out, stderr: err}}

  defp outcome({_error, reason}, _effect), do: {:failed, reason}

  defp unknown(check), do: {:result_unknown, "result unknown: check #{check}"}

  defp check_hooks(command, config) do
    with :ok <- checker_available(config.checker),
         :ok <- check_destination(command, config) do
      payload =
        JSON.encode!(%{tool_name: "Bash", tool_input: %{command: command}, cwd: config.cwd})

      Enum.reduce_while(@hooks, :ok, fn name, :ok ->
        case execute([Path.join(config.hooks_dir, name)], payload, @hook_timeout, config) do
          {:exit, 0, _, _} -> {:cont, :ok}
          {:exit, 2, _, err} -> {:halt, refusal(name, err)}
          other -> {:halt, unavailable(name, other)}
        end
      end)
    end
  end

  defp checker_available(nil),
    do: {:hook_unavailable, "check-file.py", "set HOUSE_GUARD_CHECK_FILE to the checker path"}

  defp checker_available(path) do
    if File.regular?(path) do
      :ok
    else
      reason = "no checker at #{path}; check HOUSE_GUARD_CHECK_FILE or :destination_checker"
      {:hook_unavailable, Path.basename(path), reason}
    end
  end

  defp check_destination(_command, %{python: nil}),
    do: {:hook_unavailable, "check-file.py", "python3 not found"}

  defp check_destination(command, config) do
    name = Path.basename(config.checker)
    argv = [config.python, "-I", config.checker, Path.join(config.hooks_dir, "docket-owner.py")]
    payload = JSON.encode!(%{command: command, cwd: config.cwd})

    case execute(argv, payload, @hook_timeout, config) do
      {:exit, 0, stdout, _} ->
        if String.trim(stdout) == "allow",
          do: :ok,
          else: unavailable(name, {:exit, 0, stdout, ""})

      {:exit, 1, _, err} ->
        refusal(name, err)

      other ->
        unavailable(name, other)
    end
  end

  defp refusal(name, err) do
    reason = String.trim(err)
    {:refused, name, if(reason == "", do: "hook refused the command", else: reason)}
  end

  defp unavailable(name, {:exit, status, out, err}) do
    detail = String.trim(if(err == "", do: out, else: err))
    {:hook_unavailable, name, "exit #{status}: #{detail}"}
  end

  defp unavailable(name, {_error, reason}), do: {:hook_unavailable, name, reason}
  defp unavailable(name, :timeout), do: {:hook_unavailable, name, :timeout}

  defp execute(argv, input, timeout, config) do
    payload = JSON.encode!(%{argv: argv, input: input, timeout: timeout})

    with {:ok, port} <- open_watchdog(config) do
      submit(port, payload)
      receive_result(port, {:watchdog_error, :no_result})
    end
  end

  defp submit(port, payload) do
    Port.command(port, payload)
  rescue
    ArgumentError ->
      # A watchdog can exit before the first write. Its exit status is still delivered.
      :ok
  end

  defp open_watchdog(config) do
    port =
      Port.open({:spawn_executable, config.python}, [
        {:args, ["-I", "-c", @watchdog]},
        {:cd, config.cwd},
        {:env, config.env},
        {:packet, 4},
        :binary,
        :exit_status
      ])

    {:ok, port}
  rescue
    error in [ArgumentError, ErlangError] -> {:launch_error, Exception.message(error)}
  end

  defp receive_result(port, result) do
    receive do
      {^port, {:data, frame}} -> receive_result(port, decode_result(frame))
      {^port, {:exit_status, 0}} -> result
      {^port, {:exit_status, status}} -> {:watchdog_error, {:watchdog_exit, status}}
    end
  end

  defp decode_result(<<?X, status::signed-32, size::32, out::binary-size(size), err::binary>>),
    do: {:exit, status, out, err}

  defp decode_result(<<?E, 0::32, 0::32, error::binary>>), do: {:launch_error, error}
  defp decode_result(<<?T, _::binary>>), do: :timeout
  defp decode_result(<<?C, _::binary>>), do: {:watchdog_error, :cancelled}
  defp decode_result(<<?L, _::binary>>), do: {:watchdog_error, :output_limit}
  defp decode_result(_), do: {:watchdog_error, :invalid_result}
end
