defmodule Foreman.Tally do
  @moduledoc false

  alias Foreman.Runner.{Commands, History}

  @total 10
  @window 5

  def main([repo]) do
    opts = Application.fetch_env!(:foreman, :runner)

    case run(opts, repo) do
      {:ok, output} ->
        IO.puts(output)

      error ->
        IO.puts(:stderr, "foreman tally: #{inspect(error, limit: 6, printable_limit: 400)}")
        System.halt(1)
    end
  end

  def main(_args) do
    IO.puts(:stderr, "Usage: foreman tally REPO_PATH")
    System.halt(2)
  end

  def run(opts, repo) do
    repo = Path.expand(repo)

    with {:ok, tickets} <- History.tickets(repo),
         {:ok, attempts} <- attempts(repo, tickets),
         paths = Enum.map(tickets, &Path.join(["builds", &1, "loop.md"])),
         {:ok, %{stdout: output}} <- Commands.tally(opts, repo, paths) do
      watched = Enum.sort_by(attempts, & &1.order)
      followed = Enum.count(watched, & &1.followed?)

      streak =
        Enum.reduce(watched, 0, fn build, n ->
          cond do
            not build.agree? -> 0
            build.followed? -> min(n + 1, @window)
            true -> n
          end
        end)

      report = [
        "followed from select to end: #{followed} of #{@total}",
        "last 5 agreed: #{if streak == @window, do: "yes", else: "no"} (#{streak} of #{@window} consecutive followed builds)",
        "Phase W bar: #{if followed >= @total and streak == @window, do: "met", else: "not met"}"
      ]

      inferred = watched |> Enum.filter(& &1.followed?) |> Enum.take(-@window) |> inferred_line()
      audit = watched |> Enum.take(-@window) |> review_and_event_lines()
      {:ok, Enum.join([String.trim_trailing(output) | report ++ [inferred | audit]], "\n")}
    end
  end

  defp attempts(repo, tickets) do
    Enum.reduce_while(tickets, {:ok, []}, fn ticket, {:ok, acc} ->
      case History.read(repo, ticket) do
        {:ok, history} -> {:cont, {:ok, builds(ticket, history) ++ acc}}
        :unavailable -> {:halt, {:error, "cannot read builds/#{ticket}/loop.md"}}
      end
    end)
  end

  defp builds(ticket, history) do
    watches = History.indexed_watches(History.stages(history), history.watches)

    history.log
    |> split_attempts()
    |> Enum.with_index()
    |> Enum.flat_map(fn {log, attempt} ->
      stages = for {index, row} <- log, History.stage?(row), do: {index, row}
      observed = for {index, _stage} <- stages, Map.has_key?(watches, index), do: watches[index]

      case {stages, observed} do
        {_, []} ->
          []

        {[{_, first} | _], _} ->
          {_, last} = List.last(stages)

          followed? =
            first["from"] == "start" and first["to"] == "select" and last["to"] == "end" and
              length(stages) == length(observed) and continuous?(stages)

          [
            %{
              order: {List.last(observed)["entry_at"], ticket, attempt},
              followed?: followed?,
              agree?: Enum.all?(observed, &(&1["agree"] == true)),
              observed: observed,
              log: log
            }
          ]
      end
    end)
  end

  defp split_attempts(log) do
    {{attempts, current}, _index} =
      Enum.reduce(log, {{[], []}, 0}, fn row, {{attempts, current}, index} ->
        cond do
          not History.stage?(row) ->
            {{attempts, [{nil, row} | current]}, index}

          row["from"] == "start" and current != [] ->
            {{[Enum.reverse(current) | attempts], [{index, row}]}, index + 1}

          true ->
            {{attempts, [{index, row} | current]}, index + 1}
        end
      end)

    Enum.reverse([Enum.reverse(current) | attempts])
  end

  defp inferred_line(builds) do
    changes = Enum.flat_map(builds, & &1.observed)
    marker = History.destination_inference_fact()
    agreed = Enum.count(changes, &(&1["agree"] == true and marker in &1["facts"]))
    "last 5 followed builds — agreed on inferred inputs: #{agreed} of #{length(changes)} changes"
  end

  defp review_and_event_lines(builds) do
    reviews = Enum.map(builds, &review_times(&1.log))
    entries = Enum.sum(Enum.map(reviews, & &1.entries))
    missing = Enum.sum(Enum.map(reviews, & &1.missing))
    same_second = Enum.sum(Enum.map(reviews, & &1.same_second))

    events =
      builds
      |> Enum.flat_map(& &1.log)
      |> Enum.flat_map(fn
        {_, %{"kind" => "event", "event" => event}} -> [event]
        _ -> []
      end)
      |> Enum.frequencies()

    [
      "last 5 watched builds — reviews: #{entries} entries, #{missing} missing or repeated entry times, #{same_second} same-second exits",
      "last 5 watched builds — events: #{events["recovery"] || 0} recovery, #{events["fallback"] || 0} fallback, #{events["hold"] || 0} hold"
    ]
  end

  defp review_times(log) do
    initial = %{entry_at: nil, seen: MapSet.new(), entries: 0, missing: 0, same_second: 0}

    Enum.reduce(log, initial, fn {index, row}, acc ->
      if is_integer(index) do
        at = second(row["at"])
        acc = if row["from"] == "review", do: review_exit(acc, at), else: acc
        if row["to"] == "review", do: review_entry(acc, at), else: acc
      else
        acc
      end
    end)
  end

  defp review_entry(acc, at) do
    duplicate = is_nil(at) or MapSet.member?(acc.seen, at)

    %{
      acc
      | entry_at: at,
        seen: MapSet.put(acc.seen, at),
        entries: acc.entries + 1,
        missing: acc.missing + if(duplicate, do: 1, else: 0)
    }
  end

  defp review_exit(%{entry_at: nil} = acc, _at), do: %{acc | missing: acc.missing + 1}

  defp review_exit(%{entry_at: at} = acc, at),
    do: %{acc | entry_at: nil, same_second: acc.same_second + 1}

  defp review_exit(acc, _at), do: %{acc | entry_at: nil}

  defp second(at) do
    case DateTime.from_iso8601(at) do
      {:ok, datetime, _} -> DateTime.to_unix(datetime)
      _ -> nil
    end
  end

  defp continuous?(stages) do
    stages
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.all?(fn [{_, left}, {_, right}] ->
      left["to"] != "end" and left["to"] == right["from"]
    end)
  end
end
