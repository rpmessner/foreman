defmodule Foreman.Runner.Effects do
  @moduledoc "Interpreter seam for named build-machine effects."

  @type notice :: {:agent, String.t(), String.t()} | {:pr, String.t()}
  @callback run({atom(), term()}, map(), term()) ::
              {:ok, [notice()]} | {:ok, [notice()], map()} | {:error, term()}

  def run({module, argument}, effect, context), do: module.run(effect, context, argument)

  defmodule Unavailable do
    @moduledoc false
    @behaviour Foreman.Runner.Effects

    @impl true
    def run({name, _}, _context, _argument)
        when name in [:retire_design_round, :start_design_question_writer],
        do:
          {:error,
           "skills gap: retire --design-round requires an open or answered design question; the table retires first and the writer only drafts"}

    def run({name, _}, _context, _argument), do: {:error, {:not_implemented, name}}
  end
end
