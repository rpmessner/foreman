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
         {:ok, attempts} <- followed_attempts(repo, tickets),
         paths = Enum.map(tickets, &Path.join(["builds", &1, "loop.md"])),
         {:ok, %{stdout: output}} <- Commands.tally(opts, repo, paths),
         {:ok, summary} <- decode(output),
         {:ok, progress} <- progress_lines(summary),
         {:ok, watch} <- watch_lines(Map.fetch(summary, "watch")),
         {:ok, bar, audit} <- phase_lines(Map.fetch(summary, "phase_w")) do
      inferred = attempts |> Enum.sort_by(& &1.order) |> Enum.take(-@window) |> inferred_line()
      {:ok, Enum.join(progress ++ watch ++ bar ++ [inferred | audit], "\n")}
    end
  end

  defp decode(output) do
    case JSON.decode(output) do
      {:ok, summary} -> {:ok, summary}
      {:error, _} -> {:error, "invalid JSON from loop_record.py tally"}
    end
  end

  defp progress_lines(summary) do
    with %{
           "builds" => builds,
           "whole_flow" => whole_flow,
           "off_graph_steps" => steps,
           "off_graph_builds" => off_graph,
           "last5" => %{"builds" => available, "clean" => clean}
         }
         when is_boolean(clean) <- summary,
         true <- counts?([builds, whole_flow, steps, off_graph, available]) do
      {:ok,
       [
         "builds with a stage log: #{builds}",
         "whole flow (select through close-out): #{whole_flow} of #{@total}",
         "off-graph steps: #{steps} in #{off_graph} builds",
         "last 5 builds clean: #{yes_no(clean)} (#{available} of #{@window} available)"
       ]}
    else
      _ -> {:error, "unexpected progress fields from loop_record.py tally"}
    end
  end

  defp watch_lines(:error), do: {:ok, []}

  defp watch_lines({:ok, watch}) do
    with %{"agree" => agree, "disagree" => disagree, "no_row" => no_row} when is_list(no_row) <-
           watch,
         true <- counts?([agree, disagree]) do
      {:ok,
       [
         "runner watch: #{agree} agree, #{disagree} disagree (#{length(no_row)} with no matching row)"
       ]}
    else
      _ -> {:error, "unexpected watch fields from loop_record.py tally"}
    end
  end

  defp phase_lines(:error), do: {:ok, bar_lines(0, 0, false), audit_lines(0, 0, 0, 0, 0, 0)}

  defp phase_lines({:ok, phase}) do
    with %{
           "followed_builds" => followed,
           "agreed_streak" => streak,
           "bar_met" => met,
           "last5" => %{
             "reviews" => %{
               "entries" => entries,
               "missing_or_repeated_entries" => missing,
               "same_second_exits" => same_second,
               "violations" => violations
             },
             "events" => %{"recovery" => recovery, "fallback" => fallback, "hold" => hold}
           }
         }
         when is_boolean(met) <- phase,
         true <-
           counts?([
             followed,
             streak,
             entries,
             missing,
             same_second,
             violations,
             recovery,
             fallback,
             hold
           ]) do
      {:ok, bar_lines(followed, streak, met),
       audit_lines(entries, missing, same_second, recovery, fallback, hold)}
    else
      _ -> {:error, "unexpected Phase W fields from loop_record.py tally"}
    end
  end

  defp bar_lines(followed, streak, met) do
    [
      "followed from select to end: #{followed} of #{@total}",
      "last 5 agreed: #{yes_no(streak == @window)} (#{streak} of #{@window} consecutive followed builds)",
      "Phase W bar: #{if met, do: "met", else: "not met"}"
    ]
  end

  defp audit_lines(entries, missing, same_second, recovery, fallback, hold) do
    [
      "last 5 watched builds — reviews: #{entries} entries, #{missing} missing or repeated entry times, #{same_second} same-second exits",
      "last 5 watched builds — events: #{recovery} recovery, #{fallback} fallback, #{hold} hold"
    ]
  end

  defp counts?(values), do: Enum.all?(values, &(is_integer(&1) and &1 >= 0))
  defp yes_no(flag), do: if(flag, do: "yes", else: "no")

  defp followed_attempts(repo, tickets) do
    Enum.reduce_while(tickets, {:ok, []}, fn ticket, {:ok, acc} ->
      case History.read(repo, ticket) do
        {:ok, history} -> {:cont, {:ok, followed_builds(ticket, history) ++ acc}}
        :unavailable -> {:halt, {:error, "cannot read builds/#{ticket}/loop.md"}}
      end
    end)
  end

  defp followed_builds(ticket, history) do
    stages = History.stages(history)
    watches = History.indexed_watches(stages, history.watches)

    stages
    |> Enum.with_index()
    |> split_attempts()
    |> Enum.with_index()
    |> Enum.flat_map(fn {[{first, _} | _] = moves, attempt} ->
      {last, _} = List.last(moves)
      observed = for {_, index} <- moves, Map.has_key?(watches, index), do: watches[index]

      if first["from"] == "start" and first["to"] == "select" and last["to"] == "end" and
           length(moves) == length(observed) and continuous?(moves) do
        [%{order: {List.last(observed)["entry_at"], ticket, attempt}, observed: observed}]
      else
        []
      end
    end)
  end

  defp split_attempts(stages) do
    {attempts, current} =
      Enum.reduce(stages, {[], []}, fn {stage, _} = move, {attempts, current} ->
        if stage["from"] == "start" and current != [] do
          {[Enum.reverse(current) | attempts], [move]}
        else
          {attempts, [move | current]}
        end
      end)

    if current == [], do: [], else: Enum.reverse([Enum.reverse(current) | attempts])
  end

  defp inferred_line(builds) do
    changes = Enum.flat_map(builds, & &1.observed)
    marker = History.destination_inference_fact()
    agreed = Enum.count(changes, &(&1["agree"] == true and marker in &1["facts"]))
    "last 5 followed builds — agreed on inferred inputs: #{agreed} of #{length(changes)} changes"
  end

  defp continuous?(stages) do
    stages
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.all?(fn [{left, _}, {right, _}] ->
      left["to"] != "end" and left["to"] == right["from"]
    end)
  end
end
