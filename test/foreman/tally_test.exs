defmodule Foreman.TallyTest do
  use ExUnit.Case, async: true

  alias Foreman.Tally

  @fixtures Path.expand("../fixtures/runner/tally", __DIR__)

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

    File.cp!(Path.join(@fixtures, "loop_record.py"), Path.join(dispatch, "loop_record.py"))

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

  test "renders the script's Phase W numbers rather than calculating them from local loops",
       ctx do
    record(ctx.repo, "ten")

    assert {:ok, report} = Tally.run(ctx.opts, ctx.repo)

    assert report ==
             String.trim_trailing("""
             builds with a stage log: 10
             whole flow (select through close-out): 10 of 10
             off-graph steps: 0 in 0 builds
             last 5 builds clean: yes (5 of 5 available)
             runner watch: 90 agree, 0 disagree (0 with no matching row)
             followed from select to end: 10 of 10
             last 5 agreed: yes (5 of 5 consecutive followed builds)
             Phase W bar: met
             last 5 followed builds — agreed on inferred inputs: 0 of 0 changes
             last 5 watched builds — reviews: 5 entries, 0 missing or repeated entry times, 0 same-second exits
             last 5 watched builds — events: 0 recovery, 0 fallback, 0 hold
             """)
  end

  test "renders review timing and event totals from a watched window", ctx do
    record(ctx.repo, "audit-violation")
    assert {:ok, report} = Tally.run(ctx.opts, ctx.repo)
    assert report =~ "followed from select to end: 7 of 10"
    assert report =~ "last 5 agreed: yes (5 of 5 consecutive followed builds)"
    assert report =~ "Phase W bar: not met"

    assert report =~
             "last 5 watched builds — reviews: 5 entries, 2 missing or repeated entry times, 1 same-second exits"

    assert report =~ "last 5 watched builds — events: 1 recovery, 2 fallback, 3 hold"
  end

  test "prints zeros when the script omits Phase W", ctx do
    record(ctx.repo, "no-watch")
    assert {:ok, report} = Tally.run(ctx.opts, ctx.repo)
    assert report =~ "last 5 builds clean: no (1 of 5 available)"
    refute report =~ "runner watch:"
    assert report =~ "followed from select to end: 0 of 10"
    assert report =~ "last 5 agreed: no (0 of 5 consecutive followed builds)"
    assert report =~ "Phase W bar: not met"
    assert report =~ "reviews: 0 entries, 0 missing or repeated entry times, 0 same-second exits"
    assert report =~ "events: 0 recovery, 0 fallback, 0 hold"
  end

  test "rejects malformed tally JSON", ctx do
    File.write!(Path.join(ctx.repo, "tally.json"), "not JSON")
    assert {:error, "invalid JSON from loop_record.py tally"} = Tally.run(ctx.opts, ctx.repo)
  end

  test "rejects a present but malformed Phase W object", ctx do
    record(ctx.repo, "ten")
    path = Path.join(ctx.repo, "tally.json")
    report = path |> File.read!() |> JSON.decode!()

    missing_violations =
      update_in(report, ~w(phase_w last5 reviews), &Map.delete(&1, "violations"))

    File.write!(path, JSON.encode!(missing_violations))

    assert {:error, "unexpected Phase W fields from loop_record.py tally"} =
             Tally.run(ctx.opts, ctx.repo)
  end

  test "propagates a script failure instead of reporting an unwatched repo", ctx do
    dispatch = Keyword.fetch!(ctx.opts, :dispatch)

    File.write!(
      Path.join(dispatch, "loop_record.py"),
      "import sys\nsys.exit('cannot read loops')\n"
    )

    assert {:failed, %{status: 1, stderr: "cannot read loops\n"}} = Tally.run(ctx.opts, ctx.repo)
  end

  test "last five fully followed builds count only agreed changes with the inference marker",
       ctx do
    record(ctx.repo, "inference")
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
    assert report =~ "runner watch: 60 agree, 1 disagree (1 with no matching row)"
  end

  test "a gap in watch coverage cannot count a build or change the agreement streak", ctx do
    assert {_, 0} = System.cmd("git", ["init", "--quiet", ctx.repo])

    dispatch =
      Path.join(System.fetch_env!("FOREMAN_SKILLS_CHECKOUT"), "skills/dispatch/scripts")

    opts = Keyword.put(ctx.opts, :dispatch, dispatch)

    for day <- 1..9 do
      fixture(ctx.repo, "demo-#{day}", day, if(day == 5, do: :disagree, else: :agree))
    end

    fixture(ctx.repo, "demo-gap", 10, :gap)

    assert {:ok, report} = Tally.run(opts, ctx.repo)
    assert report =~ "followed from select to end: 9 of 10"
    assert report =~ "last 5 agreed: no (4 of 5 consecutive followed builds)"
    assert report =~ "runner watch: 88 agree, 1 disagree (1 with no matching row)"
    assert report =~ "Phase W bar: not met"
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
        at = "2026-12-#{day}T00:00:0#{index}Z"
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
          :partway when index < 2 -> [line("Stage log", stage)]
          :gap when index == 2 -> [line("Stage log", stage)]
          _ -> [line("Stage log", stage), line("Runner", watch)]
        end
      end)

    File.write!(path, entries)
  end

  defp record(repo, name) do
    File.cp!(Path.join(@fixtures, "#{name}.json"), Path.join(repo, "tally.json"))
  end

  defp line(prefix, entry), do: ["- ", prefix, ": ", JSON.encode!(entry), "\n"]
end
