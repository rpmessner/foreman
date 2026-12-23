defmodule Foreman.Runner.Watch do
  @moduledoc false

  alias Foreman.BuildMachine
  alias Foreman.Runner.{Commands, Digest, Disagreement, History, Lines, Replay}

  def observe(opts, repo, ticket, {mode, initial?, cursor}, tickets) do
    case History.read(repo, ticket) do
      {:ok, history} -> process(opts, repo, ticket, {mode, initial?, cursor}, history, tickets)
      :unavailable -> cursor || if(initial?, do: :baseline_pending)
    end
  end

  defp process(opts, repo, ticket, {mode, initial?, cursor}, history, tickets) do
    stages = History.stages(history)
    watches = History.indexed_watches(stages, history.watches)

    cond do
      mode == :unconfirmed ->
        cursor || if(initial? and map_size(watches) == 0, do: length(stages))

      mode != :watching ->
        length(stages)

      (initial? or cursor == :baseline_pending) and map_size(watches) == 0 ->
        length(stages)

      is_nil(tickets) ->
        cursor

      true ->
        # Resume after the last recorded change, not before gaps left by a
        # pause or by starting to follow a build partway through.
        recorded = Enum.max(Map.keys(watches), fn -> -1 end) + 1
        start = if is_integer(cursor), do: max(cursor, recorded), else: recorded

        Enum.each(watches, fn {index, watch} ->
          Disagreement.file(opts, repo, ticket, index, watch, tickets)
        end)

        history
        |> Replay.contexts()
        |> Enum.with_index()
        |> Enum.drop(start)
        |> Enum.reduce_while(start, fn {{stage, context}, index}, _ ->
          case compare(opts, repo, ticket, stage, context, index, tickets) do
            :ok ->
              {:cont, index + 1}

            :unavailable ->
              {:halt, index}

            reason ->
              Lines.watch_issue(
                opts,
                repo,
                ticket,
                "append",
                inspect(reason, limit: 5, printable_limit: 240)
              )

              {:halt, index}
          end
        end)
    end
  end

  defp compare(opts, repo, ticket, stage, context, index, tickets) do
    case Digest.live_status(opts) do
      :stale ->
        # Dispatch requires boolean `agree`. Leave a gap, but advance the cursor.
        :ok

      :unavailable ->
        # Not a confirmed mismatch: keep the cursor and compare once the file is readable.
        :unavailable

      :matches ->
        prediction =
          Replay.predict(
            stage,
            context,
            tickets[ticket],
            {opts, repo, ticket},
            true
          )

        with {:ok, watch} <- append(opts, repo, ticket, stage, index, prediction) do
          Disagreement.file(opts, repo, ticket, index, watch, tickets)
        end
    end
  end

  defp append(opts, repo, ticket, stage, index, {runner_to, facts}) do
    fields = %{
      "entry_at" => stage["at"],
      "from" => stage["from"],
      "coordinator_to" => stage["to"],
      "runner_to" => runner_to,
      "agree" => runner_to == stage["to"],
      "facts" => ["stage log index #{index}" | facts],
      "runner_version" => to_string(Application.spec(:foreman, :vsn)),
      "factory_digest" => BuildMachine.digest()
    }

    case Commands.watch(opts, repo, ticket, fields) do
      {:ok, _} -> {:ok, fields}
      reason -> reason
    end
  end
end
