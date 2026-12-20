defmodule Mix.Tasks.Foreman.Model.Check do
  use Mix.Task

  alias Foreman.{BuildModel, BuildModelCheck}

  @shortdoc "Check the generated build machine with TLC"
  @moduledoc "Checks the six runner rules and deadlocks on the pinned per-build table."

  @impl true
  def run([]) do
    Mix.Task.run("compile", ["--warnings-as-errors"])

    case BuildModelCheck.check(BuildModel.render_pinned!()) do
      {:ok, output} -> Mix.shell().info(String.trim_trailing(output))
      {:error, message} -> Mix.raise(message)
    end
  rescue
    error in ArgumentError -> Mix.raise(Exception.message(error))
  end

  def run(_args), do: Mix.raise("usage: mix foreman.model.check")
end
