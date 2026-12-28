defmodule Mix.Tasks.Foreman.Check do
  use Mix.Task

  @shortdoc "Validates an Open Factory Spec folder without running it"
  @requirements ["compile"]

  @impl Mix.Task
  def run(args), do: Foreman.FactorySpec.Check.main(args)
end
