defmodule Foreman.RunnerTest do
  use ExUnit.Case, async: true

  alias Foreman.Runner

  defmodule Effects do
    @behaviour Foreman.Runner.Effects
    @impl true
    def run(effect, context, observer) do
      send(observer, {:effect, context.ticket, effect})

      case effect do
        {:start_reviewer, _} -> {:ok, [{:agent, "reviewer", "t9"}]}
        _ -> {:ok, []}
      end
    end
  end

  @head String.duplicate("a", 40)
  @pull "https://github.com/example/scratch/pull/12"
  @fixture Path.expand("../fixtures/runner/dispatch.py", __DIR__)

  setup_all do
    Foreman.FactorySnapshot.with_pinned!(fn snapshot ->
      %{factory: snapshot.factory, checker: snapshot.parser}
    end)
  end

  setup %{factory: factory, checker: checker_code} do
    name = "foreman-runner-#{System.pid()}-#{System.unique_integer([:positive])}"
    root = Path.join(System.tmp_dir!(), name)
    File.mkdir!(root)
    on_exit(fn -> File.rm_rf!(root) end)
    dispatch = Path.join(root, "dispatch")
    File.mkdir_p!(dispatch)

    for script <- ["ready-repos.py", "go-state.py"],
        do: File.cp!(@fixture, Path.join(dispatch, script))

    hooks = Path.join(root, "hooks")
    File.mkdir_p!(hooks)

    for name <- ["block-dangerous-shell.sh", "block-sensitive-commit.sh"] do
      path = Path.join(hooks, name)
      File.write!(path, "#!/bin/sh\nexit 0\n")
      File.chmod!(path, 0o755)
    end

    checker = Path.join(hooks, "check-file.py")
    File.write!(checker, "print('allow')\n")
    repo = Path.join(root, "scratch")
    File.mkdir_p!(repo)
    File.touch!(Path.join(repo, "docket.toml"))
    reg = %{"repo" => repo, "tracker" => "files", "tickets" => []}
    answers(root, %{"ready-repos.py #{root}" => [reg]})
    answers(repo, baseline(repo))

    File.mkdir_p!(Path.join(root, "factory"))
    File.mkdir_p!(Path.join(root, "scripts"))
    File.write!(Path.join([root, "factory", "factory.yaml"]), factory)
    File.write!(Path.join([root, "scripts", "check_factory.py"]), checker_code)

    observer = self()

    opts = [
      skills_checkout: root,
      cwd: root,
      discovery_root: root,
      dispatch: dispatch,
      effects: {Effects, observer},
      output: fn line -> send(observer, {:line, line}) end,
      docket: ["python3", @fixture, "docket"],
      hc: ["python3", @fixture, "hc"],
      poll: :manual,
      command: [hooks_dir: hooks, destination_checker: checker]
    ]

    %{opts: opts, repo: repo, root: root}
  end

  test "restart reconstructs review and merge approval without repeating work", ctx do
    mode(ctx.repo, "drive")
    review = loop(ctx.repo, "demo-1", "review", "head #{@head}")
    approval = loop(ctx.repo, "demo-2", "merge-approval", "#{@pull} at #{@head}")
    doc(ctx.repo, "demo-1", "report.md", "## Report\n")
    doc(ctx.repo, "demo-2", "report.md", "## Report\n")
    verdict(ctx.repo, "demo-2")

    respond(ctx.repo, %{
      "hc ls --json --label ticket=demo-1 --label runner.worker=reviewer" => terminals(["t1"]),
      "docket pull show #{@pull} --json" => %{"$exit" => 1, "body" => pull_answer()}
    })

    before = Enum.map([review, approval], &File.read!/1)

    for _ <- 1..2 do
      supervisor = start_supervised!({Runner, ctx.opts})

      assert %{"demo-1" => %{state: :reviewing}, "demo-2" => %{state: :awaiting_approve}} =
               Runner.snapshot(supervisor)[ctx.repo].builds

      :ok = stop_supervised!(Runner)
    end

    refute_received {:effect, _, _}
    assert Enum.map([review, approval], &File.read!/1) == before
    assert calls(ctx.repo) |> Enum.count(&(&1 == "docket pull show #{@pull} --json")) == 2
  end

  test "a live reviewer and same-head verdict hold only that build on rebuild", ctx do
    loop(ctx.repo, "demo-1", "review", "head #{@head}")
    doc(ctx.repo, "demo-1", "report.md", "## Report\n")
    verdict(ctx.repo, "demo-1")
    loop(ctx.repo, "demo-2", "merge-approval", "#{@pull} at #{@head}")

    respond(ctx.repo, %{
      "hc ls --json --label ticket=demo-1 --label runner.worker=reviewer" => terminals(["t1"]),
      "docket pull show #{@pull} --json" => pull_answer()
    })

    supervisor = start_supervised!({Runner, ctx.opts})

    assert %{
             "demo-1" => %{state: :held, cause: :rebuild},
             "demo-2" => %{state: :awaiting_approve}
           } =
             Runner.snapshot(supervisor)[ctx.repo].builds
  end

  test "the claimed step rereads mode after the poll, instead of trusting cached driving", ctx do
    mode_path = mode(ctx.repo, "drive")
    select(ctx.repo, "demo-1")

    respond(ctx.repo, %{
      "docket ready --go --json" => %{
        "$write" => [mode_path, "x-house:\n  runner: watch\n"],
        "body" => [granted("demo-1")]
      }
    })

    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)
    refute_received {:effect, _, _}
    assert Runner.snapshot(runner)[ctx.repo].mode == :watching
  end

  test "park and unpark stop and resume only the affected repo on poll", ctx do
    other = Path.join(ctx.root, "other")
    File.mkdir_p!(other)
    File.touch!(Path.join(other, "docket.toml"))
    answers(other, baseline(other))

    answers(ctx.root, %{
      "ready-repos.py #{ctx.root}" =>
        Enum.map([ctx.repo, other], &%{"repo" => &1, "tracker" => "files", "tickets" => []})
    })

    mode(ctx.repo, "drive")
    mode(other, "drive")
    runner = start_supervised!({Runner, ctx.opts})
    assert Runner.snapshot(runner)[ctx.repo].mode == :driving

    select(ctx.repo, "demo-1")
    select(other, "other-1")
    route(ctx.repo, %{"source" => "parked"})
    view = poll(runner)
    assert view[ctx.repo].mode == :paused
    assert view[other].builds["other-1"].state == :briefing
    assert_receive {:effect, "other-1", {:launch_prepare, nil}}
    refute_received {:effect, "demo-1", _}

    route(ctx.repo, %{"source" => "covered", "global_address" => "t0"})
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :briefing
    assert_receive {:effect, "demo-1", {:launch_prepare, nil}}
    refute_received {:effect, "other-1", {:launch_prepare, nil}}
  end

  test "missing mode or watch only reads; drive then watch take effect on the next poll", ctx do
    select(ctx.repo, "demo-1")
    runner = start_supervised!({Runner, ctx.opts})
    assert Runner.snapshot(runner)[ctx.repo].mode == :watching
    refute_received {:effect, _, _}

    mode(ctx.repo, "drive")
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :briefing
    assert_receive {:effect, "demo-1", {:launch_prepare, nil}}

    mode(ctx.repo, "watch")
    select(ctx.repo, "demo-2")
    assert poll(runner)[ctx.repo].mode == :watching
    refute_received {:effect, "demo-2", _}
  end

  test "a live repo coordinator takes over within one poll without a duplicate step", ctx do
    mode(ctx.repo, "drive")
    select(ctx.repo, "demo-1")
    runner = start_supervised!({Runner, ctx.opts})
    assert Runner.snapshot(runner)[ctx.repo].builds["demo-1"].state == :briefing
    assert_receive {:effect, "demo-1", {:launch_prepare, nil}}

    route(ctx.repo, %{"source" => "own", "address" => "t99"})
    select(ctx.repo, "demo-2")
    assert poll(runner)[ctx.repo].mode == :watching
    refute_received {:effect, _, {:launch_prepare, nil}}
  end

  test "a live digest change latches selection off once while in-flight work advances", ctx do
    mode(ctx.repo, "drive")
    closing = loop(ctx.repo, "demo-1", "close-out", "merged")
    loop(ctx.repo, "demo-2", "build", "terminal t2")
    runner = start_supervised!({Runner, ctx.opts})
    assert Runner.snapshot(runner)[ctx.repo].builds["demo-1"].state == :closing

    live = Path.join([ctx.root, "factory", "factory.yaml"])
    compiled_bytes = File.read!(live)
    File.write!(live, compiled_bytes <> "\n# live edit\n")
    append_stage(closing, "close-out", "end", "build retired")
    doc(ctx.repo, "demo-2", "report.md", "## Report\n")
    select(ctx.repo, "demo-3")

    view = poll(runner)[ctx.repo].builds
    assert view["demo-1"].state == :done
    assert view["demo-2"].state == :reviewing
    assert view["demo-3"].state == :waiting
    assert_receive {:effect, "demo-2", {:start_reviewer, nil}}
    assert_receive {:line, "foreman: factory digest changed " <> _}

    File.write!(live, compiled_bytes)
    assert poll(runner)[ctx.repo].builds["demo-3"].state == :waiting
    refute_received {:line, "foreman: factory digest changed " <> _}
    refute_received {:effect, "demo-3", _}

    :ok = stop_supervised!(Runner)
    restarted = start_supervised!({Runner, ctx.opts})
    assert Runner.snapshot(restarted)[ctx.repo].builds["demo-3"].state == :briefing
  end

  test "stdin wakes a read immediately but the message is not report evidence", ctx do
    mode(ctx.repo, "drive")
    loop(ctx.repo, "demo-1", "build", "terminal t1")
    runner = start_supervised!({Runner, Keyword.put(ctx.opts, :input, self())})
    assert Runner.snapshot(runner)[ctx.repo].builds["demo-1"].state == :building
    assert_receive {:io_request, input, reply, _}, 2_000
    before = Enum.count(calls(ctx.repo), &(&1 == "go-state.py"))
    send(input, {:io_reply, reply, "[demo-1 report] claimed-report.md\n"})
    assert_receive {:io_request, ^input, reply, _}, 5_000
    assert Runner.snapshot(runner)[ctx.repo].builds["demo-1"].state == :building
    assert Enum.count(calls(ctx.repo), &(&1 == "go-state.py")) == before + 1
    refute_received {:effect, _, _}

    doc(ctx.repo, "demo-1", "report.md", "## Report\n")
    send(input, {:io_reply, reply, "anything wakes the same read\n"})
    assert_receive {:io_request, ^input, _, _}, 5_000
    assert Runner.snapshot(runner)[ctx.repo].builds["demo-1"].state == :reviewing
    assert_receive {:effect, "demo-1", {:start_reviewer, nil}}
  end

  test "stage, hold, and agent terminal lines match decision 16 exactly", ctx do
    mode(ctx.repo, "drive")
    loop(ctx.repo, "demo-1", "build", "terminal t1")
    loop(ctx.repo, "demo-2", "review", "head #{@head}")
    verdict(ctx.repo, "demo-2")

    respond(ctx.repo, %{
      "hc ls --json --label ticket=demo-2 --label runner.worker=reviewer" => terminals(["t1"])
    })

    runner =
      start_supervised!(
        {Runner, Keyword.put(ctx.opts, :clock, fn -> ~U[2026-12-19 02:03:04Z] end)}
      )

    assert Runner.snapshot(runner)[ctx.repo].builds["demo-2"].state == :held

    assert_received {:line,
                     "02:03:04 scratch demo-2 HOLD rebuild: a live reviewer and a verdict name the same head"}

    doc(ctx.repo, "demo-1", "report.md", "## Report\n")
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :reviewing
    assert_received {:line, "02:03:04 scratch demo-1 build → review (reported)"}
    assert_received {:line, "02:03:04 scratch demo-1 AGENT reviewer t9"}
    refute_received {:line, _}
  end

  test "an unavailable effect holds the build without committing the transition", ctx do
    mode(ctx.repo, "drive")
    select(ctx.repo, "demo-1")
    runner = start_supervised!({Runner, Keyword.delete(ctx.opts, :effects)})

    assert %{state: :held, cause: "missing-rule", error: {:not_implemented, :launch_prepare}} =
             Runner.snapshot(runner)[ctx.repo].builds["demo-1"]

    assert_received {:line, line}
    assert line =~ "scratch demo-1 HOLD missing-rule: {:not_implemented, :launch_prepare}"
    refute File.exists?(Path.join([ctx.repo, "builds", "demo-1", "loop.md"]))
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :held
    refute_received {:line, _}
  end

  defp append_stage(path, from, to, reason) do
    entry = %{
      at: "2026-12-19T21:52:00Z",
      kind: "stage",
      from: from,
      to: to,
      graph: "allowed",
      reason: reason,
      evidence: "retire --close",
      foreman: "t0"
    }

    File.write!(path, "- Stage log: " <> JSON.encode!(entry) <> "\n", [:append])
  end

  defp poll(runner) do
    Runner.poll(runner)
    Runner.snapshot(runner)
  end

  defp route(repo, route), do: respond(repo, %{"docket coordinator --json" => %{repo => route}})

  defp mode(repo, value) do
    dir = Path.join([repo, ".factory", "imports"])
    File.mkdir_p!(dir)
    path = Path.join(dir, "house.yaml")
    File.write!(path, "x-house:\n  runner: #{value}\n")
    path
  end

  defp granted(ticket),
    do: %{
      "id" => ticket,
      "pickup" => "granted",
      "go_from" => "demo-epic",
      "status" => "open",
      "pulls_checked" => true
    }

  defp select(repo, ticket) do
    respond(repo, %{
      "docket ready --go --json" => [granted(ticket)],
      "docket capacity --json" =>
        capacity([
          %{
            "ticket" => ticket,
            "project" => Path.basename(repo),
            "job" => "new",
            "slot" => "shared",
            "at" => "2026-12-19T21:50:00Z",
            "expires" => "2026-12-19T22:00:00Z"
          }
        ])
    })
  end

  defp baseline(repo) do
    %{
      "docket repo status --json" => %{"status" => "Added"},
      "docket coordinator --json" => %{
        "global" => %{"source" => "global", "address" => "t0"},
        repo => %{"source" => "covered", "global_address" => "t0"}
      },
      "docket ready --go --json" => [],
      "docket hold --list --json" => %{},
      "docket question ls --json" => [],
      "docket ls --json" => [],
      "docket capacity --json" => capacity([]),
      "go-state.py" => %{
        "pending_instructions" => [],
        "go_outside_queue" => [],
        "board" => "empty",
        "waiting_for_slot" => [],
        "needs_attention" => [],
        "unreported" => [],
        "stale_holds" => [],
        "finished_epics" => []
      }
    }
  end

  defp capacity(grants) do
    %{
      "limit" => 6,
      "running" => 2,
      "ids" => ["else-1", "else-2"],
      "repo_limit" => nil,
      "repo_running" => 0,
      "remaining" => 4,
      "total" => 6,
      "guaranteed" => 4,
      "shared" => 2,
      "status" => "available",
      "next" => Enum.map(grants, & &1["ticket"]),
      "granted" => grants,
      "waiting" => [],
      "free" => 4 - length(grants),
      "excluded" => %{
        "held" => 0,
        "needs_design" => 0,
        "in_review" => 0,
        "waiting_on_you" => 0,
        "waiting_for_slot" => 0,
        "building" => 0
      }
    }
  end

  defp respond(repo, changes), do: answers(repo, Map.merge(read_answers(repo), changes))

  defp read_answers(repo), do: repo |> Path.join("answers.json") |> File.read!() |> JSON.decode!()

  defp answers(repo, data), do: File.write!(Path.join(repo, "answers.json"), JSON.encode!(data))

  defp calls(repo),
    do: repo |> Path.join("calls") |> File.read!() |> String.split("\n", trim: true)

  defp loop(repo, ticket, stage, evidence) do
    from =
      %{"build" => "prepare", "merge-approval" => "publish", "close-out" => "integrate"}[stage] ||
        "build"

    tickets = read_answers(repo)["docket ls --json"]

    respond(repo, %{
      "docket ls --json" => [%{"id" => ticket, "status" => "open", "stage" => stage} | tickets],
      "hc ls --json --label ticket=#{ticket}" => terminals([])
    })

    doc(
      repo,
      ticket,
      "loop.md",
      "# Loop: #{ticket}\n- Report: builds/#{ticket}/report.md\n" <>
        "- Stage log: " <>
        JSON.encode!(%{
          at: "2026-12-19T21:50:26Z",
          kind: "stage",
          from: from,
          to: stage,
          graph: "allowed",
          reason: "recorded",
          evidence: evidence,
          foreman: "t0"
        }) <> "\n"
    )

    Path.join([repo, "builds", ticket, "loop.md"])
  end

  defp doc(repo, ticket, name, contents) do
    dir = Path.join([repo, "builds", ticket])
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, name), contents)
  end

  defp verdict(repo, ticket) do
    doc(
      repo,
      ticket,
      "review.md",
      "---\nverdict: pass\nticket: #{ticket}\nround: 1\nhead: #{@head}\nbase: #{@head}\n---\n"
    )
  end

  defp terminals(addresses) do
    %{
      "hidden_finished" => 0,
      "machines" => [],
      "terminals" =>
        Enum.map(
          addresses,
          &%{address: &1, state: "live", status: "working", turn: 1, parent: "t0"}
        )
    }
  end

  defp pull_answer do
    %{version: 1, pull: @pull, head: @head, approved: false, approved_at: nil, reason: "missing"}
  end
end
