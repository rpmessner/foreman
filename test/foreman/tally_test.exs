defmodule Foreman.TallyTest do
  use ExUnit.Case, async: true

  alias Foreman.Tally

  setup do
    root =
      Path.join(
        System.tmp_dir!(),
        "foreman-tally-#{System.pid()}-#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(root) end)
    dispatch = Path.join(root, "dispatch")
    File.mkdir_p!(dispatch)

    File.cp!(
      Path.expand("../fixtures/runner/dispatch.py", __DIR__),
      Path.join(dispatch, "loop_record.py")
    )

    File.write!(
      Path.join(root, "answers.json"),
      JSON.encode!(%{"loop_record.py tally" => "script summary"})
    )

    for hook <- ["block-dangerous-shell.sh", "block-sensitive-commit.sh"] do
      path = Path.join(root, hook)
      File.write!(path, "#!/bin/sh\nexit 0\n")
      File.chmod!(path, 0o755)
    end

    checker = Path.join(root, "check-file.py")
    File.write!(checker, "print('allow')\n")

    %{
      repo: root,
      opts: [dispatch: dispatch, command: [hooks_dir: root, destination_checker: checker]]
    }
  end

  test "tally counts only fully followed attempts and resets on a disagreement", ctx do
    for i <- 1..10, do: fixture(ctx.repo, "demo-#{i}", i, :agree)
    fixture(ctx.repo, "demo-partway", 11, :partway)
    fixture(ctx.repo, "demo-unwatched", 12, :unwatched)

    assert {:ok, report} = Tally.run(ctx.opts, ctx.repo)
    assert report =~ "script summary"
    assert report =~ "followed from select to end: 10 of 10"
    assert report =~ "last 5 agreed: yes (5 of 5"
    assert report =~ "Phase W bar: met"

    fixture(ctx.repo, "demo-disagrees", 13, :disagree)
    fixture(ctx.repo, "demo-after", 14, :agree)
    assert {:ok, report} = Tally.run(ctx.opts, ctx.repo)
    assert report =~ "followed from select to end: 12 of 10"
    assert report =~ "last 5 agreed: no (1 of 5"
    assert report =~ "Phase W bar: not met"
  end

  test "last five watched builds audit separate review timestamps and count recorded events",
       ctx do
    fixture(ctx.repo, "demo-too-old", 1, :agree, same_second: true, events: ["hold", "hold"])
    for i <- 2..5, do: fixture(ctx.repo, "demo-#{i}", i, :agree)
    fixture(ctx.repo, "demo-latest", 6, :agree, events: ["hold", "fallback", "recovery"])
    fixture(ctx.repo, "demo-unwatched", 7, :unwatched, same_second: true, events: ["hold"])

    assert {:ok, report} = Tally.run(ctx.opts, ctx.repo)

    assert report =~
             "last 5 watched builds — reviews: 5 entries, 0 missing or repeated entry times, 0 same-second exits"

    assert report =~ "last 5 watched builds — events: 1 recovery, 1 fallback, 1 hold"

    fixture(ctx.repo, "demo-same-second", 8, :agree, same_second: true)
    assert {:ok, report} = Tally.run(ctx.opts, ctx.repo)
    assert report =~ "reviews: 5 entries, 0 missing or repeated entry times, 1 same-second exits"
  end

  test "last five fully followed builds count only agreed changes with the inference marker",
       ctx do
    fixture(ctx.repo, "demo-old", 1, :agree, inferred: ["review"])
    fixture(ctx.repo, "demo-checked", 2, :agree)
    fixture(ctx.repo, "demo-disagreed", 3, :disagree, inferred: ["review"])
    fixture(ctx.repo, "demo-implied", 4, :agree, inferred: ["review"])
    fixture(ctx.repo, "demo-plain", 5, :agree)
    fixture(ctx.repo, "demo-mixed", 6, :agree, inferred: ["review", "publish"])
    fixture(ctx.repo, "demo-partway", 7, :partway, inferred: ["review"])

    assert {:ok, report} = Tally.run(ctx.opts, ctx.repo)
    assert report =~ "last 5 followed builds — agreed on inferred inputs: 3 of 45 changes"
    assert report =~ "last 5 agreed: no (3 of 5 consecutive followed builds)"
  end

  defp fixture(repo, ticket, day, outcome, options \\ []) do
    path = Path.join([repo, "builds", ticket, "loop.md"])
    File.mkdir_p!(Path.dirname(path))
    stages = ~w(start select prepare build review publish merge-approval integrate close-out end)
    day = String.pad_leading(to_string(day), 2, "0")

    entries =
      stages
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.with_index()
      |> Enum.flat_map(fn {[from, to], index} ->
        second =
          if Keyword.get(options, :same_second) && from == "review", do: index - 1, else: index

        at = "2026-12-#{day}T00:00:0#{second}Z"
        stage = %{"kind" => "stage", "at" => at, "from" => from, "to" => to, "graph" => "allowed"}
        agree = not (outcome == :disagree and from == "review")

        watch = %{
          "kind" => "watch",
          "entry_at" => at,
          "from" => from,
          "coordinator_to" => to,
          "runner_to" => if(agree, do: to),
          "agree" => agree,
          "runner_version" => "0.1.0",
          "factory_digest" => "fixture",
          "facts" =>
            if(from in Keyword.get(options, :inferred, []),
              do: ["input inferred from coordinator destination"],
              else: []
            )
        }

        case outcome do
          :unwatched -> [line("Stage log", stage)]
          :partway when index < 2 -> [line("Stage log", stage)]
          _ -> [line("Stage log", stage), line("Runner", watch)]
        end
      end)

    events =
      for event <- Keyword.get(options, :events, []),
          do: line("Stage log", %{"kind" => "event", "event" => event})

    File.write!(path, entries ++ events)
  end

  defp line(prefix, entry), do: ["- ", prefix, ": ", JSON.encode!(entry), "\n"]
end
