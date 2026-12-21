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

    for script <- ["ready-repos.py", "go-state.py", "loop_record.py"],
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

  test "watch infers the published approval head from a verified merge catch-up", ctx do
    assert %{"agree" => true, "runner_to" => "integrate", "facts" => facts} =
             watch_skills_merge(ctx)

    assert "approval head 99b7cd1100d8f9c3e2a0aa88828cdd4a6d4badba" in facts
    assert "input inferred from coordinator destination" in facts
    assert "approval inferred from verified merge catch-up row" in facts
    assert bugs(ctx.repo) == []
  end

  test "watch cannot recover a catch-up approval for a different pull request", ctx do
    assert %{"agree" => false, "runner_to" => "merge-approval", "facts" => facts} =
             watch_skills_merge(ctx, %{
               "evidence" => "https://github.com/rpmessner/skills/pull/286"
             })

    assert "approval head unrecoverable" in facts
    refute "input inferred from coordinator destination" in facts
  end

  test "watch does not infer approval from a similar catch-up reason", ctx do
    assert %{"agree" => false, "runner_to" => "merge-approval", "facts" => facts} =
             watch_skills_merge(ctx, %{"reason" => "merge verified on the base branch later"})

    assert "approval head unrecoverable" in facts
    refute "input inferred from coordinator destination" in facts
  end

  test "watch uses the approval head explicitly recorded by closeout.py approved", ctx do
    assert %{"agree" => true, "runner_to" => "integrate", "facts" => facts} =
             watch_skills_merge(ctx, %{
               "reason" => "owner approved this head",
               "evidence" =>
                 "https://github.com/rpmessner/skills/pull/285 at 99b7cd1100d8f9c3e2a0aa88828cdd4a6d4badba"
             })

    assert "approval head 99b7cd1100d8f9c3e2a0aa88828cdd4a6d4badba" in facts
    refute "input inferred from coordinator destination" in facts
  end

  defp watch_skills_merge(ctx, changes \\ %{}) do
    fixture = Path.join(__DIR__, "../fixtures/runner/sk-xr6.33-stages.txt")

    {baseline, [publish, "- Stage log: " <> approval | rest]} =
      fixture |> File.stream!() |> Enum.split(-4)

    path = new_watch_loop(ctx.repo, "sk-xr6.33", [])
    File.write!(path, baseline, [:append])
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)

    File.write!(path, publish, [:append])
    append_entry(path, Map.merge(JSON.decode!(approval), changes))
    File.write!(path, rest, [:append])
    _ = poll(runner)

    [watch] = Enum.filter(watch_lines(path), &(&1["from"] == "merge-approval"))
    watch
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
