defmodule Foreman.Connect.RunnerCommands do
  @moduledoc "Command boundary for a run's local Git checkout, GitHub and Herdr terminal."

  @callback run(term(), String.t(), [String.t()], Path.t()) ::
              {:ok, String.t()} | {:error, non_neg_integer() | atom(), String.t()}

  defmodule System do
    @moduledoc false
    @behaviour Foreman.Connect.RunnerCommands

    @impl true
    def run(_arg, program, argv, cwd) do
      case Elixir.System.cmd(program, argv, cd: cwd, stderr_to_stdout: true, env: env(program)) do
        {output, 0} -> {:ok, output}
        {output, status} -> {:error, status, output}
      end
    rescue
      error in ErlangError -> {:error, error.original, ""}
      ArgumentError -> {:error, :invalid_arguments, ""}
    end

    defp env("gh"), do: [{"GH_PROMPT_DISABLED", "1"}, {"GH_HOST", nil}, {"GH_REPO", nil}]
    defp env(_), do: []
  end
end
