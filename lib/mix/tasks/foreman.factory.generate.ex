defmodule Mix.Tasks.Foreman.Factory.Generate do
  use Mix.Task

  alias Foreman.{FactoryGenerator, FactorySnapshot}

  @shortdoc "Generate the per-build machine and docs from the pinned skills factory"
  @moduledoc """
  Run `mix foreman.factory.generate` to regenerate the checked-in artifacts.
  Set `FOREMAN_SKILLS_CHECKOUT` to a skills checkout containing the pin in
  `factory.pin`. Pass `--check` to compare without rewriting either artifact.
  Both modes run the pinned skills factory checker. `--check` also warns if
  the live factory file is readable and differs from the pin.
  """

  @table "lib/foreman/build_machine.ex"
  @docs "docs/machines/build_machine.md"

  @impl true
  def run(args) when args in [[], ["--check"]] do
    FactorySnapshot.with_pinned!(fn snapshot ->
      case FactorySnapshot.check(snapshot) do
        {output, 0} -> Mix.shell().info(String.trim_trailing(output))
        {output, _} -> Mix.raise(String.trim_trailing(output))
      end

      {source, digest} =
        FactoryGenerator.generate(snapshot.factory, snapshot.pin, snapshot.parser)

      if digest != snapshot.digest do
        Mix.raise("factory.pin: SHA-256 for #{snapshot.pin} is #{digest}, not #{snapshot.digest}")
      end

      artifact(@table, source, args)
      Mix.Task.rerun("compile.elixir", ["--warnings-as-errors"])
      document = Foreman.Fsm.Renderer.document(Foreman.BuildMachine, "build_machine")
      artifact(@docs, document, args)

      if args == ["--check"], do: warn_live_drift(snapshot)
    end)
  rescue
    error in ArgumentError -> Mix.raise(Exception.message(error))
  end

  def run(_), do: Mix.raise("usage: mix foreman.factory.generate [--check]")

  defp warn_live_drift(%{digest: pinned} = snapshot) do
    case FactorySnapshot.live_digest(snapshot) do
      {:ok, live} when live != pinned ->
        Mix.shell().error(
          "warning: live factory digest differs from the pin (pinned #{pinned}, live #{live})"
        )

      _ ->
        :ok
    end
  end

  defp artifact(path, content, ["--check"]) do
    case FactoryGenerator.compare(path, content) do
      :ok -> :ok
      {:error, message} -> Mix.raise(message)
    end
  end

  defp artifact(path, content, []) do
    case File.read(path) do
      {:ok, ^content} ->
        :ok

      _ ->
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, content)
        Mix.shell().info("Generated #{path}")
    end
  end
end
