defmodule Foreman.Connect.RunnerCommands do
  @moduledoc "Command boundary for a run's local Git checkout, GitHub and Herdr terminal."

  @callback run(term(), String.t(), [String.t()], Path.t()) ::
              {:ok, String.t()} | {:error, non_neg_integer() | atom(), String.t()}

  defmodule OutputTail do
    @moduledoc false
    defstruct []

    defimpl Collectable do
      def into(_tail), do: {"", &collect/2}

      defp collect(tail, {:cont, bytes}) do
        output = tail <> bytes
        size = byte_size(output)
        binary_part(output, max(0, size - 8_192), min(size, 8_192)) |> :binary.copy()
      end

      defp collect(tail, :done), do: tail
      defp collect(_tail, :halt), do: :ok
    end
  end

  defmodule System do
    @moduledoc false
    @behaviour Foreman.Connect.RunnerCommands

    @impl true
    def run(opts, program, argv, cwd) do
      opts = opts || []
      limit = Keyword.get(opts, :timeout, limit(program))
      env = Keyword.get(opts, :env, env(program))

      with {:program, executable} when is_binary(executable) <-
             {:program, Elixir.System.find_executable(program)},
           timeout when is_binary(timeout) <- Elixir.System.find_executable("timeout") do
        output = if program == "sh", do: %OutputTail{}, else: ""
        timed(timeout, executable, argv, cwd, env, limit, output)
      else
        {:program, nil} -> {:error, :enoent, ""}
        nil -> {:error, :missing_timeout, ""}
      end
    rescue
      error in ErlangError -> {:error, error.original, ""}
      ArgumentError -> {:error, :invalid_arguments, ""}
    end

    defp timed(timeout, executable, argv, cwd, env, limit, output) do
      seconds = :erlang.float_to_binary(limit / 1000, decimals: 3)
      # GNU timeout puts the command in its own process group. Kill the whole
      # group at once so a shell exiting cannot spare a child that ignores TERM.
      args = ["--signal=KILL", seconds, executable | argv]

      case Elixir.System.cmd(timeout, args,
             cd: cwd,
             stderr_to_stdout: true,
             env: env,
             into: output
           ) do
        {output, 0} -> {:ok, output}
        {output, 137} -> {:error, :timeout, output}
        {output, status} -> {:error, status, output}
      end
    end

    defp limit("hc"), do: 5_000
    defp limit("gh"), do: 15_000
    defp limit(_), do: 60_000

    defp env("gh"), do: [{"GH_PROMPT_DISABLED", "1"}, {"GH_HOST", nil}, {"GH_REPO", nil}]
    defp env(_), do: []
  end
end
