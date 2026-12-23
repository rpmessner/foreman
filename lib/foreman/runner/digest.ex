defmodule Foreman.Runner.Digest do
  @moduledoc false
  alias Foreman.BuildMachine
  alias Foreman.Runner.Lines

  # Slot 1 latches a changed digest; slot 2 only marks that the unreadable notice was printed.
  def install(opts), do: Keyword.put(opts, :digest_latch, :atomics.new(2, []))

  def matches?(opts) do
    live_status(opts) != :unavailable and
      :atomics.get(Keyword.fetch!(opts, :digest_latch), 1) == 0
  end

  def live_status(opts) do
    latch = Keyword.fetch!(opts, :digest_latch)
    path = Path.join([Keyword.fetch!(opts, :skills_checkout), "factory", "factory.yaml"])
    compiled = BuildMachine.digest()

    case File.read(path) do
      {:ok, contents} ->
        live = :crypto.hash(:sha256, contents) |> Base.encode16(case: :lower)

        if live != compiled and :atomics.compare_exchange(latch, 1, 0, 1) == :ok do
          Lines.output(
            opts,
            "foreman: factory digest changed (compiled #{compiled}, live #{live}); watch comparisons skipped while different; no new builds until restart with the new pin"
          )
        end

        if live == compiled, do: :matches, else: :stale

      {:error, reason} ->
        if :atomics.compare_exchange(latch, 2, 0, 1) == :ok do
          Lines.output(
            opts,
            "foreman: live factory unreadable (#{path}: #{reason}); watch comparisons wait until it can be read; no new builds meanwhile"
          )
        end

        :unavailable
    end
  end
end
