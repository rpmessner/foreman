defmodule Foreman.Runner.Effects do
  @moduledoc "Interpreter seam for named build-machine effects. No real factory effects are installed yet."

  @callback run({atom(), term()}, map(), term()) ::
              {:ok, [{:agent, String.t(), String.t()}]} | {:error, term()}

  def run({module, argument}, effect, context), do: module.run(effect, context, argument)

  defmodule Unavailable do
    @moduledoc false
    @behaviour Foreman.Runner.Effects

    @impl true
    def run({name, _}, _context, _argument), do: {:error, {:not_implemented, name}}
  end
end
