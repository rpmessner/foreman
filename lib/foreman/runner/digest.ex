defmodule Foreman.Runner.Digest do
  @moduledoc false
  alias Foreman.BuildMachine
  alias Foreman.Runner.Lines

  def install(opts), do: Keyword.put(opts, :digest_latch, :atomics.new(1, []))

  def matches?(opts) do
    latch = Keyword.fetch!(opts, :digest_latch)
    path = Path.join([Keyword.fetch!(opts, :skills_checkout), "factory", "factory.yaml"])
    compiled = BuildMachine.digest()

    case File.read(path) do
      {:ok, contents} ->
        live = :crypto.hash(:sha256, contents) |> Base.encode16(case: :lower)

        if live != compiled and :atomics.compare_exchange(latch, 1, 0, 1) == :ok do
          Lines.output(
            opts,
            "foreman: factory digest changed (compiled #{compiled}, live #{live}); no new builds until restart with the new pin"
          )
        end

        :atomics.get(latch, 1) == 0

      {:error, _} ->
        false
    end
  end
end
