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

    for script <- ["ready-repos.py", "go-state.py", "loop_record.py", "launch.py", "closeout.py"],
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

  test "watch appends one record for a new coordinator change, even across restart", ctx do
    closing = loop(ctx.repo, "demo-1", "close-out", "merged")
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)
    assert watch_lines(closing) == []

    append_stage(closing, "close-out", "end", "build retired")
    _ = poll(runner)

    assert [
             %{
               "kind" => "watch",
               "entry_at" => "2026-12-19T21:52:00Z",
               "from" => "close-out",
               "coordinator_to" => "end",
               "runner_to" => "end",
               "agree" => true,
               "facts" => [_ | _],
               "runner_version" => "0.1.0",
               "factory_digest" => digest
             }
           ] = watch_lines(closing)

    assert digest == Foreman.BuildMachine.digest()
    _ = poll(runner)
    :ok = stop_supervised!(Runner)
    _ = Runner.snapshot(start_supervised!({Runner, ctx.opts}))
    assert length(watch_lines(closing)) == 1
    assert Enum.count(calls(ctx.repo), &String.starts_with?(&1, "loop_record.py runner ")) == 1
  end

  test "startup baselines archive and open logs, and restart catches a followed build through end",
       ctx do
    archive = loop(ctx.repo, "demo-old", "close-out", "merged")
    append_stage(archive, "close-out", "end", "build retired")
    active = new_watch_loop(ctx.repo, "demo-live", [])
    log(active, "merge-approval", "integrate", "old unverified approval")
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)
    assert watch_lines(archive) == []
    assert watch_lines(active) == []
    assert bugs(ctx.repo) == []

    log(active, "integrate", "close-out", "merge verified on the base branch")
    _ = poll(runner)
    assert Enum.map(watch_lines(active), & &1["coordinator_to"]) == ["close-out"]
    :ok = stop_supervised!(Runner)

    log(active, "close-out", "end", "build retired")
    _ = Runner.snapshot(start_supervised!({Runner, ctx.opts}))
    assert Enum.map(watch_lines(active), & &1["coordinator_to"]) == ["close-out", "end"]
    assert watch_lines(archive) == []
    assert bugs(ctx.repo) == []
  end

  test "replacing a build process does not turn the archive into new records", ctx do
    archive = loop(ctx.repo, "demo-1", "close-out", "merged")
    append_stage(archive, "close-out", "end", "build retired")
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)
    assert watch_lines(archive) == []

    [{_, repo, _, _}] =
      runner |> Runner.child(DynamicSupervisor) |> DynamicSupervisor.which_children()

    children = Runner.child(repo, DynamicSupervisor)
    [{_, build, _, _}] = DynamicSupervisor.which_children(children)
    monitor = Process.monitor(build)
    :ok = DynamicSupervisor.terminate_child(children, build)
    assert_receive {:DOWN, ^monitor, :process, ^build, :shutdown}

    _ = poll(runner)
    assert watch_lines(archive) == []
  end

  test "a newly seen skills build follows the table at every stage from select through end",
       ctx do
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)
    path = new_watch_loop(ctx.repo, "demo-1", [])

    log(path, "start", "select", "Go ticket selected", "launch.py go --name scratch")
    log(path, "select", "prepare", "Go ticket selected")
    log(path, "prepare", "build", "pi build started", "terminal t9")
    log(path, "build", "review", "report ready", "head #{@head}")

    append_entry(path, %{
      kind: "check",
      check: "review",
      stage: "review",
      head: @head,
      result: "findings"
    })

    log(path, "review", "correct", "review findings sent as a fix round")
    log(path, "correct", "review", "report ready", "head #{@head}")

    append_entry(path, %{
      kind: "check",
      check: "review",
      stage: "review",
      head: @head,
      result: "pass"
    })

    log(path, "review", "publish", "review passed")

    log(
      path,
      "publish",
      "merge-approval",
      "pull request open for the owner's Approve",
      "#{@pull} at #{@head}"
    )

    log(path, "merge-approval", "integrate", "owner approved this head", "#{@pull} at #{@head}")
    log(path, "integrate", "close-out", "merge verified on the base branch", @pull)
    log(path, "close-out", "end", "build retired")

    _ = poll(runner)

    assert Enum.map(watch_lines(path), &{&1["runner_to"], &1["agree"]}) ==
             Enum.map(
               ~w(select prepare build review correct review publish merge-approval integrate close-out end),
               &{&1, true}
             )

    assert for(
             watch <- watch_lines(path),
             "input inferred from coordinator destination" in watch["facts"],
             do: {watch["from"], watch["coordinator_to"]}
           ) == [{"build", "review"}, {"correct", "review"}]
  end

  test "watch marks a destination-implied verdict but not a recorded review check", ctx do
    path = new_watch_loop(ctx.repo, "demo-1", [])
    log(path, "build", "review", "coordinator started review", "head #{@head}")
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)

    log(path, "review", "correct", "recorded")
    log(path, "correct", "review", "coordinator started review", "head #{@head}")

    append_entry(path, %{
      kind: "check",
      check: "review",
      stage: "review",
      head: @head,
      result: "pass"
    })

    log(path, "review", "publish", "recorded")
    _ = poll(runner)

    assert [%{"agree" => true, "facts" => inferred}, %{"agree" => true, "facts" => checked}] =
             Enum.filter(watch_lines(path), &(&1["from"] == "review"))

    assert "input inferred from coordinator destination" in inferred

    assert "verdict findings implied by next stage; historical review document unavailable" in inferred

    refute "input inferred from coordinator destination" in checked
    assert "verdict pass (stage check)" in checked
  end

  test "a recorded verdict and visibility can predict a different stage from the coordinator",
       ctx do
    path = new_watch_loop(ctx.repo, "demo-1", ["design"])
    log(path, "build", "review", "report ready", "head #{@head}")
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)

    append_entry(path, %{
      kind: "check",
      check: "review",
      stage: "review",
      head: @head,
      result: "pass"
    })

    log(path, "review", "publish", "review passed")
    _ = poll(runner)

    assert [%{"runner_to" => "try-it", "coordinator_to" => "publish", "agree" => false}] =
             watch_lines(path)
  end

  test "specified work skips design but the table still requires try-it", ctx do
    path = new_watch_loop(ctx.repo, "demo-1", [])
    [ticket] = read_answers(ctx.repo)["docket ls --json"]

    ticket =
      Map.put(ticket, "body", "## Visual change\nSpecified\n> Pin copy to the supplied text.\n")

    respond(ctx.repo, %{"docket ls --json" => [ticket]})
    log(path, "select", "prepare", "Go ticket selected")
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)

    log(path, "prepare", "build", "pi build started")
    log(path, "build", "review", "report ready", "head #{@head}")
    log(path, "review", "try-it", "review passed")
    _ = poll(runner)

    assert Enum.map(watch_lines(path), &{&1["runner_to"], &1["agree"]}) ==
             [{"build", true}, {"review", true}, {"try-it", true}]
  end

  test "watch does not accept recovery onto a different state", ctx do
    path = new_watch_loop(ctx.repo, "demo-1", [])
    log(path, "prepare", "build", "pi build started")
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)

    append_entry(path, %{
      kind: "event",
      event: "hold",
      stage: "build",
      state: "building",
      cause: "usage-limit"
    })

    append_entry(path, %{
      kind: "event",
      event: "recovery",
      stage: "build",
      outcome: "resume",
      resume_at: "reviewing"
    })

    log(path, "build", "review", "resumed at review")
    _ = poll(runner)

    assert [%{"runner_to" => nil, "coordinator_to" => "review", "agree" => false}] =
             watch_lines(path)
  end

  test "a change with no table row files one bug from the watched ticket, including after restart",
       ctx do
    path = new_watch_loop(ctx.repo, "demo-1", [])
    log(path, "prepare", "build", "pi build started")
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)

    log(path, "build", "integrate", "merge verified on the base branch")
    _ = poll(runner)
    assert [%{"runner_to" => nil, "agree" => false, "facts" => facts}] = watch_lines(path)
    assert "input merge_verified" in facts

    assert [%{"body" => body, "discovered_from" => "demo-1", "type" => "bug"}] = bugs(ctx.repo)
    assert body =~ "build → integrate"
    assert String.ends_with?(body, "## Visual change\nNo\n")

    assert Regex.scan(~r/^## .+$/m, body) |> List.flatten() ==
             [
               "## For you",
               "## Why now",
               "## Touches",
               "## Leaves alone",
               "## How to check",
               "## Risk or cost",
               "## Visual change"
             ]

    _ = poll(runner)
    :ok = stop_supervised!(Runner)
    _ = Runner.snapshot(start_supervised!({Runner, ctx.opts}))
    assert length(bugs(ctx.repo)) == 1
    assert Enum.count(calls(ctx.repo), &String.starts_with?(&1, "docket new ")) == 1
  end

  test "only watching records coordinator changes and never consults the pickup queue", ctx do
    path = new_watch_loop(ctx.repo, "demo-1", [])
    log(path, "prepare", "build", "pi build started")
    select(ctx.repo, "demo-2")
    runner = start_supervised!({Runner, ctx.opts})
    assert Runner.snapshot(runner)[ctx.repo].mode == :watching

    log(path, "build", "review", "report ready")
    _ = poll(runner)
    assert [%{"runner_to" => "review", "agree" => true}] = watch_lines(path)
    refute_received {:effect, _, _}

    assert Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "docket "))
           |> Enum.uniq()
           |> Enum.sort() ==
             ["docket coordinator --json", "docket ls --json", "docket repo status --json"]

    route(ctx.repo, %{"source" => "parked"})
    log(path, "review", "correct", "review findings")
    assert poll(runner)[ctx.repo].mode == :paused
    assert length(watch_lines(path)) == 1
    refute_received {:effect, _, _}

    respond(ctx.repo, %{"docket ready --go --json" => []})
    mode(ctx.repo, "drive")
    route(ctx.repo, %{"source" => "covered", "global_address" => "t0"})
    log(path, "correct", "review", "report ready")
    assert poll(runner)[ctx.repo].mode == :driving
    assert length(watch_lines(path)) == 1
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

    runner =
      start_supervised!(
        {Runner, Keyword.put(ctx.opts, :effects, {Runner.Effects.Unavailable, nil})}
      )

    assert %{state: :held, cause: "missing-rule", error: {:not_implemented, :launch_prepare}} =
             Runner.snapshot(runner)[ctx.repo].builds["demo-1"]

    assert_received {:line, line}
    assert line =~ "scratch demo-1 HOLD missing-rule: {:not_implemented, :launch_prepare}"
    refute File.exists?(Path.join([ctx.repo, "builds", "demo-1", "loop.md"]))
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :held
    refute_received {:line, _}
  end

  test "a driving runner prepares the selected Go ticket and starts a recorded briefer", ctx do
    mode(ctx.repo, "drive")
    select(ctx.repo, "demo-1")
    dir = Path.join([ctx.repo, "builds", "demo-1"])
    File.mkdir_p!(dir)
    loop = Path.join(dir, "loop.md")
    packet = Path.join(dir, "evidence/runner-briefer-1.md")

    stage = fn from, to ->
      "- Stage log: " <>
        JSON.encode!(%{kind: "stage", graph: "allowed", from: from, to: to, foreman: "t75"}) <>
        "\n"
    end

    prepared =
      "- Coordinator: t75\n- Base SHA: #{@head}\n" <>
        stage.("start", "select") <> stage.("select", "prepare")

    respond(ctx.repo, %{
      "launch.py prepare demo-1 --name demo-1 --branch feat/demo-1" => %{
        "$write" => [loop, prepared],
        "body" => dir
      },
      "launch.py worker briefer demo-1 --round 1 --packet #{packet}" => %{
        address: "t9",
        worker: "briefer",
        harness: "pi",
        model: "provider/model",
        round: 1,
        timeout_seconds: 900
      }
    })

    opts = ctx.opts |> Keyword.delete(:effects) |> Keyword.put(:terminal, "t75")
    runner = start_supervised!({Runner, opts})
    assert Runner.snapshot(runner)[ctx.repo].builds["demo-1"].state == :briefing
    assert_received {:line, line}
    assert line =~ "AGENT briefer t9"
    assert File.read!(loop) =~ ~s("kind": "agent")
    assert File.read!(packet) =~ "result"
  end

  test "an ended briefer without fills holds rather than launching", ctx do
    mode(ctx.repo, "drive")
    path = loop(ctx.repo, "demo-1", "prepare", "prepared")

    receipt = %{
      kind: "agent",
      at: DateTime.utc_now(),
      worker: "briefer",
      harness: "pi",
      model: "provider/model",
      terminal: "t9",
      round: 1,
      head: @head,
      inputs: []
    }

    File.write!(path, "- Runner: " <> JSON.encode!(receipt) <> "\n", [:append])
    respond(ctx.repo, %{"hc get t9 --json" => %{address: "t9", state: "finished", exit_code: 0}})
    opts = ctx.opts |> Keyword.delete(:effects) |> Keyword.put(:terminal, "t75")
    runner = start_supervised!({Runner, opts})

    assert %{state: :held, cause: "agent-failed"} =
             Runner.snapshot(runner)[ctx.repo].builds["demo-1"]

    refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "launch.py start "))
  end

  test "a restarted runner does not repeat a launch whose native start was unconfirmed", ctx do
    mode(ctx.repo, "drive")
    path = loop(ctx.repo, "demo-1", "prepare", "prepared")

    receipt = %{
      kind: "agent",
      at: DateTime.utc_now(),
      worker: "briefer",
      harness: "pi",
      model: "provider/model",
      terminal: "t9",
      round: 1,
      head: @head,
      inputs: []
    }

    File.write!(
      path,
      "- Coordinator: t75\n- Brief: builds/demo-1/brief.md\n- Launch: attempted\n- Startup: state=live status=idle turn=0\n- Runner: " <>
        JSON.encode!(receipt) <> "\n",
      [:append]
    )

    doc(ctx.repo, "demo-1", "brief.md", "## Done when\nGate: `mix precommit`\n")

    doc(
      ctx.repo,
      "demo-1",
      "evidence/runner-briefer-1-result.md",
      "## Done when\nGate: `mix precommit`\n"
    )

    respond(ctx.repo, %{
      "hc get t9 --json" => %{address: "t9", state: "finished", exit_code: 0},
      "launch.py start demo-1" => %{"$raw" => "t8\n"}
    })

    opts = ctx.opts |> Keyword.delete(:effects) |> Keyword.put(:terminal, "t75")
    runner = start_supervised!({Runner, opts})

    assert %{state: :held, cause: "launch-failed"} =
             Runner.snapshot(runner)[ctx.repo].builds["demo-1"]

    refute "launch.py start demo-1" in calls(ctx.repo)
  end

  test "a finished reviewer without a verdict holds that build", ctx do
    mode(ctx.repo, "drive")
    path = loop(ctx.repo, "demo-1", "review", "head #{@head}")

    receipt = %{
      kind: "agent",
      at: DateTime.utc_now(),
      worker: "reviewer",
      harness: "pi",
      model: "provider/model",
      terminal: "t9",
      round: 1,
      head: @head,
      inputs: []
    }

    File.write!(path, "- Runner: " <> JSON.encode!(receipt) <> "\n", [:append])

    respond(ctx.repo, %{
      "hc get t9 --json" => %{address: "t9", state: "finished", exit_code: 0},
      "hc ls --json --label ticket=demo-1 --label runner.worker=reviewer" => terminals([])
    })

    opts = ctx.opts |> Keyword.delete(:effects) |> Keyword.put(:terminal, "t75")
    runner = start_supervised!({Runner, opts})

    assert %{state: :held, cause: "agent-failed"} =
             Runner.snapshot(runner)[ctx.repo].builds["demo-1"]
  end

  test "exactly one fresh reviewer follows a stale verdict", ctx do
    mode(ctx.repo, "drive")
    head = scratch_head(ctx.repo)
    path = loop(ctx.repo, "demo-1", "review", "head #{@head}")
    dir = Path.dirname(path)
    File.write!(path, "- Branch: feat/demo-1\n- Base SHA: #{head}\n", [:append])
    meta = %{worker: "reviewer", model: "provider/model", harness: "pi"}

    receipt =
      Map.merge(meta, %{
        kind: "agent",
        at: DateTime.utc_now(),
        terminal: "t9",
        round: 1,
        head: @head,
        inputs: []
      })

    File.write!(path, "- Runner: " <> JSON.encode!(receipt) <> "\n", [:append])
    doc(ctx.repo, "demo-1", "review.md", "stale verdict 1\n")
    File.cp!(@fixture, Path.join(ctx.opts[:dispatch], "validate_result.py"))

    first = %{
      ticket: "demo-1",
      verdict: "pass",
      round: 1,
      base: head,
      head: @head,
      reviewer: Map.put(meta, :terminal, "t9")
    }

    second = %{first | round: 2, reviewer: Map.put(meta, :terminal, "t10")}

    start =
      "launch.py worker reviewer demo-1 --round 2 --packet #{dir}/evidence/runner-reviewer-2.md"

    respond(ctx.repo, %{
      "hc get t9 --json" => %{address: "t9", state: "finished", exit_code: 0},
      "hc get t10 --json" => %{address: "t10", state: "finished", exit_code: 0},
      "validate_result.py verdict #{dir}/review.md" => first,
      "validate_result.py verdict #{dir}/review-r2.md" => second,
      start => Map.merge(meta, %{address: "t10", round: 2, timeout_seconds: 1800})
    })

    opts = ctx.opts |> Keyword.delete(:effects) |> Keyword.put(:terminal, "t75")
    runner = start_supervised!({Runner, opts})
    assert Runner.snapshot(runner)[ctx.repo].builds["demo-1"].state == :reviewing
    assert start in calls(ctx.repo)
    doc(ctx.repo, "demo-1", "review-r2.md", "stale verdict 2\n")
    assert %{state: :held, cause: "agent-failed"} = poll(runner)[ctx.repo].builds["demo-1"]

    assert [^start] =
             Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker reviewer "))
  end

  test "PR writer result reaches closeout publish with the brief gate", ctx do
    mode(ctx.repo, "drive")
    head = scratch_head(ctx.repo)
    path = loop(ctx.repo, "demo-1", "publish", "head #{head}")
    File.write!(path, "- Branch: feat/demo-1\n", [:append])

    receipt = %{
      kind: "agent",
      at: DateTime.utc_now(),
      worker: "writer",
      harness: "pi",
      model: "provider/model",
      terminal: "t9",
      round: 1,
      head: head,
      inputs: ["publish"]
    }

    File.write!(path, "- Runner: " <> JSON.encode!(receipt) <> "\n", [:append])
    File.write!(path, "- Brief: builds/demo-1/brief.md\n", [:append])
    doc(ctx.repo, "demo-1", "brief.md", "## Done when\nGate: `mix precommit`\n")
    body = "## Summary\nDemo\n\n## Evidence\nTested\n\n## Merge Danger\nNone\n"
    doc(ctx.repo, "demo-1", "evidence/runner-writer-1-result.md", "Title: Demo\n\n" <> body)

    respond(ctx.repo, %{
      "hc get t9 --json" => %{address: "t9", state: "finished", exit_code: 0},
      "closeout.py publish demo-1 --title Demo --gate mix precommit" => %{"$raw" => @pull <> "\n"}
    })

    opts = ctx.opts |> Keyword.delete(:effects) |> Keyword.put(:terminal, "t75")
    runner = start_supervised!({Runner, opts})
    assert Runner.snapshot(runner)[ctx.repo].builds["demo-1"].state == :publishing
    assert "closeout.py publish demo-1 --title Demo --gate mix precommit" in calls(ctx.repo)
    assert File.read!(Path.join([ctx.repo, "builds", "demo-1", "pr.md"])) == body
  end

  test "approval never runs a merge line pinned to another head", ctx do
    mode(ctx.repo, "drive")
    loop(ctx.repo, "demo-1", "merge-approval", "#{@pull} at #{@head}")
    other_head = String.duplicate("b", 40)

    respond(ctx.repo, %{
      "docket pull show #{@pull} --json" => %{
        pull_answer()
        | approved: true,
          approved_at: "2026-12-19T21:53:00Z",
          reason: "owner_approved"
      },
      "closeout.py approved demo-1" => %{
        "$raw" =>
          "approved #{@pull}\ngh pr merge 12 --merge --repo example/scratch --match-head-commit #{other_head}\n"
      }
    })

    opts = ctx.opts |> Keyword.delete(:effects) |> Keyword.put(:terminal, "t75")
    runner = start_supervised!({Runner, opts})
    assert Runner.snapshot(runner)[ctx.repo].builds["demo-1"].state == :held
    assert "closeout.py approved demo-1" in calls(ctx.repo)
    refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "gh pr merge"))
  end

  test "a failed merge regates once before retrying the guarded line", ctx do
    mode(ctx.repo, "drive")
    path = loop(ctx.repo, "demo-1", "merge-approval", "#{@pull} at #{@head}")
    File.write!(path, "- Brief: builds/demo-1/brief.md\n", [:append])
    doc(ctx.repo, "demo-1", "brief.md", "## Done when\nGate: `mix precommit`\n")
    merge = "gh pr merge 12 --merge --repo example/scratch --match-head-commit #{@head}"
    approved = "closeout.py approved demo-1"
    regate = "closeout.py regate demo-1 --gate mix precommit"

    respond(ctx.repo, %{
      "docket pull show #{@pull} --json" => %{
        pull_answer()
        | approved: true,
          approved_at: "2026-12-19T21:53:00Z",
          reason: "owner_approved"
      },
      approved => %{"$raw" => "approved #{@pull}\n#{merge}\n"},
      merge => %{"$raw" => "", "$exit" => 1},
      regate => %{"$raw" => "regate demo-1: ok\n"}
    })

    opts =
      ctx.opts
      |> Keyword.delete(:effects)
      |> Keyword.put(:terminal, "t75")
      |> with_stub_merge(ctx.root)

    runner = start_supervised!({Runner, opts})
    assert Runner.snapshot(runner)[ctx.repo].builds["demo-1"].state == :merging
    respond(ctx.repo, %{merge => %{"$raw" => "merged\n"}})
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :merging

    assert Enum.filter(calls(ctx.repo), &(&1 in [approved, merge, regate])) == [
             approved,
             merge,
             regate,
             approved,
             merge
           ]
  end

  test "evidence writer supplies retire before a fresh follow-up", ctx do
    mode(ctx.repo, "drive")
    path = loop(ctx.repo, "demo-1", "close-out", "merged")

    receipt = %{
      kind: "agent",
      at: DateTime.utc_now(),
      worker: "writer",
      harness: "pi",
      model: "provider/model",
      terminal: "t9",
      round: 1,
      head: @head,
      inputs: ["close-out"]
    }

    File.write!(path, "- Runner: " <> JSON.encode!(receipt) <> "\n", [:append])
    dir = Path.dirname(path)

    doc(
      ctx.repo,
      "demo-1",
      "evidence/runner-writer-1-result.md",
      "Verified the gates and merge.\n"
    )

    respond(ctx.repo, %{
      "hc get t9 --json" => %{address: "t9", state: "finished", exit_code: 0},
      "closeout.py retire demo-1 --close Verified the gates and merge." => %{
        "$raw" => "ticket demo-1: closed\n"
      },
      "launch.py worker follow-up demo-1 --round 1 --packet #{dir}/evidence/runner-follow-up-1.md" =>
        %{
          address: "t10",
          worker: "follow-up",
          harness: "pi",
          model: "provider/model",
          round: 1,
          timeout_seconds: 1200
        }
    })

    opts = ctx.opts |> Keyword.delete(:effects) |> Keyword.put(:terminal, "t75")
    runner = start_supervised!({Runner, opts})
    assert Runner.snapshot(runner)[ctx.repo].builds["demo-1"].state == :closing

    assert ["closeout.py retire " <> _, "launch.py worker follow-up " <> _] =
             Enum.filter(
               calls(ctx.repo),
               &String.starts_with?(&1, ["closeout.py retire ", "launch.py worker follow-up "])
             )
  end

  @tag timeout: 120_000
  test "script-backed scratch build goes from select to end once", ctx do
    mode(ctx.repo, "drive")
    select(ctx.repo, "demo-1")
    dir = Path.join([ctx.repo, "builds", "demo-1"])
    loop = Path.join(dir, "loop.md")
    head = scratch_head(ctx.repo)

    opts =
      ctx.opts
      |> Keyword.delete(:effects)
      |> Keyword.put(:terminal, "t75")
      |> with_stub_merge(ctx.root)

    stage = fn from, to, evidence ->
      "- Stage log: " <>
        JSON.encode!(%{
          kind: "stage",
          graph: "allowed",
          from: from,
          to: to,
          foreman: "t75",
          reason: to,
          evidence: evidence,
          at: "2026-12-19T21:52:00Z"
        }) <> "\n"
    end

    append = fn text, stdout -> %{"$append" => [loop, text], "$raw" => stdout} end

    worker = fn name, round, address ->
      {"launch.py worker #{name} demo-1 --round #{round} --packet #{dir}/evidence/runner-#{name}-#{round}.md",
       %{
         address: address,
         worker: name,
         harness: "pi",
         model: "provider/model",
         round: round,
         timeout_seconds: 900
       }}
    end

    ended = fn address ->
      {"hc get #{address} --json", %{address: address, state: "finished", exit_code: 0}}
    end

    brief = Path.join(dir, "brief.md")
    report = Path.join(dir, "report.md")
    review = Path.join(dir, "review.md")
    body = "## Summary\nDemo\n\n## Evidence\nTested\n\n## Merge Danger\nNone\n"

    prepared =
      "- Coordinator: t75\n- Base SHA: #{head}\n- Branch: feat/demo-1\n- Brief: #{brief}\n- Report: #{report}\n" <>
        stage.("start", "select", "prepared") <> stage.("select", "prepare", "prepared")

    app = %{id: "demo-1", status: "in_progress", visual: "no"}
    approval = %{pull_answer() | head: head}
    merge = "gh pr merge 12 --merge --repo example/scratch --match-head-commit #{head}"

    publish_stage =
      "loop_record.py stage demo-1 --to publish --reason review passed; writing the PR --evidence head #{head} --foreman t75 --head #{head} --review-result pass --review-evidence #{review}"

    prepare = "launch.py prepare demo-1 --name demo-1 --branch feat/demo-1"

    expected = [
      prepare,
      elem(worker.("briefer", 1, "t9"), 0),
      "launch.py fill demo-1 --from #{dir}/evidence/runner-briefer-1-result.md",
      "launch.py start demo-1",
      "launch.py review-start demo-1",
      elem(worker.("reviewer", 1, "t10"), 0),
      publish_stage,
      elem(worker.("writer", 1, "t11"), 0),
      "closeout.py publish demo-1 --title Demo --gate mix precommit",
      "closeout.py approved demo-1",
      merge,
      "sync-main.py .",
      "closeout.py install demo-1",
      elem(worker.("writer", 2, "t12"), 0),
      "closeout.py retire demo-1 --close Verified.",
      elem(worker.("follow-up", 1, "t13"), 0)
    ]

    doc(ctx.repo, "demo-1", "brief.md", "## Done when\n<<FILL: Done when>>\n")
    File.cp!(@fixture, Path.join(ctx.opts[:dispatch], "sync-main.py"))
    File.cp!(@fixture, Path.join(ctx.opts[:dispatch], "validate_result.py"))

    respond(
      ctx.repo,
      Map.new([
        worker.("briefer", 1, "t9"),
        worker.("reviewer", 1, "t10"),
        worker.("writer", 1, "t11"),
        worker.("writer", 2, "t12"),
        worker.("follow-up", 1, "t13"),
        ended.("t9"),
        ended.("t10"),
        ended.("t11"),
        ended.("t12"),
        ended.("t13"),
        {prepare, %{"$write" => [loop, prepared], "body" => dir}},
        {Enum.at(expected, 2),
         %{"$write" => [brief, "## Done when\nGate: `mix precommit`\n"], "body" => brief}},
        {"launch.py start demo-1", append.(stage.("prepare", "build", "terminal t8"), "t8\n")},
        {"launch.py review-start demo-1", append.(stage.("build", "review", "head #{head}"), "")},
        {publish_stage, append.(stage.("review", "publish", "head #{head}"), "")},
        {"closeout.py publish demo-1 --title Demo --gate mix precommit",
         append.(stage.("publish", "merge-approval", "#{@pull} at #{head}"), @pull <> "\n")},
        {"closeout.py approved demo-1",
         append.(
           stage.("merge-approval", "integrate", "#{@pull} at #{head}"),
           "approved #{@pull}\n#{merge}\n"
         )},
        {merge, %{"$raw" => "merged\n"}},
        {"sync-main.py .", %{"$raw" => "synced\n"}},
        {"closeout.py install demo-1", %{"$raw" => "nothing to install\n"}},
        {"closeout.py retire demo-1 --close Verified.",
         append.(
           stage.("integrate", "close-out", @pull) <> stage.("close-out", "end", "retired"),
           "ticket demo-1: closed\n"
         )},
        {"docket ls --json", [app]},
        {"docket pull show #{@pull} --json", approval},
        {"hc ls --json --label ticket=demo-1", terminals([])},
        {"hc ls --json --label ticket=demo-1 --label runner.worker=reviewer", terminals([])},
        {"validate_result.py verdict #{review}",
         %{
           ticket: "demo-1",
           verdict: "pass",
           round: 1,
           base: head,
           head: head,
           reviewer: %{
             worker: "reviewer",
             terminal: "t10",
             harness: "pi",
             model: "provider/model"
           }
         }}
      ])
    )

    runner = start_supervised!({Runner, opts})
    view = fn -> poll(runner)[ctx.repo].builds["demo-1"] end
    assert Runner.snapshot(runner)[ctx.repo].builds["demo-1"].state == :briefing

    doc(
      ctx.repo,
      "demo-1",
      "evidence/runner-briefer-1-result.md",
      "## Done when\nGate: `mix precommit`\n"
    )

    assert view.().state == :launching
    assert view.().state == :building
    doc(ctx.repo, "demo-1", "report.md", "Demo report\n")
    assert view.().state == :reviewing

    doc(
      ctx.repo,
      "demo-1",
      "review.md",
      "---\nverdict: pass\nticket: demo-1\nround: 1\nbase: #{head}\nhead: #{head}\n---\n"
    )

    assert view.().state == :writing_pr
    doc(ctx.repo, "demo-1", "evidence/runner-writer-1-result.md", "Title: Demo\n\n" <> body)
    assert view.().state == :publishing
    assert view.().state == :awaiting_approve
    assert view.().state == :awaiting_approve
    refute merge in calls(ctx.repo)
    before = Enum.filter(calls(ctx.repo), &(&1 in expected))
    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, opts})
    assert Runner.snapshot(runner)[ctx.repo].builds["demo-1"].state == :awaiting_approve
    assert Enum.filter(calls(ctx.repo), &(&1 in expected)) == before
    view = fn -> poll(runner)[ctx.repo].builds["demo-1"] end

    respond(ctx.repo, %{
      "docket pull show #{@pull} --json" => %{
        approval
        | approved: true,
          approved_at: "2026-12-19T21:53:00Z",
          reason: "owner_approved"
      }
    })

    assert view.().state == :merging
    assert view.().state == :closing
    doc(ctx.repo, "demo-1", "evidence/runner-writer-2-result.md", "Verified.\n")
    assert view.().state == :closing

    doc(
      ctx.repo,
      "demo-1",
      "evidence/runner-follow-up-1-result.md",
      "No new work. README unchanged.\n"
    )

    assert view.().state == :done
    assert view.().state == :done
    assert Enum.filter(calls(ctx.repo), &(&1 in expected)) == expected

    assert Enum.count(
             String.split(File.read!(loop), "\n"),
             &String.starts_with?(&1, "- Runner: ")
           ) == 10

    transitions =
      for {:line, line} <- drain_lines(),
          String.contains?(line, " → "),
          do: line |> String.split("demo-1 ") |> List.last() |> String.split(" (") |> hd()

    assert transitions == [
             "start → select",
             "select → prepare",
             "prepare → build",
             "build → review",
             "review → publish",
             "publish → merge-approval",
             "merge-approval → integrate",
             "integrate → close-out",
             "close-out → end"
           ]

    assert Enum.all?(
             for(
               "- Stage log: " <> json <- String.split(File.read!(loop), "\n"),
               do: JSON.decode!(json)
             ),
             &(&1["foreman"] == "t75")
           )
  end

  defp drain_lines(acc \\ []) do
    receive do
      {:line, _} = line -> drain_lines([line | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  defp with_stub_merge(opts, root) do
    bindir = Path.join(root, "bin")
    File.mkdir!(bindir)
    File.cp!(@fixture, Path.join(bindir, "gh"))
    File.chmod!(Path.join(bindir, "gh"), 0o755)

    command =
      Keyword.put(opts[:command], :env, %{"PATH" => bindir <> ":" <> System.fetch_env!("PATH")})

    Keyword.put(opts, :command, command)
  end

  defp scratch_head(repo) do
    git = fn args ->
      assert {out, 0} = System.cmd("git", args, cd: repo)
      String.trim(out)
    end

    git.(["init", "-qb", "feat/demo-1"])

    git.([
      "-c",
      "user.name=Fixture",
      "-c",
      "user.email=fixture@example.test",
      "commit",
      "--allow-empty",
      "-qm",
      "demo"
    ])

    git.(["rev-parse", "HEAD"])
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

  defp bugs(repo), do: Enum.filter(read_answers(repo)["docket ls --json"], &(&1["type"] == "bug"))

  defp read_answers(repo), do: repo |> Path.join("answers.json") |> File.read!() |> JSON.decode!()

  defp answers(repo, data), do: File.write!(Path.join(repo, "answers.json"), JSON.encode!(data))

  defp new_watch_loop(repo, ticket, labels) do
    respond(repo, %{
      "docket ls --json" => [
        %{"id" => ticket, "type" => "task", "labels" => labels, "status" => "open"}
      ]
    })

    doc(repo, ticket, "loop.md", "# Loop: #{ticket}\n")
    Path.join([repo, "builds", ticket, "loop.md"])
  end

  defp log(path, from, to, reason, evidence \\ "recorded") do
    append_entry(path, %{
      at: "2026-12-19T21:52:00Z",
      kind: "stage",
      from: from,
      to: to,
      reason: reason,
      graph: "allowed",
      evidence: evidence,
      foreman: "t0"
    })
  end

  defp append_entry(path, entry),
    do: File.write!(path, "- Stage log: " <> JSON.encode!(entry) <> "\n", [:append])

  defp watch_lines(path) do
    for "- Runner: " <> json <- path |> File.read!() |> String.split("\n"),
        entry = JSON.decode!(json),
        entry["kind"] == "watch",
        do: entry
  end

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
    path = Path.join([repo, "builds", ticket, name])
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, contents)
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
