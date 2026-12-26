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

  defmodule StubDesignRelay do
    @behaviour Foreman.Runner.Effects

    @impl true
    def run({:relay_answer, _}, %{from: :asked, to: :designing}, test) do
      send(test, :design_answer_relayed)
      {:ok, []}
    end
  end

  @head String.duplicate("a", 40)
  @pull "https://github.com/example/scratch/pull/12"
  @fixture Path.expand("../fixtures/runner/dispatch.py", __DIR__)
  @research_reason "owner accepted the research results"
  @research_accept "demo-q-0123456789abcdef"
  @research_retire "closeout.py retire demo-1 --review"
  @research_send_back "owner sent back the retired research build"
  @research_prepare "launch.py prepare demo-1 --name demo-1-research --branch feat/research"
  @research_evidence "#{@research_accept}; launch.py prepare --name demo-1-research --branch feat/research"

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

    for script <- [
          "ready-repos.py",
          "go-state.py",
          "loop_record.py",
          "launch.py",
          "closeout.py",
          "instruct.py"
        ],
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

  for {kind, labels, destination} <- [
        {"research", ["wayfinder:research"], "close-out"},
        {"code", [], "review"}
      ] do
    test "watch replays recorded research acceptance on a #{kind} ticket", ctx do
      path = new_watch_loop(ctx.repo, "demo-1", unquote(labels))
      log(path, "build", "review", "research report ready")
      runner = start_supervised!({Runner, ctx.opts})
      _ = Runner.snapshot(runner)

      log(path, "review", "close-out", @research_reason, @research_accept)
      _ = poll(runner)

      assert [watch] = watch_lines(path)
      assert watch["runner_to"] == unquote(destination)
      assert watch["agree"] == (unquote(kind) == "research")
      assert "input research_accepted" in watch["facts"]
    end
  end

  for {kind, labels, destination} <- [
        {"research", ["wayfinder:research"], "prepare"},
        {"code", [], "review"}
      ] do
    test "watch replays recorded research Send back on a #{kind} ticket", ctx do
      path = new_watch_loop(ctx.repo, "demo-1", unquote(labels))
      log(path, "build", "review", "research report ready")
      runner = start_supervised!({Runner, ctx.opts})
      _ = Runner.snapshot(runner)

      graph = if unquote(kind) == "research", do: "allowed", else: "off-graph"

      append_entry(path, %{
        kind: "stage",
        at: "2026-12-19T21:53:00Z",
        from: "review",
        to: "prepare",
        reason: @research_send_back,
        evidence: @research_evidence,
        graph: graph,
        foreman: "t0"
      })

      _ = poll(runner)

      assert [watch] = watch_lines(path)
      assert watch["runner_to"] == unquote(destination)
      assert watch["agree"] == (unquote(kind) == "research")
      assert "input research_sent_back" in watch["facts"]
    end
  end

  test "watch agrees on both normal selection moves with the compiled blueprint digest", ctx do
    path = new_watch_loop(ctx.repo, "demo-1", [])
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)

    log(path, "start", "select", "Go ticket selected", "launch.py go --name demo-1-build")
    _ = poll(runner)
    append_stage(path, "select", "prepare", "worktree prepared")
    _ = poll(runner)

    assert Enum.map(watch_lines(path), &{&1["runner_to"], &1["agree"], &1["factory_digest"]}) == [
             {"select", true, Foreman.BuildMachine.digest()},
             {"prepare", true, Foreman.BuildMachine.digest()}
           ]
  end

  test "watch skips every stale move once without filing bugs or replaying the gaps", ctx do
    first = new_watch_loop(ctx.repo, "demo-1", [])
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)

    factory = Path.join(ctx.root, "factory/factory.yaml")
    compiled_contents = File.read!(factory)
    live_contents = compiled_contents <> "\n# scratch change\n"
    File.write!(factory, live_contents)

    log(first, "start", "select", "Go ticket selected", "launch.py go --name demo-1-build")
    _ = poll(runner)
    append_stage(first, "select", "prepare", "worktree prepared")
    _ = poll(runner)
    append_stage(first, "prepare", "build", "pi build started")
    _ = poll(runner)

    second = new_watch_loop(ctx.repo, "demo-2", [])
    log(second, "start", "select", "Go ticket selected", "launch.py go --name demo-2-build")
    _ = poll(runner)
    append_stage(second, "select", "prepare", "worktree prepared")
    _ = poll(runner)

    assert watch_lines(first) == []
    assert watch_lines(second) == []
    assert bugs(ctx.repo) == []

    assert_received {:line, "foreman: factory digest changed " <> notice}
    assert notice =~ "compiled #{Foreman.BuildMachine.digest()}"
    assert notice =~ "live #{Base.encode16(:crypto.hash(:sha256, live_contents), case: :lower)}"
    assert notice =~ "watch comparisons skipped"
    refute_received {:line, "foreman: factory digest changed " <> _}

    File.write!(factory, compiled_contents)
    _ = poll(runner)
    append_stage(second, "prepare", "build", "pi build started")
    _ = poll(runner)
    assert watch_lines(first) == []
    assert [%{"from" => "prepare", "agree" => true}] = watch_lines(second)
    assert bugs(ctx.repo) == []
  end

  test "watch waits while the live factory is unreadable, then compares the same moves", ctx do
    path = new_watch_loop(ctx.repo, "demo-1", [])
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)

    factory = Path.join(ctx.root, "factory/factory.yaml")
    contents = File.read!(factory)
    File.rm!(factory)

    log(path, "start", "select", "Go ticket selected", "launch.py go --name demo-1-build")
    _ = poll(runner)
    append_stage(path, "select", "prepare", "worktree prepared")
    _ = poll(runner)

    assert watch_lines(path) == []
    assert bugs(ctx.repo) == []
    assert_received {:line, "foreman: live factory unreadable " <> notice}
    assert notice =~ factory
    assert notice =~ "watch comparisons wait"
    refute_received {:line, "foreman: live factory unreadable " <> _}

    File.write!(factory, contents)
    _ = poll(runner)

    assert Enum.map(watch_lines(path), &{&1["runner_to"], &1["agree"]}) == [
             {"select", true},
             {"prepare", true}
           ]

    assert bugs(ctx.repo) == []
  end

  test "watch agrees with a coordinator's recorded abandon", ctx do
    path = new_watch_loop(ctx.repo, "demo-1", [])
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)

    log(path, "start", "select", "Go ticket selected", "launch.py go --name demo-1-build")
    _ = poll(runner)
    append_stage(path, "select", "prepare", "worktree prepared")
    _ = poll(runner)
    append_stage(path, "prepare", "end", "retired without a pull request")
    _ = poll(runner)

    assert [_, _, %{"runner_to" => "end", "agree" => true, "facts" => facts}] = watch_lines(path)
    assert "historical owner abandonment not independently recoverable" in facts
    assert bugs(ctx.repo) == []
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

  for {result, to} <- [{"pass", "integrate"}, {"fail", "review"}] do
    @tag regate: result, regate_to: to
    test "watch replays a stale approval whose regate #{result}ed", ctx do
      head = "99b7cd1100d8f9c3e2a0aa88828cdd4a6d4badba"

      regate = %{
        kind: "check",
        check: "gate",
        stage: "merge-approval",
        head: head,
        result: ctx.regate
      }

      assert %{"agree" => true, "runner_to" => to, "facts" => facts} =
               watch_skills_merge(
                 ctx,
                 %{
                   "to" => ctx.regate_to,
                   "reason" => "owner approved this head",
                   "evidence" => "https://github.com/rpmessner/skills/pull/285 at #{head}"
                 },
                 [regate]
               )

      assert to == ctx.regate_to
      assert "input approval_gates_stale" in facts
      assert "regate #{ctx.regate}" in facts
      assert bugs(ctx.repo) == []
    end
  end

  test "watch ignores a regate recorded for another head", ctx do
    head = "99b7cd1100d8f9c3e2a0aa88828cdd4a6d4badba"

    regate = %{
      kind: "check",
      check: "gate",
      stage: "merge-approval",
      head: String.duplicate("b", 40),
      result: "pass"
    }

    assert %{"agree" => true, "runner_to" => "integrate", "facts" => facts} =
             watch_skills_merge(
               ctx,
               %{
                 "reason" => "owner approved this head",
                 "evidence" => "https://github.com/rpmessner/skills/pull/285 at #{head}"
               },
               [regate]
             )

    assert "input approved" in facts
  end

  defp watch_skills_merge(ctx, changes \\ %{}, checks \\ []) do
    fixture = Path.join(__DIR__, "../fixtures/runner/sk-xr6.33-stages.txt")

    {baseline, [publish, "- Stage log: " <> approval | rest]} =
      fixture |> File.stream!() |> Enum.split(-4)

    path = new_watch_loop(ctx.repo, "sk-xr6.33", [])
    File.write!(path, baseline, [:append])
    runner = start_supervised!({Runner, ctx.opts})
    _ = Runner.snapshot(runner)

    File.write!(path, publish, [:append])
    Enum.each(checks, &append_entry(path, &1))
    append_entry(path, Map.merge(JSON.decode!(approval), changes))
    if changes["to"] in [nil, "integrate"], do: File.write!(path, rest, [:append])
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

  for {label, labels, body, reason, expected} <- [
        {"dispatch skip", [], "## Visual change\nNo\n", "gates pass; publishing", "publish"},
        {"unexplained skip", [], "## Visual change\nNo\n", "recorded", "review"},
        {"visible skip", ["design"], "## Visual change\nYes\n", "gates pass; publishing",
         "review"},
        {"unclassified skip", [], "", "gates pass; publishing", "review"}
      ] do
    test "watch replays a #{label} as #{expected}", ctx do
      path = new_watch_loop(ctx.repo, "demo-1", unquote(labels))
      [ticket] = read_answers(ctx.repo)["docket ls --json"]
      respond(ctx.repo, %{"docket ls --json" => [Map.put(ticket, "body", unquote(body))]})
      log(path, "prepare", "build", "pi build started")
      runner = start_supervised!({Runner, ctx.opts})
      _ = Runner.snapshot(runner)

      log(path, "build", "publish", unquote(reason), "head #{@head}")
      _ = poll(runner)

      assert [%{"runner_to" => unquote(expected), "agree" => agreed, "facts" => facts}] =
               watch_lines(path)

      assert agreed == (unquote(expected) == "publish")

      if agreed do
        assert "input inferred from coordinator destination" in facts
        assert Enum.empty?(bugs(ctx.repo))
      else
        assert [_] = bugs(ctx.repo)
      end

      refute "docket repo review-routing --json" in calls(ctx.repo)
    end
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

    assert "Foreman disagreement: demo-1, stage log index 1, 2026-12-19T21:52:00Z" in String.split(
             body,
             "\n"
           )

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

  for status <- ["retitled", "closed", "retitled and closed"] do
    test "a disagreement is not refiled after it is #{status}", ctx do
      {scratch, opts, ticket, path} = live_disagreement(ctx)
      runner = start_supervised!({Runner, opts})
      _ = Runner.snapshot(runner)

      log(path, "build", "integrate", "merge verified on the base branch")
      _ = poll(runner)
      assert [%{"id" => bug, "discovered_from" => ^ticket}] = docket_bugs(scratch)
      assert [%{"agree" => false}] = watch_lines(path)

      if unquote(status) != "closed" do
        assert %{"title" => "Retitled disagreement"} =
                 scratch_docket!(scratch, ["update", bug, "--title", "Retitled disagreement"])
      end

      if unquote(status) != "retitled" do
        assert %{"status" => "closed"} =
                 scratch_docket!(scratch, ["close", bug, "--reason", "Verified in scratch"])
      end

      counts =
        for _ <- 1..2 do
          _ = poll(runner)
          length(docket_bugs(scratch))
        end

      :ok = stop_supervised!(Runner)
      _ = Runner.snapshot(start_supervised!({Runner, opts}))
      assert counts ++ [length(docket_bugs(scratch))] == [1, 1, 1]
      assert %{"valid" => true} = scratch_docket!(scratch, ["check"])
    end
  end

  test "a later disagreement for the same build files its own bug", ctx do
    {scratch, opts, ticket, path} = live_disagreement(ctx)
    runner = start_supervised!({Runner, opts})
    _ = Runner.snapshot(runner)

    log(path, "build", "integrate", "merge verified on the base branch")
    _ = poll(runner)
    assert [%{"id" => first, "discovered_from" => ^ticket}] = docket_bugs(scratch)
    scratch_docket!(scratch, ["update", first, "--title", "Retitled disagreement"])

    log(path, "integrate", "end", "merge verified on the base branch")
    _ = poll(runner)
    assert [%{"agree" => false}, %{"agree" => false}] = watch_lines(path)
    assert [next] = Enum.reject(docket_bugs(scratch), &(&1["id"] == first))
    assert next["discovered_from"] == ticket
    assert next["title"] == "Foreman disagreed on #{ticket} stage change 3 (2026-12-19T21:52:00Z)"
  end

  test "a bug discovered from a different ticket does not suppress filing", ctx do
    {scratch, opts, ticket, path} = live_disagreement(ctx)

    %{"id" => other} =
      scratch_docket!(scratch, ["new", "Other build", "--body", legacy_ticket_body()])

    copied_marker = "Foreman disagreement: #{ticket}, stage log index 1, 2026-12-19T21:52:00Z"
    body = legacy_ticket_body() <> "\n## Details\n#{copied_marker}\n"
    %{"id" => foreign_bug} = seed_disagreement(scratch, other, "Another disagreement", body)
    runner = start_supervised!({Runner, opts})
    _ = Runner.snapshot(runner)

    log(path, "build", "integrate", "merge verified on the base branch")
    _ = poll(runner)
    assert [filed] = Enum.reject(docket_bugs(scratch), &(&1["id"] == foreign_bug))
    assert filed["discovered_from"] == ticket

    assert filed["title"] ==
             "Foreman disagreed on #{ticket} stage change 2 (2026-12-19T21:52:00Z)"
  end

  test "an old disagreement with the exact title still counts as filed", ctx do
    {scratch, opts, ticket, path} = live_disagreement(ctx)
    title = "Foreman disagreed on #{ticket} stage change 2 (2026-12-19T21:52:00Z)"
    %{"id" => old_bug} = seed_disagreement(scratch, ticket, title, legacy_ticket_body())
    runner = start_supervised!({Runner, opts})
    _ = Runner.snapshot(runner)

    log(path, "build", "integrate", "merge verified on the base branch")
    _ = poll(runner)
    assert [%{"agree" => false}] = watch_lines(path)
    assert [%{"id" => ^old_bug}] = docket_bugs(scratch)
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

  test "the build slug keeps the first three lowercase ASCII words" do
    assert Runner.Drive.build_slug("  Fix::API_42 -- after deploy!") == "fix-api-42"
  end

  test "the build slug falls back when the title contains no ASCII words" do
    assert Enum.map(["!? / _", "", "日本語"], &Runner.Drive.build_slug/1) ==
             ["build", "build", "build"]
  end

  for {type, namespace} <- [{"bug", "fix"}, {"chore", "chore"}, {"task", "feat"}] do
    @tag ticket_type: type, namespace: namespace
    test "a dotted #{type} ticket keeps its branch ID and uses a launcher-safe name", ctx do
      prepare_dotted_ticket(ctx, ctx.ticket_type, ctx.namespace)
    end
  end

  test "repo notes for the build stage reach the briefer's packet, and only those", ctx do
    notes = [{"build", "Gates: python3 scripts/check.py"}, {"review", "Check the Mac head"}]
    packet = File.read!(prepare_dotted_ticket(ctx, "task", "feat", notes))
    assert packet =~ "## Repo notes"
    assert packet =~ "- build: Gates: python3 scripts/check.py"
    refute packet =~ "Check the Mac head"
  end

  test "a packet for a repo with no notes has no notes section", ctx do
    refute File.read!(prepare_dotted_ticket(ctx, "task", "feat")) =~ "Repo notes"
  end

  for {name, yaml} <- [
        {"a note on a stage no agent works",
         "  differences:\n    - stage: publish\n      note: Tag the release\n"},
        {"a note on an unknown stage",
         "  differences:\n    - stage: deploy\n      note: Ship it\n"},
        {"a note with no text", "  differences:\n    - stage: build\n"},
        {"differences that are not a list", "  differences: none\n"}
      ] do
    @tag yaml: yaml
    test "#{name} keeps a drive repo watching and says why once", ctx do
      path = mode(ctx.repo, "drive")
      File.write!(path, ctx.yaml, [:append])
      respond(ctx.repo, %{"docket ready --go --json" => []})
      route(ctx.repo, %{"source" => "covered", "global_address" => "t0"})
      runner = start_supervised!({Runner, ctx.opts})
      assert Runner.snapshot(runner)[ctx.repo].mode == :watching
      assert_received {:line, line}
      assert line =~ "not driving"
      assert line =~ "house.yaml"
      assert poll(runner)[ctx.repo].mode == :watching
      refute_received {:line, _}

      mode(ctx.repo, "drive")
      assert poll(runner)[ctx.repo].mode == :driving
    end
  end

  for {name, answer, why} <- [
        {"one changed setting",
         %{
           "version" => 1,
           "unreadable" => nil,
           "custom_steps" => [],
           "settings" => [
             %{"setting" => "go", "changed" => false},
             %{"setting" => "try_it", "changed" => true}
           ]
         }, "try_it differs from the project's template"},
        {"a custom step",
         %{
           "version" => 1,
           "unreadable" => nil,
           "custom_steps" => [%{"name" => "lint"}],
           "settings" => [%{"setting" => "go", "changed" => false}]
         }, "the project has custom steps"},
        {"settings docket cannot read",
         %{
           "version" => 1,
           "unreadable" => "the file is damaged",
           "custom_steps" => [],
           "settings" => [%{"setting" => "go", "changed" => false}]
         }, "docket cannot say"},
        {"an answer in a newer format",
         %{"version" => 2, "unreadable" => nil, "custom_steps" => [], "settings" => []},
         "docket cannot say"},
        {"a failed settings command", %{"$exit" => 1, "body" => %{}}, "docket cannot say"}
      ] do
    @tag answer: answer, why: why
    test "#{name} leaves new builds to the coordinator until the settings match again", ctx do
      mode(ctx.repo, "drive")
      select(ctx.repo, "demo-1")

      respond(ctx.repo, %{
        "docket ls --json" => [%{id: "demo-1", title: "Scratch", type: "task", status: "open"}],
        "docket settings show --json" => ctx.answer
      })

      opts = ctx.opts |> Keyword.delete(:effects) |> Keyword.put(:terminal, "t75")
      runner = start_supervised!({Runner, opts})
      seen = Runner.snapshot(runner)[ctx.repo]
      assert seen.mode == :driving
      assert %{state: :waiting} = seen.builds["demo-1"]
      assert_received {:line, line}
      assert line =~ "leaves new builds in scratch to its coordinator"
      assert line =~ ctx.why
      assert %{state: :waiting} = poll(runner)[ctx.repo].builds["demo-1"]
      refute_received {:line, _}
      refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "launch.py"))

      respond(ctx.repo, %{"docket settings show --json" => unchanged_settings()})
      _ = poll(runner)
      assert Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "launch.py prepare demo-1 "))
    end
  end

  test "a build the runner already drives goes on after the project's settings change", ctx do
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

    respond(ctx.repo, %{
      "hc get t9 --json" => %{address: "t9", state: "finished", exit_code: 0},
      "docket settings show --json" => %{"$exit" => 1, "body" => %{}}
    })

    opts = ctx.opts |> Keyword.delete(:effects) |> Keyword.put(:terminal, "t75")
    runner = start_supervised!({Runner, opts})

    assert %{state: :held, cause: "agent-failed"} =
             Runner.snapshot(runner)[ctx.repo].builds["demo-1"]
  end

  defp prepare_dotted_ticket(ctx, type, namespace, notes \\ []) do
    mode(ctx.repo, "drive", notes)
    select(ctx.repo, "demo-1.7")

    respond(ctx.repo, %{
      "docket ls --json" => [
        %{id: "demo-1.7", title: "Fix: Dotted Build Names", type: type, status: "open"}
      ],
      "docket show demo-1.7 --json" => %{id: "demo-1.7", visual: "no"}
    })

    dir = Path.join([ctx.repo, "builds", "demo-1.7"])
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
      "launch.py prepare demo-1.7 --name demo-1.7-fix-dotted-build --branch #{namespace}/demo-1.7" =>
        %{
          "$write" => [loop, prepared],
          "body" => dir
        },
      "launch.py worker briefer demo-1.7 --round 1 --packet #{packet}" => %{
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
    assert %{state: :briefing} = Runner.snapshot(runner)[ctx.repo].builds["demo-1.7"]
    assert_received {:line, line}
    assert line =~ "AGENT briefer t9"
    assert File.read!(loop) =~ ~s("kind": "agent")
    assert File.read!(packet) =~ "result"
    packet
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

  for {label, routing, visual, target} <- [
        {"non-visible no-review report", %{"needs_review" => false}, "no", :writing_pr},
        {"required-review report", %{"needs_review" => true}, "no", :reviewing},
        {"unknown-route report", %{"needs_review" => nil}, "no", :reviewing},
        {"visible report", %{"needs_review" => false}, "yes", :reviewing},
        {"specified report", %{"needs_review" => false}, "specified", :reviewing},
        {"unclassified visibility report", %{"needs_review" => false}, nil, :reviewing},
        {"failed-route report", %{"$exit" => 2, "body" => %{"needs_review" => false}}, "no",
         :reviewing},
        {"unexpected-route report", %{"needs_review" => 0}, "no", :reviewing}
      ] do
    test "a #{label} starts only its selected worker", ctx do
      mode(ctx.repo, "drive")
      head = scratch_head(ctx.repo)
      path = loop(ctx.repo, "demo-1", "build", "builder stopped")
      dir = Path.dirname(path)
      File.write!(path, "- Branch: feat/demo-1\n- Base SHA: #{head}\n", [:append])
      doc(ctx.repo, "demo-1", "report.md", "Verified build\n")
      report = Path.join(dir, "report.md")

      writer =
        "launch.py worker writer demo-1 --round 1 --packet #{dir}/evidence/runner-writer-1.md"

      reviewer = review_start(dir, 1)
      log = "launch.py review-start demo-1"

      respond(ctx.repo, %{
        "docket repo review-routing --json" => unquote(Macro.escape(routing)),
        "docket show demo-1 --json" => %{id: "demo-1", visual: unquote(visual)},
        log => append_reply(path, stage_line("build", "review")),
        reviewer => worker_reply("reviewer", 1, "t9"),
        writer => worker_reply("writer", 1, "t10")
      })

      runner = start_supervised!({Runner, drive_opts(ctx)})
      assert view(runner, ctx).state == unquote(target)

      actual = Enum.filter(calls(ctx.repo), &(&1 in [log, reviewer, writer]))

      if unquote(target) == :writing_pr do
        assert actual == [writer]
        assert File.read!(path) =~ ~s|"to":"build"|
        refute File.read!(path) =~ ~s|"to":"review"|
        refute File.read!(path) =~ ~s|"to":"publish"|

        refute Enum.any?(drain_lines(), fn {:line, line} ->
                 String.contains?(line, "build → publish")
               end)

        packet = File.read!(Path.join(dir, "evidence/runner-writer-1.md"))
        assert packet =~ "Head: #{head}"
        assert packet =~ "- #{report}"
        refute packet =~ "review.md"
      else
        assert actual == [log, reviewer]
      end
    end
  end

  test "a retired research Send back prepares once and starts one fresh briefer across restart",
       ctx do
    {path, worker, old_brief, prepared} = research_revision_fixture(ctx)
    worker_file = Path.join(ctx.root, "factory/workers/briefer/worker.md")
    File.mkdir_p!(Path.dirname(worker_file))
    File.write!(worker_file, "---\nx-house:\n  timeoutSeconds: 1800\n---\n")

    respond(ctx.repo, %{
      @research_prepare => %{
        "$require_contains" => [path, "research-prepare"],
        "$append" => [path, prepared],
        "$raw" => old_brief <> "-r2.md\n"
      },
      worker => worker_reply("briefer", 2, "t91")
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :briefing
    stop_supervised!(Runner)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :briefing

    assert research_launches(ctx.repo) == [@research_prepare, worker]

    assert File.read!(Path.join(Path.dirname(path), "evidence/runner-briefer-2.md")) =~
             @research_accept
  end

  test "an interrupted research prepare attempt without a dispatch receipt holds across restart",
       ctx do
    {path, _worker, _brief, _prepared} = research_revision_fixture(ctx)
    respond(ctx.repo, %{@research_prepare => %{"$raw" => "unknown"}})

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert %{state: :held, cause: "result-unknown"} = view(runner, ctx)
    stop_supervised!(Runner)

    # Restore the exact on-disk crash prefix: the prepare attempt was appended,
    # but the process was lost before either the dispatch receipt or the hold.
    strip_research_hold(ctx.repo, path)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert %{state: :held, cause: "result-unknown"} = view(runner, ctx)

    assert research_launches(ctx.repo) == [@research_prepare]
  end

  test "an interrupted research prepare with a stage but no briefer receipt also holds", ctx do
    {path, worker, _brief, prepared} = research_revision_fixture(ctx)

    respond(ctx.repo, %{
      @research_prepare => append_reply(path, prepared),
      worker => %{"$raw" => "unknown"}
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert %{state: :held, cause: "result-unknown"} = view(runner, ctx)
    stop_supervised!(Runner)
    strip_research_hold(ctx.repo, path)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert %{state: :held, cause: "result-unknown"} = view(runner, ctx)

    assert research_launches(ctx.repo) == [@research_prepare, worker]
  end

  for blocker <- [
        :accept,
        :open,
        :later_accept,
        :consumed,
        :worktree,
        :dangling_worktree,
        :branch,
        :terminal,
        :unconfirmed_restart,
        :unknown,
        :code
      ] do
    test "research Send back does not prepare when #{blocker}", ctx do
      {path, _, _, prepared} = research_revision_fixture(ctx, unquote(blocker))

      if unquote(blocker) == :consumed do
        File.write!(
          path,
          prepared <> stage_line("prepare", "build") <> stage_line("build", "review"),
          [:append]
        )
      end

      runner = start_supervised!({Runner, drive_opts(ctx)})
      assert view(runner, ctx).state == :reviewing
      refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "launch.py "))
    end
  end

  test "accepted research retirement uses the dispatch end receipt across a restart", ctx do
    path = research_fixture(ctx, "closed", [research_review("answered", "accept")])
    ending = stage_line("review", "close-out", @research_accept, @research_reason)
    ending = ending <> stage_line("close-out", "end", @research_accept, @research_reason)
    respond(ctx.repo, %{@research_retire => append_reply(path, ending)})

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :closing

    assert Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "closeout.py ")) == [
             @research_retire
           ]

    stop_supervised!(Runner)

    before = File.read!(path)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :done
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :done
    assert File.read!(path) == before

    assert Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "closeout.py ")) == [
             @research_retire
           ]
  end

  test "research retirement finishes a partial dispatch stage log", ctx do
    path = research_fixture(ctx, "closed", [research_review("answered", "accept")])
    partial = stage_line("review", "close-out", @research_accept, @research_reason)
    File.write!(path, partial, [:append])
    finished = stage_line("close-out", "end", @research_accept, @research_reason)
    respond(ctx.repo, %{@research_retire => append_reply(path, finished)})

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :done

    assert Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "closeout.py ")) == [
             @research_retire
           ]

    assert length(:binary.matches(File.read!(path), partial)) == 1
    assert length(:binary.matches(File.read!(path), finished)) == 1
  end

  test "retirement success without a matching end receipt holds instead of repeating", ctx do
    research_fixture(ctx, "closed", [research_review("answered", "accept")])

    respond(ctx.repo, %{
      @research_retire => %{"$raw" => "retired without an end receipt"},
      "$hold_fixture" => true
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert %{state: :held, cause: "result-unknown"} = view(runner, ctx)
    stop_supervised!(Runner)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert %{state: :held, cause: "result-unknown"} = view(runner, ctx)
    assert Enum.count(calls(ctx.repo), &(&1 == @research_retire)) == 1
  end

  test "an open research review does not retire the build", ctx do
    research_fixture(ctx, "in_progress", [research_review("open", nil)])
    assert_research_waits(ctx)
  end

  test "a later Send back overrides an earlier Accept", ctx do
    later = %{
      research_review("answered", "send_back")
      | id: "demo-q-fedcba9876543210",
        created: "2026-12-19T23:52:00Z"
    }

    research_fixture(ctx, "closed", [later, research_review("answered", "accept")])
    assert_research_waits(ctx)
  end

  test "Accept alone does not retire an open research ticket", ctx do
    research_fixture(ctx, "open", [research_review("answered", "accept")])
    assert_research_waits(ctx)
  end

  test "an older open review prevents retirement even with a current Accept", ctx do
    older = %{
      research_review("open", nil)
      | id: "demo-q-fedcba9876543210",
        created: "2026-12-19T20:52:00Z"
    }

    research_fixture(ctx, "closed", [research_review("answered", "accept"), older])
    assert_research_waits(ctx)
  end

  test "an Accept cannot authorize retirement for a closed code ticket", ctx do
    path = research_fixture(ctx, "closed", [research_review("answered", "accept")], [])
    before = File.read!(path)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    _ = Runner.snapshot(runner)
    assert File.read!(path) == before
    refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "closeout.py "))
  end

  test "the retirement checks a successful ticket read with a matching id", ctx do
    research_fixture(ctx, "closed", [research_review("answered", "accept")])

    respond(ctx.repo, %{
      "docket show demo-1 --json" => %{
        id: "demo-2",
        status: "closed",
        labels: ["wayfinder:research"]
      }
    })

    assert_research_waits(ctx)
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

  test "findings start a correction and its report starts reviewer round two", ctx do
    {path, _head, result} = review_fixture(ctx, "findings")
    dir = Path.dirname(path)
    command = "launch.py round demo-1 --from #{dir}/evidence/runner-reviewer-1-round.md"
    start = review_start(dir, 2)

    respond(ctx.repo, %{
      "validate_result.py verdict #{dir}/review.md" => Map.put(result, :findings, [finding()]),
      command =>
        append_reply(path, stage_line("review", "correct") <> "- Report: report-r2.md\n"),
      "launch.py review-start demo-1" => append_reply(path, stage_line("correct", "review")),
      start => worker_reply("reviewer", 2, "t10")
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :correcting
    assert File.read!(Path.join(dir, "evidence/runner-reviewer-1-round.md")) =~ "## This round"
    doc(ctx.repo, "demo-1", "report-r2.md", "Fixed.\n")
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :reviewing

    assert Enum.filter(
             calls(ctx.repo),
             &(&1 in [command, "launch.py review-start demo-1", start])
           ) == [command, "launch.py review-start demo-1", start]
  end

  for reason <- ["checks-failed", "conflicts"] do
    @tag send_back_reason: reason
    test "#{reason} uses the sent-back round instead of a correction", ctx do
      {path, _head, result} = review_fixture(ctx, "sent-back")
      dir = Path.dirname(path)

      command =
        "launch.py round demo-1 --from #{dir}/evidence/runner-reviewer-1-round.md --sent-back"

      respond(ctx.repo, %{
        "validate_result.py verdict #{dir}/review.md" =>
          Map.put(result, :reasons, [ctx.send_back_reason]),
        command => append_reply(path, stage_line("review", "build"))
      })

      runner = start_supervised!({Runner, drive_opts(ctx)})
      assert view(runner, ctx).state == :building

      assert [^command] =
               Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "launch.py round "))
    end
  end

  for field <- [:yaml, :ticket, :round, :base, :terminal] do
    @tag wrong_verdict: field
    test "a reviewer verdict with invalid #{field} holds without publishing", ctx do
      {path, head, _result} = review_fixture(ctx, "pass")
      dir = Path.dirname(path)

      validator =
        Path.join([
          System.fetch_env!("FOREMAN_SKILLS_CHECKOUT"),
          "skills/dispatch/scripts/validate_result.py"
        ])

      File.rm!(Path.join(ctx.opts[:dispatch], "validate_result.py"))
      File.ln_s!(validator, Path.join(ctx.opts[:dispatch], "validate_result.py"))
      wrong = ctx.wrong_verdict

      fields = [
        ticket: if(wrong == :ticket, do: "demo-else", else: "demo-1"),
        round: if(wrong == :round, do: 2, else: 1),
        base: if(wrong == :base, do: @head, else: head),
        terminal: if(wrong == :terminal, do: "t98", else: "t9")
      ]

      text =
        if wrong == :yaml,
          do: "---\nverdict: pass\n  : bad indentation\n---\n",
          else: review_text(head, fields)

      File.write!(Path.join(dir, "review.md"), text)
      runner = start_supervised!({Runner, drive_opts(ctx)})
      assert %{state: :held, cause: "agent-failed"} = view(runner, ctx)
      assert Enum.any?(calls(ctx.repo), &String.contains?(&1, ~s("outcome":"invalid")))

      refute Enum.any?(
               calls(ctx.repo),
               &String.starts_with?(&1, ["closeout.py publish ", "launch.py worker writer "])
             )
    end
  end

  test "past the stuck-review threshold the launcher still owns model selection", ctx do
    {path, head, result} = review_fixture(ctx, "findings", 4)
    dir = Path.dirname(path)
    File.write!(path, "- Fix rounds: 3\n", [:append])
    command = "launch.py round demo-1 --from #{dir}/evidence/runner-reviewer-4-round.md"

    respond(ctx.repo, %{
      "validate_result.py verdict #{dir}/review-r4.md" => %{
        Map.put(result, :findings, [finding()])
        | head: head
      },
      command => append_reply(path, stage_line("review", "correct"))
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :correcting
    assert [^command] = Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "launch.py round "))
  end

  @tag capture_log: true
  test "restart reattaches the same live reviewer and consumes its eventual verdict", ctx do
    {path, _head, result} = review_fixture(ctx, "findings")
    dir = Path.dirname(path)
    # The reviewer is live: no file yet, and both reads must observe the same agent.
    File.rm!(Path.join(dir, "review.md"))
    worker_file = Path.join([ctx.root, "factory", "workers", "reviewer", "worker.md"])
    File.mkdir_p!(Path.dirname(worker_file))
    File.write!(worker_file, "---\nx-house:\n  timeoutSeconds: 1800\n---\n")
    live = %{address: "t9", state: "live", status: %{state: "working"}, turn: 1}
    respond(ctx.repo, %{"hc get t9 --json" => live})
    opts = drive_opts(ctx)
    before = File.read!(path)
    runner = start_supervised!({Runner, opts}, restart: :temporary)
    assert view(runner, ctx).state == :reviewing
    monitor = Process.monitor(runner)
    Process.exit(runner, :kill)
    assert_receive {:DOWN, ^monitor, :process, ^runner, :killed}
    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :reviewing
    assert File.read!(path) == before
    assert Enum.count(calls(ctx.repo), &(&1 == "hc get t9 --json")) == 2

    refute Enum.any?(
             calls(ctx.repo),
             &String.starts_with?(&1, [
               "launch.py worker reviewer ",
               "validate_result.py verdict "
             ])
           )

    command = "launch.py round demo-1 --from #{dir}/evidence/runner-reviewer-1-round.md"
    doc(ctx.repo, "demo-1", "review.md", "A completed findings verdict\n")

    respond(ctx.repo, %{
      "hc get t9 --json" => %{live | status: %{state: "done"}},
      "validate_result.py verdict #{dir}/review.md" => Map.put(result, :findings, [finding()]),
      command => append_reply(path, stage_line("review", "correct"))
    })

    assert poll(runner)[ctx.repo].builds["demo-1"].state == :correcting
    assert Enum.count(calls(ctx.repo), &(&1 == command)) == 1
    refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker reviewer "))
  end

  test "a visible reported build reviews and enters try-it even when routing says no review",
       ctx do
    mode(ctx.repo, "drive")
    head = scratch_head(ctx.repo)
    path = loop(ctx.repo, "demo-1", "build", "confirmed build")
    dir = Path.dirname(path)
    visible(ctx.repo)
    File.write!(path, "- Branch: feat/demo-1\n- Base SHA: #{head}\n", [:append])
    doc(ctx.repo, "demo-1", "report.md", "## Try it\nScratch preview inputs\n")
    File.cp!(@fixture, Path.join(ctx.opts[:dispatch], "validate_result.py"))
    review = "#{dir}/review.md"
    reviewer = review_start(dir, 1)

    writer =
      "launch.py worker writer demo-1 --round 1 --packet #{dir}/evidence/runner-writer-1.md"

    presenter =
      "launch.py worker presenter demo-1 --round 1 --packet #{dir}/evidence/runner-presenter-1.md"

    try_it =
      "loop_record.py stage demo-1 --to try-it --reason review passed; preparing try-it --evidence head #{head} --foreman t75 --head #{head} --review-result pass --review-evidence #{review}"

    respond(ctx.repo, %{
      "docket repo review-routing --json" => %{needs_review: false},
      "docket show demo-1 --json" => %{id: "demo-1", visual: "yes"},
      "launch.py review-start demo-1" => append_reply(path, stage_line("build", "review")),
      reviewer => worker_reply("reviewer", 1, "t9"),
      writer => worker_reply("writer", 1, "t11"),
      presenter => worker_reply("presenter", 1, "t10"),
      "hc get t9 --json" => %{address: "t9", state: "finished"},
      "validate_result.py verdict #{review}" => %{
        ticket: "demo-1",
        round: 1,
        base: head,
        head: head,
        verdict: "pass",
        reviewer: %{worker: "reviewer", terminal: "t9", harness: "pi", model: "provider/model"}
      },
      try_it => append_reply(path, stage_line("review", "try-it"))
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert %{state: :reviewing} = view(runner, ctx)
    assert "docket repo review-routing --json" in calls(ctx.repo)
    assert "docket show demo-1 --json" in calls(ctx.repo)
    doc(ctx.repo, "demo-1", "review.md", "Scratch pass verdict\n")
    assert %{state: :trying} = poll(runner)[ctx.repo].builds["demo-1"]

    assert Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker ")) == [
             reviewer,
             presenter
           ]
  end

  test "restart keeps the nonvisible skip-path writer distinct from a try-it publish", ctx do
    {path, command} = publish_fixture(ctx, %{"$raw" => ""}, "build")

    respond(ctx.repo, %{
      "docket repo review-routing --json" => %{needs_review: false},
      "docket show demo-1 --json" => %{id: "demo-1", visual: "no"},
      "docket pull show #{@pull} --json" => pull_answer(),
      command =>
        append_reply(
          path,
          stage_line("build", "publish") <> stage_line("publish", "merge-approval", @pull)
        )
    })

    worker = Path.join([ctx.root, "factory", "workers", "writer", "worker.md"])
    File.mkdir_p!(Path.dirname(worker))
    File.write!(worker, "---\nx-house:\n  timeoutSeconds: 900\n---\n")

    respond(ctx.repo, %{
      "hc get t9 --json" => %{address: "t9", state: "live", status: %{state: "working"}}
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :writing_pr
    refute command in calls(ctx.repo)
    respond(ctx.repo, %{"hc get t9 --json" => %{address: "t9", state: "finished"}})
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :publishing
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :awaiting_approve

    assert Enum.count(drain_lines(), fn {:line, line} ->
             String.contains?(line, "build → publish")
           end) == 1

    assert Enum.count(calls(ctx.repo), &(&1 == command)) == 1
    refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "launch.py "))
  end

  test "a visible ticket cannot publish from a writer result without a matching try-it", ctx do
    {_path, command} = publish_fixture(ctx, %{"$raw" => ""})
    visible(ctx.repo)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert %{state: :held, cause: "agent-failed"} = view(runner, ctx)
    refute command in calls(ctx.repo)
  end

  test "unknown routing sends a direct-path writer back to review without publishing", ctx do
    {path, command} = publish_fixture(ctx, %{"$raw" => ""}, "build")
    routing = "docket repo review-routing --json"
    review = "launch.py review-start demo-1"
    reviewer = review_start(Path.dirname(path), 1)

    respond(ctx.repo, %{
      routing => %{"needs_review" => nil},
      review => append_reply(path, stage_line("build", "review")),
      reviewer => worker_reply("reviewer", 1, "t11")
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert %{state: :reviewing} = view(runner, ctx)

    assert Enum.filter(calls(ctx.repo), &(&1 in [review, reviewer, command])) == [
             review,
             reviewer
           ]

    refute File.exists?(Path.join(Path.dirname(path), "pr.md"))
  end

  test "the closeout routing refusal returns to review without treating it as a gate failure",
       ctx do
    refusal =
      "failed at gates feat/demo-1: no review recorded for this head; run review before publishing\ncompleted: gates\n"

    {path, command} = publish_fixture(ctx, failed_reply(1, refusal), "build")
    review = "launch.py review-start demo-1"
    reviewer = review_start(Path.dirname(path), 1)

    respond(ctx.repo, %{
      "docket repo review-routing --json" => %{"needs_review" => false},
      review => append_reply(path, stage_line("build", "review")),
      reviewer => worker_reply("reviewer", 1, "t11")
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert %{state: :reviewing} = view(runner, ctx)

    assert Enum.filter(calls(ctx.repo), &(&1 in [command, review, reviewer])) == [
             command,
             review,
             reviewer
           ]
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

  for {step, event} <- [{"gates", "gate_failed"}, {"merge", "conflict"}] do
    @tag publish_step: step, publish_event: event
    test "publish failing at #{step} goes back to review", ctx do
      {path, command} =
        publish_fixture(
          ctx,
          failed_reply(1, "failed at #{ctx.publish_step} feat/demo-1: dispatch failed\n")
        )

      start = review_start(Path.dirname(path), 1)

      respond(ctx.repo, %{
        "launch.py review-start demo-1" => append_reply(path, stage_line("publish", "review")),
        start => worker_reply("reviewer", 1, "t10")
      })

      runner = start_supervised!({Runner, drive_opts(ctx)})
      assert view(runner, ctx).state == :publishing
      assert poll(runner)[ctx.repo].builds["demo-1"].state == :reviewing
      transition = "publish → review (#{ctx.publish_event})"
      assert Enum.any?(drain_lines(), fn {:line, line} -> String.ends_with?(line, transition) end)

      assert Enum.filter(
               calls(ctx.repo),
               &(&1 in [command, "launch.py review-start demo-1", start])
             ) == [command, "launch.py review-start demo-1", start]
    end
  end

  test "unclassified publish failure holds as result unknown without retrying across restart",
       ctx do
    {_path, command} =
      publish_fixture(ctx, failed_reply(1, "failed at push feat/demo-1: connection lost\n"))

    opts = drive_opts(ctx)
    runner = start_supervised!({Runner, opts})
    assert %{state: :held, cause: "result-unknown"} = view(runner, ctx)
    assert poll(runner)[ctx.repo].builds["demo-1"].cause == "result-unknown"
    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, opts})
    assert %{state: :held, cause: "result-unknown"} = view(runner, ctx)

    assert Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "closeout.py publish ")) == [
             command
           ]
  end

  for {label, status, diagnostic, final} <- [
        # Captured from skills test_closeout.py:2409–2437; normalized ticket, SHA and temp paths.
        {"gate failure", 1,
         "failed at regate demo-1: Command '('sh', '-ec', 'touch dirt; echo failed >&2; exit 7')' returned non-zero exit status 7.\nlog: /tmp/demo/builds/demo-1/gate-fail-1.log\nfailed\ntrial failed; resolve and publish again\ncompleted: check_regate\nremaining: regate\n",
         :reviewing},
        {"conflict", 1,
         "failed at regate demo-1: Command '('git', 'merge', '--no-ff', '--no-edit', '#{@head}')' returned non-zero exit status 1.\nAuto-merging code\nCONFLICT (content): Merge conflict in code\nAutomatic merge failed; fix conflicts and then commit the result.\ntrial failed; resolve and publish again\ncompleted: check_regate\nremaining: regate\n",
         :reviewing},
        {"refusal", 2,
         "refused at check_regate demo-1: invalid gates or changed head; review and publish again, then get fresh approval\ncompleted: none\nremaining: check_regate, regate\n",
         :held},
        {"unclassified failure", 1,
         "failed at regate demo-1: Command '('git', 'worktree', 'add', '--detach', PosixPath('/tmp/trial'), '#{@head}')' returned non-zero exit status 1.\nHEAD is now at aaaaaaa docs(demo-1): publish change documents\nPreparing worktree (detached HEAD aaaaaaa)\ntrial failed; resolve and publish again\ncompleted: check_regate\nremaining: regate\n",
         :held}
      ] do
    @tag regate_exit: status, regate_stderr: diagnostic, regate_final: final
    test "a regate #{label} never runs a second merge", ctx do
      {path, merge, approved} = integration_fixture(ctx)
      start = review_start(Path.dirname(path), 1)
      regate = "closeout.py regate demo-1 --gate mix precommit"

      respond(ctx.repo, %{
        merge => failed_reply(1, "merge refused by forge\n"),
        regate => failed_reply(ctx.regate_exit, ctx.regate_stderr),
        "launch.py review-start demo-1" => append_reply(path, stage_line("integrate", "review")),
        start => worker_reply("reviewer", 1, "t10")
      })

      runner = start_supervised!({Runner, drive_opts(ctx) |> with_stub_merge(ctx.root)})
      assert view(runner, ctx).state == :merging
      # A mistaken retry would now succeed at the stub and be visible in the call log.
      respond(ctx.repo, %{merge => %{"$raw" => "merged\n"}})
      assert poll(runner)[ctx.repo].builds["demo-1"].state == ctx.regate_final
      calls = calls(ctx.repo)
      assert Enum.filter(calls, &(&1 in [approved, merge, regate])) == [approved, merge, regate]
      assert "launch.py review-start demo-1" in calls == (ctx.regate_final == :reviewing)
      assert start in calls == (ctx.regate_final == :reviewing)
    end
  end

  for count <- [0, 2] do
    @tag merge_line_count: count
    test "approved printing #{count} merge lines holds without running merge", ctx do
      {_path, merge, approved} = integration_fixture(ctx)
      output = "approved #{@pull}\n" <> String.duplicate(merge <> "\n", ctx.merge_line_count)
      respond(ctx.repo, %{approved => %{"$raw" => output}, merge => %{"$raw" => "merged\n"}})
      runner = start_supervised!({Runner, drive_opts(ctx) |> with_stub_merge(ctx.root)})
      assert %{state: :held, error: :no_exact_pinned_merge_line} = view(runner, ctx)
      assert approved in calls(ctx.repo)
      refute merge in calls(ctx.repo)
    end
  end

  for change <- [:new_head, :revoked] do
    @tag approval_change: change
    test "#{change} between approved and merge prevents the merge", ctx do
      {path, merge, approved} = integration_fixture(ctx)
      pull = "docket pull show #{@pull} --json"
      live = %{approved_answer() | head: read_answers(ctx.repo)[pull]["head"]}

      changed =
        case ctx.approval_change do
          :new_head ->
            %{live | head: String.duplicate("b", 40)}

          :revoked ->
            %{
              "$exit" => 1,
              "body" => %{live | approved: false, approved_at: nil, reason: "missing"}
            }
        end

      respond(ctx.repo, %{
        approved => %{
          "$raw" => "approved #{@pull}\n#{merge}\n",
          "$append" => [path, stage_line("merge-approval", "integrate")],
          "$merge_answers" => %{pull => changed}
        },
        merge => %{"$raw" => "merged\n"}
      })

      runner = start_supervised!({Runner, drive_opts(ctx) |> with_stub_merge(ctx.root)})
      assert %{state: :held, error: :approval_no_longer_matches} = view(runner, ctx)

      assert Enum.filter(calls(ctx.repo), &(&1 in [pull, approved, merge])) == [
               pull,
               approved,
               pull
             ]
    end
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

  # Refusal texts from skills closeout.py require_gates.
  @stale_approvals [
    {"missing gates",
     "refused at approved demo-1: missing gates; run closeout.py regate demo-1 --gate '<command>' for all checks\n"},
    {"gates against another base",
     "refused at approved demo-1: gates ran against another base; run closeout.py regate demo-1 for the current base\n"}
  ]

  for {label, refusal} <- @stale_approvals do
    @tag stale_refusal: refusal
    test "an approval refused for #{label} regates once and merges", ctx do
      {path, merge, approved} = integration_fixture(ctx)
      regate = "closeout.py regate demo-1 --gate mix precommit"
      accepted = read_answers(ctx.repo)[approved]

      respond(ctx.repo, %{
        approved => failed_reply(2, ctx.stale_refusal),
        regate => %{"$raw" => "regate demo-1: ok\n", "$merge_answers" => %{approved => accepted}},
        merge => %{"$raw" => "merged\n"}
      })

      runner = start_supervised!({Runner, drive_opts(ctx) |> with_stub_merge(ctx.root)})
      assert view(runner, ctx).state == :merging
      assert File.read!(path) =~ ~s("to":"integrate")

      assert Enum.filter(calls(ctx.repo), &(&1 in [approved, merge, regate])) == [
               approved,
               regate,
               approved,
               merge
             ]
    end
  end

  test "a stale approval whose regate fails goes back to review without merging", ctx do
    {path, merge, approved} = integration_fixture(ctx)
    start = review_start(Path.dirname(path), 1)
    regate = "closeout.py regate demo-1 --gate mix precommit"
    {_, refusal} = hd(@stale_approvals)

    respond(ctx.repo, %{
      approved => failed_reply(2, refusal),
      regate =>
        failed_reply(
          1,
          "failed at regate demo-1: gate exited 7.\nlog: /tmp/demo/builds/demo-1/gate-fail-1.log\n"
        ),
      "launch.py review-start demo-1" =>
        append_reply(path, stage_line("merge-approval", "review")),
      start => worker_reply("reviewer", 1, "t10"),
      merge => %{"$raw" => "merged\n"}
    })

    runner = start_supervised!({Runner, drive_opts(ctx) |> with_stub_merge(ctx.root)})
    assert view(runner, ctx).state == :reviewing
    calls = calls(ctx.repo)
    assert Enum.filter(calls, &(&1 in [approved, merge, regate])) == [approved, regate]
    assert start in calls
  end

  test "an approval still refused as stale after its regate holds without a second regate",
       ctx do
    {_path, merge, approved} = integration_fixture(ctx)
    regate = "closeout.py regate demo-1 --gate mix precommit"
    {_, refusal} = hd(@stale_approvals)

    respond(ctx.repo, %{
      approved => failed_reply(2, refusal),
      regate => %{"$raw" => "regate demo-1: ok\n"},
      merge => %{"$raw" => "merged\n"}
    })

    runner = start_supervised!({Runner, drive_opts(ctx) |> with_stub_merge(ctx.root)})
    assert %{state: :held, return_to: :awaiting_approve} = view(runner, ctx)
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :held

    assert Enum.filter(calls(ctx.repo), &(&1 in [approved, merge, regate])) == [
             approved,
             regate,
             approved
           ]
  end

  test "any other approval refusal holds without a regate", ctx do
    {_path, merge, approved} = integration_fixture(ctx)
    regate = "closeout.py regate demo-1 --gate mix precommit"

    respond(ctx.repo, %{
      approved =>
        failed_reply(2, "refused at approved demo-1: pull request checks are failing\n"),
      regate => %{"$raw" => "regate demo-1: ok\n"},
      merge => %{"$raw" => "merged\n"}
    })

    runner = start_supervised!({Runner, drive_opts(ctx) |> with_stub_merge(ctx.root)})
    assert %{state: :held, return_to: :awaiting_approve} = view(runner, ctx)
    assert Enum.filter(calls(ctx.repo), &(&1 in [approved, merge, regate])) == [approved]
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
  for {stage, state} <- [{"build", :building}, {"correct", :correcting}, {"design", :designing}] do
    test "a question in #{stage} starts one answerer with the approved records", ctx do
      %{packet: packet, brief: brief, ticket: ticket, spec: spec} =
        question_fixture(ctx, unquote(stage))

      runner = start_supervised!({Runner, question_opts(ctx)})
      assert %{state: unquote(state)} = view(runner, ctx)
      Runner.wake(runner, "[demo-1 question] Which parser should I use?")
      assert %{state: :asked, return_to: unquote(state)} = view(runner, ctx)

      text = File.read!(packet)
      refute text =~ "Relay target:"

      assert JSON.decode!(text) == %{
               "ticket" => "demo-1",
               "round" => 1,
               "head" => @head,
               "result" => Path.join(Path.dirname(packet), "runner-answerer-1-result.md"),
               "question" => "Which parser should I use?",
               "inputs" => [brief, ticket, spec],
               "relay_target" => %{
                 "address" => "t9",
                 "cwd" => ctx.repo,
                 "pid" => 1009,
                 "created_ms" => 1234
               }
             }

      validator =
        Path.join([
          System.fetch_env!("FOREMAN_SKILLS_CHECKOUT"),
          "skills/dispatch/scripts/validate_result.py"
        ])

      assert {_, 0} = System.cmd("python3", ["-I", validator, "answerer-packet", packet])

      assert Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker answerer")) ==
               [
                 "launch.py worker answerer demo-1 --round 1 --packet #{packet}"
               ]
    end
  end

  for {stage, state} <- [{"build", :building}, {"correct", :correcting}, {"design", :designing}] do
    test "a cited answer is sent once and resumes #{stage}", ctx do
      %{path: path} = question_fixture(ctx, unquote(stage))
      opts = question_opts(ctx)
      runner = start_supervised!({Runner, opts})
      Runner.wake(runner, "[demo-1 question] Which parser?")
      assert %{state: :asked} = view(runner, ctx)

      message =
        ~s([Answer to demo-1 question answerer-1] {"answer":"Use the parser.","citation":"brief.md#parser"})

      finish_answerer(ctx, %{
        outcome: "answered",
        answer: "Use the parser.",
        citation: "brief.md#parser"
      })

      respond(ctx.repo, %{
        "hc send --json t9 #{message}" => %{started: true, status: "working", turn: 2}
      })

      assert %{state: :asked} = poll(runner)[ctx.repo].builds["demo-1"]
      assert %{state: unquote(state)} = poll(runner)[ctx.repo].builds["demo-1"]
      assert [attempt, send, delivered] = relay_calls(ctx.repo)
      assert attempt =~ "loop_record.py runner demo-1 relay_attempt"
      assert send == "hc send --json t9 #{message}"
      assert delivered =~ "loop_record.py runner demo-1 relay_delivered"
      assert File.read!(path) =~ ~s("kind": "relay_delivered")

      :ok = stop_supervised!(Runner)
      runner = start_supervised!({Runner, opts})
      assert %{state: unquote(state)} = view(runner, ctx)
      assert relay_calls(ctx.repo) == [attempt, send, delivered]
    end
  end

  test "restart holds an attempted relay and never sends it again", ctx do
    %{path: path} = question_fixture(ctx, "correct")
    recovery_fixture(ctx, path)
    runner = ask_parser(ctx)
    finish_answerer(ctx, cited_answer())
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :asked
    append_receipt(path, %{kind: "relay_attempt", relay_id: "answerer-1", terminal: "t9"})
    assert %{state: :asked, question: %{relay: {:ambiguous, "t9"}}} = question_record(ctx)

    assert {_, %{state: :held, cause: "result-unknown", return_to: :correcting}} =
             restart_question(ctx)

    assert [%{"state" => "correcting", "cause" => "result-unknown"}] = hold_entries(path)
    assert relay_calls(ctx.repo) == []
  end

  test "an unconfirmed send leaves just the attempt, even across restart", ctx do
    %{path: path} = question_fixture(ctx, "build")
    recovery_fixture(ctx, path)
    runner = ask_parser(ctx)
    finish_answerer(ctx, cited_answer())
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :asked
    # The stub logs the send but returns no positive acknowledgement.
    assert %{state: :held, cause: "result-unknown", return_to: :building} =
             poll(runner)[ctx.repo].builds["demo-1"]

    assert [attempt, send] = relay_calls(ctx.repo)
    assert attempt =~ "relay_attempt"
    assert send =~ "hc send --json t9"
    assert {_, %{state: :held}} = restart_question(ctx)
    assert relay_calls(ctx.repo) == [attempt, send]
  end

  @owner_question "demo-q-0123456789abcdef"
  test "only the answerer's Docket question can supply the owner's text after restart", ctx do
    question_fixture(ctx, "build")
    runner = ask_parser(ctx)
    ask = owner_ask()
    show = "docket question show #{@owner_question} --json"
    finish_answerer(ctx, %{outcome: "owner", question_id: @owner_question}, %{show => ask})
    assert relay_calls(ctx.repo) == []
    assert %{question: %{result: nil, relay: :unsent}} = question_record(ctx)
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :asked

    assert %{
             question: %{
               result:
                 %{
                   "outcome" => "owner",
                   "question_id" => @owner_question,
                   "digest" => <<_::binary-size(64)>>
                 } = receipt
             }
           } = question_record(ctx)

    assert receipt |> Map.keys() |> Enum.sort() ==
             ["at", "digest", "kind", "outcome", "path", "question_id", "worker"]

    assert {runner, %{state: :asked}} = restart_question(ctx)
    assert relay_calls(ctx.repo) == []

    other = %{ask | id: "demo-q-1111111111111111", status: "answered", answer: %{write: "Not it"}}
    respond(ctx.repo, %{"docket question ls --json" => [other, ask]})
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :asked
    assert relay_calls(ctx.repo) == []

    message =
      ~S([Answer to demo-1 question answerer-1] {"answer":"Use streaming.\nKeep the CLI.","question_id":"demo-q-0123456789abcdef"})

    respond(ctx.repo, %{
      show => %{ask | status: "answered", answer: %{write: "Use streaming.\nKeep the CLI."}},
      "hc send --json t9 #{message}" => %{started: true, status: "working", turn: 2}
    })

    assert %{state: :building} = poll(runner)[ctx.repo].builds["demo-1"]
    assert [attempt, "hc send --json t9 " <> ^message, delivered] = relay_calls(ctx.repo)
    assert attempt =~ "relay_attempt"
    assert delivered =~ "relay_delivered"
    assert %{state: :building, question: %{relay: {:delivered, "t9"}}} = question_record(ctx)
  end

  test "the loop alone rebuilds every answerer checkpoint", ctx do
    %{path: path} = question_fixture(ctx, "design")
    append_receipt(path, %{kind: "agent", worker: "answerer", round: 2, terminal: "t91"})

    assert %{state: :asked, return_to: :designing, question: %{id: "answerer-2", result: nil}} =
             question_record(ctx)

    result = Path.join(Path.dirname(path), "evidence/runner-answerer-2-result.md")
    digest = String.duplicate("a", 64)

    append_receipt(path, %{
      kind: "result",
      worker: "answerer",
      path: result,
      outcome: "owner",
      question_id: @owner_question,
      digest: digest
    })

    assert %{
             state: :asked,
             question: %{
               result: %{
                 "path" => ^result,
                 "outcome" => "owner",
                 "question_id" => @owner_question,
                 "digest" => ^digest
               }
             }
           } = question_record(ctx)

    append_receipt(path, %{kind: "relay_attempt", relay_id: "answerer-2", terminal: "t9"})
    assert %{state: :asked, question: %{relay: {:ambiguous, "t9"}}} = question_record(ctx)

    append_receipt(path, %{kind: "relay_delivered", relay_id: "answerer-2", terminal: "t9"})
    assert %{state: :designing, question: %{relay: {:delivered, "t9"}}} = question_record(ctx)

    append_receipt(path, %{kind: "relay_attempt", relay_id: "answerer-2", terminal: "t10"})

    assert {:error, "invalid relay receipt history in loop.md"} =
             Runner.Records.read(question_opts(ctx), ctx.repo, :driving)["demo-1"]
  end

  for change <- [:wrong_id, :wrong_ticket, :wrong_kind, :different_author, :malformed_id] do
    @tag owner_change: change
    test "owner result with #{change} holds without sending", ctx do
      %{path: path} = question_fixture(ctx, "build")
      recovery_fixture(ctx, path)
      runner = ask_parser(ctx)
      ask = %{owner_ask() | status: "answered", answer: %{write: "Wrong answer"}}

      {id, ask} =
        case ctx.owner_change do
          :wrong_id -> {@owner_question, %{ask | id: "demo-q-9999999999999999"}}
          :wrong_ticket -> {@owner_question, %{ask | ticket: "demo-2"}}
          :wrong_kind -> {@owner_question, %{ask | kind: "confirm"}}
          :different_author -> {@owner_question, %{ask | asked_by: %{address: "t8"}}}
          :malformed_id -> {"--incorrect", %{ask | id: "--incorrect"}}
        end

      finish_answerer(ctx, %{outcome: "owner", question_id: id}, %{
        "docket question show #{id} --json" => ask
      })

      assert %{state: :held, return_to: :building} = poll(runner)[ctx.repo].builds["demo-1"]
      assert relay_calls(ctx.repo) == []
    end
  end

  for bad <- [
        :validator_rejects,
        :rewritten_during_validation,
        :different_round,
        :wrong_worker_round,
        :rewritten_after_validation
      ] do
    @tag bad_result: bad
    test "#{bad} holds without sending", ctx do
      %{path: path} = question_fixture(ctx, "build")
      recovery_fixture(ctx, path)
      runner = ask_parser(ctx)
      result = finish_answerer(ctx, cited_answer())
      validate = "validate_result.py answerer #{result}"

      case ctx.bad_result do
        :validator_rejects ->
          respond(ctx.repo, %{validate => failed_reply(1, "bad result")})

        :rewritten_during_validation ->
          respond(ctx.repo, %{
            validate => %{"$write" => [result, ~s({"outcome":"owner"})], "body" => cited_answer()}
          })

        :different_round ->
          File.rename!(result, String.replace(result, "answerer-1-", "answerer-2-"))

        :wrong_worker_round ->
          respond(ctx.repo, %{"hc get t91 --json" => answerer_terminal("finished", "2")})

        :rewritten_after_validation ->
          assert poll(runner)[ctx.repo].builds["demo-1"].state == :asked

          assert %{
                   question: %{
                     result:
                       %{
                         "path" => ^result,
                         "outcome" => "answered",
                         "digest" => <<_::binary-size(64)>>
                       } = receipt
                   }
                 } = question_record(ctx)

          refute Map.has_key?(receipt, "question_id")

          bytes = JSON.encode!(%{cited_answer() | answer: "Changed answer"})
          File.write!(result, bytes)
          respond(ctx.repo, %{validate => %{"$raw" => bytes}})
      end

      assert %{state: :held, cause: "agent-failed", return_to: :building} =
               poll(runner)[ctx.repo].builds["demo-1"]

      assert relay_calls(ctx.repo) == []
    end
  end

  for change <- [
        :finished,
        :changed_address,
        :replaced_process,
        :packet_without_target,
        :packet_with_malformed_target,
        :packet_for_another_round,
        :packet_with_prose_target
      ] do
    @tag target_change: change
    test "#{change} build terminal cannot receive a relay", ctx do
      %{path: path, packet: packet} = question_fixture(ctx, "build")
      recovery_fixture(ctx, path)
      runner = ask_parser(ctx)
      finish_answerer(ctx, cited_answer())
      assert poll(runner)[ctx.repo].builds["demo-1"].state == :asked
      terminal = question_terminal(ctx.repo)

      case ctx.target_change do
        :finished ->
          respond(ctx.repo, %{"hc get t9 --json" => %{terminal | state: "finished"}})

        :changed_address ->
          File.write!(path, "- Terminal: t10\n", [:append])
          respond(ctx.repo, %{"hc get t10 --json" => %{terminal | address: "t10"}})

        :replaced_process ->
          respond(ctx.repo, %{"hc get t9 --json" => %{terminal | pid: 1010}})

        :packet_without_target ->
          rewrite_packet(packet, &Map.delete(&1, "relay_target"))

        :packet_with_malformed_target ->
          rewrite_packet(packet, &put_in(&1, ["relay_target", "pid"], "1009"))

        :packet_for_another_round ->
          rewrite_packet(packet, &Map.put(&1, "round", 2))

        :packet_with_prose_target ->
          pin = packet |> File.read!() |> JSON.decode!() |> Map.fetch!("relay_target")
          File.write!(packet, "# answerer packet\n\nRelay target: #{JSON.encode!(pin)}\n")
      end

      assert %{state: :held, cause: "agent-failed", return_to: :building} =
               poll(runner)[ctx.repo].builds["demo-1"]

      assert relay_calls(ctx.repo) == []
    end
  end

  for priority <- [:hold, :stop, :ordinary] do
    @tag relay_priority: priority
    test "#{priority} wins over a result already ready to relay", ctx do
      %{path: path} = question_fixture(ctx, "build")
      recovery_fixture(ctx, path)
      runner = ask_parser(ctx)
      finish_answerer(ctx, cited_answer())
      assert poll(runner)[ctx.repo].builds["demo-1"].state == :asked
      id = "123456abcdef"

      case ctx.relay_priority do
        :hold ->
          respond(ctx.repo, %{
            "docket hold --list --json" => %{"demo-1" => %{reason: "Owner wait"}}
          })

        kind ->
          pending(ctx, [%{id: id, ticket: "demo-1", kind: to_string(kind)}], %{
            "instruct.py stop demo-1 #{id}" => %{
              "$raw" => "done #{id} t9 state=live status=idle held\n"
            }
          })
      end

      assert %{state: :held, return_to: :building} = poll(runner)[ctx.repo].builds["demo-1"]
      assert [%{"state" => "building"}] = hold_entries(path)
      assert relay_calls(ctx.repo) == []
    end
  end

  test "an instruction arriving during validation defers relay to the next owner-priority read",
       ctx do
    %{path: path} = question_fixture(ctx, "build")
    recovery_fixture(ctx, path)
    runner = ask_parser(ctx)
    result = finish_answerer(ctx, cited_answer())
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :asked

    instruction = %{id: "123456abcdef", ticket: "demo-1", kind: "ordinary"}

    go_state =
      Map.put(read_answers(ctx.repo)["go-state.py"], "pending_instructions", [instruction])

    respond(ctx.repo, %{
      "validate_result.py answerer #{result}" => %{
        "$merge_answers" => %{"go-state.py" => go_state},
        "$raw" => JSON.encode!(cited_answer())
      }
    })

    assert %{state: :asked} = poll(runner)[ctx.repo].builds["demo-1"]
    assert relay_calls(ctx.repo) == []
    assert %{state: :held, return_to: :building} = poll(runner)[ctx.repo].builds["demo-1"]
    assert relay_calls(ctx.repo) == []
  end

  test "a question to a held build is ignored without starting an answerer", ctx do
    path = closed_pull_fixture(ctx)
    runner = start_supervised!({Runner, question_opts(ctx)})
    assert %{state: :held} = view(runner, ctx)
    before = File.read!(path)
    _ = drain_lines()

    assert_ignored(runner, "[demo-1 question] Which parser?", "demo-1", "build is held")
    assert %{state: :held} = view(runner, ctx)
    assert File.read!(path) == before
    refute_answerer(ctx.repo)
  end

  test "an answerer fault holds the underlying state and recovery does not reopen the question",
       ctx do
    %{path: path, packet: answerer} = question_fixture(ctx, "build")
    recovery_fixture(ctx, path)
    opts = question_opts(ctx)
    runner = start_supervised!({Runner, opts})
    Runner.wake(runner, "[demo-1 question] Which parser?")
    assert %{state: :asked, return_to: :building} = view(runner, ctx)

    respond(ctx.repo, %{"hc get t91 --json" => answerer_terminal("finished")})

    assert %{state: :held, cause: "agent-failed", return_to: :building} =
             poll(runner)[ctx.repo].builds["demo-1"]

    assert [%{"state" => "building"}] = hold_entries(path)
    recovery_packet = File.read!(Path.join(Path.dirname(answerer), "runner-recovery-1.md"))
    assert recovery_packet =~ "Unanswered build question"
    assert recovery_packet =~ answerer

    recovery_result(ctx, path, %{
      outcome: "resume",
      resume_at: "building",
      reason: "checked the question",
      evidence: "scratch evidence"
    })

    assert %{state: :building} = poll(runner)[ctx.repo].builds["demo-1"]
    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, opts})
    assert %{state: :building} = view(runner, ctx)

    assert Enum.count(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker answerer ")) ==
             1
  end

  for kind <- ["stop", "ordinary"] do
    @tag instruction_kind: kind
    test "#{kind} instruction in the same read wins over a question", ctx do
      %{path: path} = question_fixture(ctx, "build")
      recovery_fixture(ctx, path)
      runner = start_supervised!({Runner, question_opts(ctx)})
      assert %{state: :building} = view(runner, ctx)
      id = "123456abcdef"
      stop = "instruct.py stop demo-1 #{id}"

      pending(ctx, [%{id: id, ticket: "demo-1", kind: ctx.instruction_kind}], %{
        stop => %{"$raw" => "done #{id} t9 state=live status=idle held\n"}
      })

      Runner.wake(runner, "[demo-1 question] Which parser?")
      expected_cause = if ctx.instruction_kind == "stop", do: "owner", else: "missing-rule"
      assert %{state: :held, cause: ^expected_cause, return_to: :building} = view(runner, ctx)

      assert Enum.any?(drain_lines(), fn {:line, line} ->
               line =~ "QUESTION ignored: owner instruction #{id} takes priority"
             end)

      assert stop in calls(ctx.repo) == (ctx.instruction_kind == "stop")
      refute_answerer(ctx.repo)
    end
  end

  test "restart reattaches the recorded answerer without starting another", ctx do
    question_fixture(ctx, "build")
    runner = start_supervised!({Runner, question_opts(ctx)})
    Runner.wake(runner, "[demo-1 question] Which parser?")
    assert %{state: :asked, return_to: :building} = view(runner, ctx)
    :ok = stop_supervised!(Runner)

    runner = start_supervised!({Runner, question_opts(ctx)})
    assert %{state: :asked, return_to: :building} = view(runner, ctx)
    _ = drain_lines()
    assert_ignored(runner, "[demo-1 question] Which parser?", "demo-1", "build is in asked")
    assert %{state: :asked, return_to: :building} = view(runner, ctx)
    assert Enum.count(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker answerer")) == 1
    assert Enum.any?(calls(ctx.repo), &(&1 == "hc get t91 --json"))
  end

  test "a design question pauses captures across restart and returns to designing with a stubbed relay",
       ctx do
    %{path: path} = question_fixture(ctx, "design")
    head = scratch_head(ctx.repo)
    visible(ctx.repo)

    File.write!(
      path,
      "- Worktree: #{ctx.repo}\n- Branch: feat/demo-1\n- Base SHA: #{head}\n- Design: Design round: mockups only\n",
      [:append]
    )

    opts = question_opts(ctx)
    runner = start_supervised!({Runner, opts})
    assert %{state: :designing} = view(runner, ctx)
    Runner.wake(runner, "[demo-1 question] Which parser?")
    assert %{state: :asked, return_to: :designing} = view(runner, ctx)

    captures = Path.join(ctx.repo, ".pi/design/demo-1/blue")
    File.mkdir_p!(captures)
    File.write!(Path.join(captures, "layout.png"), "scratch capture")
    doc(ctx.repo, "demo-1", "evidence/design-pack.md", "Blue layout\n")
    doc(ctx.repo, "demo-1", "report.md", "Mockup report\n")
    Runner.wake(runner, "[demo-1 images] #{captures} blue layout")
    assert %{state: :asked, return_to: :designing} = view(runner, ctx)

    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, opts})
    assert %{state: :asked, return_to: :designing} = view(runner, ctx)

    assert ["launch.py worker answerer " <> _] =
             Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker "))

    :ok = stop_supervised!(Runner)
    build_opts = Keyword.put(opts, :effects, {StubDesignRelay, self()})
    build = start_supervised!({Runner.Build, {ctx.repo, "demo-1", build_opts}})
    record = Runner.Records.read(opts, ctx.repo, :driving)["demo-1"]
    assert nil == Runner.Build.observe(build, record, true)
    assert %{state: :asked, return_to: :designing} = Runner.Build.snapshot(build)
    assert :ok = Runner.Build.step(build, :answered, %{return_to: :designing, clear: true})
    assert_received :design_answer_relayed
    assert %{state: :designing} = Runner.Build.snapshot(build)
  end

  for change <- [:mode, :park, :coordinator] do
    test "question claim rereads #{change} before starting an answerer", ctx do
      question_fixture(ctx, "build")
      runner = start_supervised!({Runner, question_opts(ctx)})
      assert %{state: :building} = view(runner, ctx)
      change_during_question_read(ctx.repo, unquote(change))

      reason =
        unquote(
          %{
            mode: "repo is watching",
            park: "repo is parked",
            coordinator: "repo has a live coordinator"
          }[change]
        )

      assert_ignored(runner, "[demo-1 question] Which parser?", "demo-1", reason)
      snapshot = Runner.snapshot(runner)[ctx.repo]
      assert %{state: :building} = snapshot.builds["demo-1"]
      assert snapshot.mode == unquote(if(change == :park, do: :paused, else: :watching))
      refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker answerer"))
    end
  end

  test "stdin accepts the build's path form; an unfinished or invalid result cannot relay", ctx do
    %{packet: packet} = question_fixture(ctx, "build")
    tree = ctx.repo
    file = Path.join([tree, "builds", "demo-1", "question.md"])
    File.mkdir_p!(Path.dirname(file))
    File.write!(file, "Which parser?\nThe brief should say.\n")
    {:ok, input} = StringIO.open("[demo-1 question] #{file}\n")
    runner = start_supervised!({Runner, Keyword.put(question_opts(ctx), :input, input)})
    assert_receive {:line, line}, 30_000
    assert line =~ "AGENT answerer t91"
    assert %{state: :asked, return_to: :building} = view(runner, ctx)

    assert %{"question" => "Which parser?\nThe brief should say.\n"} =
             JSON.decode!(File.read!(packet))

    File.write!(
      Path.join(Path.dirname(packet), "runner-answerer-1-result.md"),
      "Opaque worker output"
    )

    poll(runner)
    assert %{state: :asked} = view(runner, ctx)

    respond(ctx.repo, %{
      "hc get t91 --json" => answerer_terminal("finished"),
      "docket question ls --json" => [%{id: "demo-q-example", ticket: "demo-1", status: "open"}]
    })

    poll(runner)
    assert %{state: :held, cause: "agent-failed"} = view(runner, ctx)
    assert_receive {:line, line}
    assert line =~ "answerer result is invalid, changed, or for a different round"
    refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "hc send"))
  end

  test "an unrouteable question names the missing or ambiguous ticket", ctx do
    question_fixture(ctx, "build")
    runner = start_supervised!({Runner, question_opts(ctx)})

    assert_ignored(
      runner,
      "[missing-1 question] Which parser?",
      "missing-1",
      "no tracked repo records this ticket"
    )

    other = Path.join(ctx.root, "other")
    File.mkdir_p!(other)
    File.touch!(Path.join(other, "docket.toml"))
    answers(other, baseline(other))
    loop(other, "demo-1", "build", "terminal t90")

    answers(ctx.root, %{
      "ready-repos.py #{ctx.root}" => Enum.map([ctx.repo, other], &%{repo: &1, tracker: "files"})
    })

    assert_ignored(
      runner,
      "[demo-1 question] Which parser?",
      "demo-1",
      "more than one tracked repo records this ticket"
    )

    refute_answerer(ctx.repo)
    refute_answerer(other)
  end

  test "malformed question messages explain why they were ignored without holding", ctx do
    question_fixture(ctx, "build")
    runner = start_supervised!({Runner, question_opts(ctx)})

    for {line, ticket, reason} <- [
          {"[demo-1 question] " <> String.duplicate("a", 16_384), "demo-1",
           "message is too long"},
          {"[bad ticket question] Which parser?", "?", "invalid ticket"},
          {"[demo-1 question]   ", "demo-1", "empty question"},
          {"[demo-1 question] #{ctx.root}/question.md", "demo-1",
           "question file does not match the recorded worktree"}
        ] do
      assert_ignored(runner, line, ticket, reason)
      assert %{state: :building} = view(runner, ctx)
    end

    for line <- ["[demo-1 report] /tmp/question.md", "[docket] notice", "another message"] do
      Runner.wake(runner, line)
      _ = Runner.snapshot(runner)
      assert drain_lines() == []
    end

    refute_answerer(ctx.repo)
  end

  test "a non-driving repo explains why it ignored the build's question", ctx do
    question_fixture(ctx, "build")
    runner = start_supervised!({Runner, question_opts(ctx)})

    mode(ctx.repo, "watch")
    assert_ignored(runner, "[demo-1 question] Which parser?", "demo-1", "repo is watching")
    mode(ctx.repo, "drive")
    route(ctx.repo, %{source: "parked"})
    assert_ignored(runner, "[demo-1 question] Which parser?", "demo-1", "repo is parked")
    route(ctx.repo, %{source: "label", address: "t99"})

    assert_ignored(
      runner,
      "[demo-1 question] Which parser?",
      "demo-1",
      "repo has a live coordinator"
    )

    assert %{state: :building} = view(runner, ctx)
    refute_answerer(ctx.repo)
  end

  test "an already open Docket question blocks a second question with a reason", ctx do
    question_fixture(ctx, "build")

    respond(ctx.repo, %{
      "docket question ls --json" => [%{id: "demo-q-existing", ticket: "demo-1", status: "open"}]
    })

    runner = start_supervised!({Runner, question_opts(ctx)})

    assert_ignored(
      runner,
      "[demo-1 question] Which parser?",
      "demo-1",
      "ticket already has an open Docket question"
    )

    assert %{state: :building} = view(runner, ctx)
    refute_answerer(ctx.repo)
  end

  test "ineligible build states explain why the question cannot start an answerer", ctx do
    question_fixture(ctx, "try-it")
    runner = start_supervised!({Runner, question_opts(ctx)})
    assert_ignored(runner, "[demo-1 question] Which parser?", "demo-1", "build is in trying")
    assert %{state: :trying} = view(runner, ctx)
    refute_answerer(ctx.repo)
  end

  @tag timeout: 150_000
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

    app = %{id: "demo-1", title: "Scratch build", status: "in_progress"}
    approval = %{pull_answer() | head: head}
    merge = "gh pr merge 12 --merge --repo example/scratch --match-head-commit #{head}"

    publish_stage =
      "loop_record.py stage demo-1 --to publish --reason review passed; writing the PR --evidence head #{head} --foreman t75 --head #{head} --review-result pass --review-evidence #{review}"

    prepare = "launch.py prepare demo-1 --name demo-1-scratch-build --branch feat/demo-1"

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

  test "a granted visible ticket starts mockups, never a product build", ctx do
    mode(ctx.repo, "drive")
    select(ctx.repo, "demo-1")
    answers = read_answers(ctx.repo)

    capacity =
      update_in(answers["docket capacity --json"]["granted"], fn [grant] ->
        [%{grant | "job" => "design_round"}]
      end)["docket capacity --json"]

    path = Path.join(ctx.repo, "builds/demo-1/loop.md")
    dir = Path.dirname(path)
    File.mkdir_p!(Path.join(dir, "evidence"))
    prepare = "launch.py prepare demo-1 --name demo-1-mockup-layout --branch feat/demo-1"

    briefer =
      "launch.py worker briefer demo-1 --round 1 --packet #{dir}/evidence/runner-briefer-1.md"

    fills = "#{dir}/evidence/runner-briefer-1-result.md"
    doc(ctx.repo, "demo-1", "brief.md", "## Design\n<<FILL: Design>>\n")

    respond(ctx.repo, %{
      "docket capacity --json" => capacity,
      "docket ls --json" => [
        %{id: "demo-1", title: "Mockup layout", status: "open", labels: ["design"]}
      ],
      "docket show demo-1 --json" => %{id: "demo-1", visual: "yes", labels: ["design"]},
      prepare => %{
        "$write" => [
          path,
          "- Base SHA: #{@head}\n- Coordinator: t75\n- Brief: #{dir}/brief.md\n" <>
            stage_line("select", "prepare")
        ],
        "body" => %{}
      },
      briefer => worker_reply("briefer", 1, "t9"),
      "hc get t9 --json" => %{address: "t9", state: "finished"},
      "launch.py fill demo-1 --from #{fills}" => %{},
      "launch.py start demo-1" =>
        append_reply(
          path,
          "- Design: Design round: mockups only\n" <> stage_line("prepare", "design")
        )
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :briefing
    assert File.read!("#{dir}/evidence/runner-briefer-1.md") =~ "Design round: mockups only"
    File.write!(fills, "## Design\nDesign round: mockups only\n")
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :launching
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :designing

    refute Enum.any?(drain_lines(), fn {:line, line} ->
             String.contains?(line, "prepare → build")
           end)
  end

  test "a prepared brief cannot launch a product build without a Docket visibility classification",
       ctx do
    mode(ctx.repo, "drive")
    path = loop(ctx.repo, "demo-1", "prepare", "prepared")
    dir = Path.dirname(path)
    File.write!(path, "- Coordinator: t75\n- Brief: #{dir}/brief.md\n", [:append])
    receipt = %{kind: "agent", worker: "briefer", round: 1, terminal: "t9", inputs: []}
    File.write!(path, "- Runner: " <> JSON.encode!(receipt) <> "\n", [:append])
    doc(ctx.repo, "demo-1", "brief.md", "## Design\n<<FILL: Design>>\n")

    doc(
      ctx.repo,
      "demo-1",
      "evidence/runner-briefer-1-result.md",
      "## Design\nNone: nothing a user sees changes.\n"
    )

    respond(ctx.repo, %{
      "docket show demo-1 --json" => %{id: "demo-1"},
      "hc get t9 --json" => %{address: "t9", state: "finished"},
      "launch.py fill demo-1 --from #{dir}/evidence/runner-briefer-1-result.md" => %{},
      "launch.py start demo-1" => append_reply(path, stage_line("prepare", "build"))
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert %{state: :held} = view(runner, ctx)
    assert "docket show demo-1 --json" in calls(ctx.repo)

    refute Enum.any?(
             calls(ctx.repo),
             &String.starts_with?(&1, ["launch.py fill", "launch.py start"])
           )
  end

  test "a visible review pass starts try-it, then only a current result logs publish", ctx do
    {path, head, verdict} = review_fixture(ctx, "pass")
    dir = Path.dirname(path)
    visible(ctx.repo)
    report = "#{dir}/report.md"
    result = "#{dir}/evidence/runner-presenter-1-result.md"

    start =
      "launch.py worker presenter demo-1 --round 1 --packet #{dir}/evidence/runner-presenter-1.md"

    try_it =
      "loop_record.py stage demo-1 --to try-it --reason review passed; preparing try-it --evidence head #{head} --foreman t75 --head #{head} --review-result pass --review-evidence #{dir}/review.md"

    publish =
      "loop_record.py stage demo-1 --to publish --reason try-it presented --evidence head #{head}; #{result} --foreman t75"

    doc(ctx.repo, "demo-1", "report.md", "## Try it\nScratch preview inputs\n")
    worker_file = Path.join(ctx.root, "factory/workers/presenter/worker.md")
    File.mkdir_p!(Path.dirname(worker_file))
    File.write!(worker_file, "---\nx-house:\n  timeoutSeconds: 1800\n---\n")

    respond(ctx.repo, %{
      "validate_result.py verdict #{dir}/review.md" => verdict,
      try_it => append_reply(path, stage_line("review", "try-it")),
      start => worker_reply("presenter", 1, "t10"),
      "hc get t10 --json" => %{address: "t10", state: "live", status: %{state: "working"}},
      publish =>
        append_reply(
          path,
          stage_line("try-it", "publish", %{
            evidence: "head #{head}; #{result}",
            at: DateTime.to_iso8601(DateTime.utc_now())
          })
        )
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :trying
    assert File.read!("#{dir}/evidence/runner-presenter-1.md") =~ report
    before = visual_calls(ctx.repo)
    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :trying
    assert visual_calls(ctx.repo) == before
    File.write!(result, "Outcome: presented\nHead: #{head}\n\nPreview and recording evidence\n")
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :trying
    respond(ctx.repo, %{"hc get t10 --json" => %{address: "t10", state: "finished"}})

    writer =
      "launch.py worker writer demo-1 --round 1 --packet #{dir}/evidence/runner-writer-1.md"

    submit = "closeout.py publish demo-1 --title Demo --gate mix precommit"
    File.write!(path, "- Brief: builds/demo-1/brief.md\n", [:append])
    doc(ctx.repo, "demo-1", "brief.md", "## Done when\nGate: `mix precommit`\n")

    respond(ctx.repo, %{
      writer => worker_reply("writer", 1, "t12"),
      "hc get t12 --json" => %{address: "t12", state: "live", status: %{state: "working"}},
      submit => %{"$raw" => @pull <> "\n"}
    })

    assert %{state: :writing_pr} = poll(runner)[ctx.repo].builds["demo-1"]
    assert File.read!("#{dir}/evidence/runner-writer-1.md") =~ result

    worker = Path.join(ctx.root, "factory/workers/writer/worker.md")
    File.mkdir_p!(Path.dirname(worker))
    File.write!(worker, "---\nx-house:\n  timeoutSeconds: 1800\n---\n")
    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :writing_pr
    refute submit in calls(ctx.repo)

    body = "## Summary\nDemo\n\n## Evidence\nPreview and recording\n\n## Merge Danger\nNone\n"
    doc(ctx.repo, "demo-1", "evidence/runner-writer-1-result.md", "Title: Demo\n\n" <> body)
    respond(ctx.repo, %{"hc get t12 --json" => %{address: "t12", state: "finished"}})
    assert %{state: :publishing} = poll(runner)[ctx.repo].builds["demo-1"]
    assert File.read!("#{dir}/pr.md") == body

    assert Enum.filter(calls(ctx.repo), &(&1 in [try_it, start, publish, writer, submit])) ==
             [try_it, start, publish, writer, submit]
  end

  test "design captures start a presenter and the stopped prototype report starts mockup review",
       ctx do
    {path, head, dir} = design_fixture(ctx)

    presenter =
      "launch.py worker presenter demo-1 --round 1 --packet #{dir}/evidence/runner-presenter-1.md"

    reviewer = review_start(dir, 1)
    packet = "#{dir}/evidence/runner-presenter-1.md"

    respond(ctx.repo, %{
      presenter => worker_reply("presenter", 1, "t10"),
      reviewer => worker_reply("reviewer", 1, "t11")
    })

    opts = Keyword.put(drive_opts(ctx), :clock, fn -> ~U[2026-12-19 21:55:00Z] end)
    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :designing
    refute presenter in calls(ctx.repo)

    png = "#{ctx.repo}/.pi/design/demo-1/Blue/default.png"
    File.mkdir_p!(Path.dirname(png))
    File.write!(png, "scratch PNG")
    doc(ctx.repo, "demo-1", "evidence/design-pack.md", "Blue changes the layout.\n")
    Runner.wake(runner, "[demo-1 images] #{Path.dirname(png)} Blue")
    assert view(runner, ctx).state == :designing
    assert presenter in calls(ctx.repo)
    assert File.read!(packet) =~ png
    worker_file = Path.join(ctx.root, "factory/workers/presenter/worker.md")
    File.mkdir_p!(Path.dirname(worker_file))
    File.write!(worker_file, "---\nx-house:\n  timeoutSeconds: 1800\n---\n")
    before = visual_calls(ctx.repo)
    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :designing
    assert visual_calls(ctx.repo) == before

    respond(ctx.repo, %{"hc get t10 --json" => %{address: "t10", state: "finished"}})

    doc(
      ctx.repo,
      "demo-1",
      "evidence/runner-presenter-1-result.md",
      "Image: https://github.com/example/scratch/blob/#{@head}/demo-1/Blue/default.png?raw=true\n"
    )

    pins = File.read!("#{dir}/evidence/runner-presenter-1-result.md")
    doc(ctx.repo, "demo-1", "report.md", "Mockups report\n" <> pins)
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :design_review
    assert reviewer in calls(ctx.repo)
    assert File.read!("#{dir}/evidence/runner-reviewer-1.md") =~ "mockups"

    doc(ctx.repo, "demo-1", "review.md", "Mockup verdict\n")

    verdict = %{
      ticket: "demo-1",
      round: 1,
      head: head,
      base: head,
      verdict: "pass",
      reviewer: %{worker: "reviewer", terminal: "t11", model: "provider/model", harness: "pi"}
    }

    respond(ctx.repo, %{
      "validate_result.py verdict #{dir}/review.md" => verdict,
      "hc get t11 --json" => %{address: "t11", state: "finished"}
    })

    writer =
      "launch.py worker writer demo-1 --round 1 --packet #{dir}/evidence/runner-writer-1.md"

    draft = "#{dir}/evidence/runner-writer-1-result.json"
    file = "file-design-question.py demo-1 --draft #{draft} --report #{dir}/report.md"
    retire = "closeout.py retire demo-1 --design-round"
    File.cp!(@fixture, Path.join(ctx.opts[:dispatch], "file-design-question.py"))
    worker = Path.join(ctx.root, "factory/workers/writer/worker.md")
    File.mkdir_p!(Path.dirname(worker))
    File.write!(worker, "---\nx-house:\n  timeoutSeconds: 1800\n---\n")

    question = %{id: "demo-q-owner", ticket: "demo-1", kind: "design", status: "open"}

    respond(ctx.repo, %{
      writer => worker_reply("writer", 1, "t12"),
      "hc get t12 --json" => %{address: "t12", state: "live", status: %{state: "working"}},
      file => %{
        "$raw" => JSON.encode!(Map.take(question, [:id, :ticket, :status])),
        "$merge_answers" => %{
          "docket question ls --json" => [question],
          "docket question show demo-q-owner --json" => question
        }
      },
      retire =>
        append_reply(path, "- Retiring design tip: #{head}\n- Worktree: #{ctx.root}/retired\n")
    })

    assert %{state: :writing_design_question} = poll(runner)[ctx.repo].builds["demo-1"]
    packet = File.read!("#{dir}/evidence/runner-writer-1.md")
    assert packet =~ draft
    assert packet =~ "#{dir}/report.md"
    assert packet =~ "#{dir}/review.md"
    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :writing_design_question
    refute file in calls(ctx.repo)
    refute retire in calls(ctx.repo)

    capture = String.trim_leading(String.trim(pins), "Image: ")

    File.write!(
      draft,
      JSON.encode!(%{
        title: "Pick a layout",
        ask: "Which layout?",
        design_options: %{
          "Expanded Blue" => %{"Blue" => %{after: capture}},
          "Revise" => %{}
        }
      })
    )

    respond(ctx.repo, %{"hc get t12 --json" => %{address: "t12", state: "finished"}})
    assert %{state: :filing_design_question} = poll(runner)[ctx.repo].builds["demo-1"]
    refute retire in calls(ctx.repo)
    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :design_pick
    :ok = stop_supervised!(Runner)
    assert view(start_supervised!({Runner, opts}), ctx).state == :design_pick
    assert Enum.filter(calls(ctx.repo), &(&1 in [writer, file, retire])) == [writer, file, retire]
    assert hold_entries(path) == []
  end

  test "an open pictured question waits; its owner pick supplies the real brief after restart",
       ctx do
    {path, _, dir} = design_fixture(ctx)
    retired_design(path, ctx)
    question = put_design_question(ctx, "open")
    opts = drive_opts(ctx)
    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :design_pick
    assert visual_calls(ctx.repo) == []
    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :design_pick
    assert visual_calls(ctx.repo) == []

    pick = "demo-1 #{question.id} #{question.proposal} Expanded Blue"
    fills = "#{dir}/evidence/runner-briefer-1-result.md"
    prepare = "launch.py prepare demo-1 --name demo-1-build --branch feat/demo-1 --from #{fills}"

    briefer =
      "launch.py worker briefer demo-1 --round 1 --packet #{dir}/evidence/runner-briefer-1.md"

    fill = "launch.py fill demo-1 --from #{fills}"

    respond(ctx.repo, %{
      briefer => worker_reply("briefer", 1, "t10"),
      "hc get t10 --json" => %{address: "t10", state: "live", status: %{state: "working"}},
      prepare => %{
        "$raw" => "",
        "$merge_answers" => %{
          "docket capacity --json" => capacity([%{"ticket" => "demo-1", "job" => "after_pick"}]),
          "launch.py start demo-1" => %{
            "$append" => [path, "- Design: #{pick}\n" <> stage_line("design", "build")],
            "$merge_answers" => %{"docket capacity --json" => capacity([])},
            "$raw" => ""
          }
        }
      },
      fill => %{}
    })

    put_design_question(ctx, "answered")
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :rebriefing
    assert File.read!("#{dir}/evidence/runner-briefer-1.md") =~ pick

    :ok = stop_supervised!(Runner)
    File.write!(fills, "## Design\n#{pick}\n")
    respond(ctx.repo, %{"hc get t10 --json" => %{address: "t10", state: "finished"}})
    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :relaunching
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :building
    assert read_answers(ctx.repo)["docket capacity --json"]["granted"] == []

    assert Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "launch.py")) == [
             briefer,
             prepare,
             fill,
             "launch.py start demo-1"
           ]
  end

  test "a refused split relaunch records a rebriefing hold without repeating start", ctx do
    {path, head, dir} = design_fixture(ctx)
    retired_design(path, ctx)
    question = put_design_question(ctx, "answered")
    pick = "demo-1 #{question.id} #{question.proposal} Expanded Blue"

    row = %{
      kind: "agent",
      worker: "briefer",
      round: 1,
      terminal: "t10",
      head: head,
      inputs: ["picked build", pick]
    }

    File.write!(path, "- Runner: " <> JSON.encode!(row) <> "\n", [:append])
    doc(ctx.repo, "demo-1", "evidence/runner-briefer-1-result.md", "## Design\n#{pick}\n")
    fills = "#{dir}/evidence/runner-briefer-1-result.md"
    start = "launch.py start demo-1"
    recovery_fixture(ctx, path)

    respond(ctx.repo, %{
      "hc get t10 --json" => %{address: "t10", state: "finished"},
      "launch.py prepare demo-1 --name demo-1-build --branch feat/demo-1 --from #{fills}" => %{
        "$write" => [path, stage_line("prepare", "design") <> "- Coordinator: t75\n"],
        "body" => %{}
      },
      "launch.py fill demo-1 --from #{fills}" => %{},
      start => failed_reply(2, "launch: no ranked after-pick slot")
    })

    opts = drive_opts(ctx)
    runner = start_supervised!({Runner, opts})

    assert %{state: :held, cause: "launch-failed", return_to: :rebriefing, local: false} =
             view(runner, ctx)

    assert [%{"state" => "rebriefing", "reason" => "launch: no ranked after-pick slot"}] =
             hold_entries(path)

    :ok = stop_supervised!(Runner)

    assert %{state: :held, cause: "launch-failed", return_to: :rebriefing} =
             view(start_supervised!({Runner, opts}), ctx)

    assert Enum.count(calls(ctx.repo), &(&1 == start)) == 1
    assert_one_recovery(ctx.repo)
  end

  test "an owner request for revision launches a new mockup round, not a real brief", ctx do
    {path, _, dir} = design_fixture(ctx)
    retired_design(path, ctx)
    put_design_question(ctx, "answered", false)
    fills = "#{dir}/evidence/runner-briefer-1-result.md"

    doc(
      ctx.repo,
      "demo-1",
      "evidence/runner-briefer-1-result.md",
      "## Design\nDesign round: mockups only\n"
    )

    receipt = %{kind: "result", worker: "briefer", path: fills, outcome: "written"}
    File.write!(path, "- Runner: " <> JSON.encode!(receipt) <> "\n", [:append])
    go = "launch.py go demo-1 --name demo-1-build --branch feat/demo-1 --from #{fills}"

    new_loop =
      stage_line("prepare", "design") <>
        stage_line("design", "design", %{at: "2026-12-19T21:56:00Z"}) <>
        "- Design: Design round: mockups only\n- Terminal: t8\n"

    respond(ctx.repo, %{go => %{"$write" => [path, new_loop], "body" => %{}}})
    opts = Keyword.put(drive_opts(ctx), :clock, fn -> ~U[2026-12-19 21:56:00Z] end)
    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :designing
    :ok = stop_supervised!(Runner)
    assert view(start_supervised!({Runner, opts}), ctx).state == :designing
    assert Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "launch.py")) == [go]
  end

  for visual <- ["yes", "specified"] do
    @visual visual
    test "already #{if(visual == "yes", do: "picked", else: "specified")} visible work launches directly to build",
         ctx do
      mode(ctx.repo, "drive")
      path = loop(ctx.repo, "demo-1", "prepare", "prepared")
      dir = Path.dirname(path)
      visible(ctx.repo, @visual)
      question = if @visual == "yes", do: put_design_question(ctx, "answered")

      line =
        if question,
          do: "demo-1 #{question.id} #{question.proposal} Expanded Blue",
          else: "Specified: the owner described the look"

      File.write!(path, "- Coordinator: t75\n- Brief: #{dir}/brief.md\n", [:append])

      File.write!(
        path,
        "- Runner: " <>
          JSON.encode!(%{kind: "agent", worker: "briefer", round: 1, terminal: "t10", inputs: []}) <>
          "\n",
        [:append]
      )

      doc(ctx.repo, "demo-1", "brief.md", "## Design\n<<FILL: Design>>\n")
      fills = "#{dir}/evidence/runner-briefer-1-result.md"

      doc(
        ctx.repo,
        "demo-1",
        "evidence/runner-briefer-1-result.md",
        "## Design\nDesign round: mockups only\n"
      )

      respond(ctx.repo, %{
        "hc get t10 --json" => %{address: "t10", state: "finished"},
        "launch.py fill demo-1 --from #{fills}" => %{},
        "launch.py start demo-1" =>
          append_reply(path, "- Design: #{line}\n" <> stage_line("prepare", "build"))
      })

      opts = drive_opts(ctx)
      assert %{state: :held, cause: "agent-failed"} = view(start_supervised!({Runner, opts}), ctx)
      refute "launch.py start demo-1" in calls(ctx.repo)
      :ok = stop_supervised!(Runner)
      File.write!(fills, "## Design\n#{line}\n")
      runner = start_supervised!({Runner, opts})
      assert view(runner, ctx).state == :launching
      assert poll(runner)[ctx.repo].builds["demo-1"].state == :building
    end
  end

  test "mockup findings call the real round form and an explicit launcher refusal stops", ctx do
    {path, head, dir} = design_fixture(ctx)
    result = "#{dir}/review.md"

    row = %{
      kind: "agent",
      worker: "reviewer",
      round: 1,
      head: head,
      terminal: "t11",
      harness: "pi",
      model: "provider/model",
      inputs: ["mockups", "#{dir}/report.md"]
    }

    File.write!(path, "- Runner: " <> JSON.encode!(row) <> "\n", [:append])
    doc(ctx.repo, "demo-1", "review.md", "Findings\n")
    round = "launch.py round demo-1 --from #{dir}/evidence/runner-reviewer-1-round.md"

    refusal =
      "launch: Design: expected a picked design line; round rolled back, loop.md unchanged"

    respond(ctx.repo, %{
      "hc get t11 --json" => %{address: "t11", state: "finished"},
      "validate_result.py verdict #{result}" => %{
        ticket: "demo-1",
        round: 1,
        head: head,
        base: head,
        verdict: "findings",
        reviewer: Map.take(row, [:worker, :harness, :model, :terminal])
      },
      round => failed_reply(2, refusal)
    })

    recovery_fixture(ctx, path)
    opts = drive_opts(ctx)

    assert %{state: :held, cause: "launch-failed", return_to: :design_review, local: false} =
             view(start_supervised!({Runner, opts}), ctx)

    assert Enum.any?(drain_lines(), fn {:line, line} -> line =~ refusal end)
    :ok = stop_supervised!(Runner)

    assert %{state: :held, cause: "launch-failed", return_to: :design_review} =
             view(start_supervised!({Runner, opts}), ctx)

    assert [%{"state" => "design_review", "cause" => "launch-failed"}] = hold_entries(path)
    assert_one_recovery(ctx.repo)
    assert Enum.count(calls(ctx.repo), &(&1 == round)) == 1
  end

  for stop <- [:watch, :park, :coordinator] do
    @stop stop
    test "#{stop} observed during visual verdict validation prevents the claimed try-it step",
         ctx do
      {path, _head, verdict} = review_fixture(ctx, "pass")
      visible(ctx.repo)
      validator = "validate_result.py verdict #{Path.dirname(path)}/review.md"

      change =
        case @stop do
          :watch ->
            %{
              "$write" => [mode(ctx.repo, "drive"), "x-house:\n  runner: watch\n"],
              "body" => verdict
            }

          :park ->
            route_during_verdict(ctx.repo, %{source: "parked"}, verdict)

          :coordinator ->
            route_during_verdict(ctx.repo, %{source: "own", address: "t99"}, verdict)
        end

      respond(ctx.repo, %{validator => change})
      before = File.read!(path)
      runner = start_supervised!({Runner, drive_opts(ctx)})
      assert view(runner, ctx).state == :reviewing
      assert validator in calls(ctx.repo)
      assert visual_calls(ctx.repo) == []
      assert File.read!(path) == before
    end
  end

  test "a corrected head after an accepted try-it returns to review and needs a fresh try-it",
       ctx do
    mode(ctx.repo, "drive")
    first = scratch_head(ctx.repo)
    path = loop(ctx.repo, "demo-1", "try-it", "head #{first}")
    dir = Path.dirname(path)
    visible(ctx.repo)
    File.write!(path, "- Branch: feat/demo-1\n- Base SHA: #{first}\n", [:append])
    doc(ctx.repo, "demo-1", "evidence/runner-presenter-1-result.md", "Old try-it evidence\n")

    log(
      path,
      "try-it",
      "publish",
      "try-it presented",
      "head #{first}; #{dir}/evidence/runner-presenter-1-result.md"
    )

    second = advance_head(ctx.repo)
    File.cp!(@fixture, Path.join(ctx.opts[:dispatch], "validate_result.py"))

    reviewer = review_start(dir, 1)
    review_start = "launch.py review-start demo-1"

    try_it =
      "loop_record.py stage demo-1 --to try-it --reason review passed; preparing try-it --evidence head #{second} --foreman t75 --head #{second} --review-result pass --review-evidence #{dir}/review.md"

    presenter =
      "launch.py worker presenter demo-1 --round 2 --packet #{dir}/evidence/runner-presenter-2.md"

    respond(ctx.repo, %{
      review_start =>
        append_reply(path, stage_line("publish", "review", %{evidence: "branch HEAD #{second}"})),
      reviewer => worker_reply("reviewer", 1, "t11"),
      try_it => append_reply(path, stage_line("review", "try-it", %{evidence: "head #{second}"})),
      presenter => worker_reply("presenter", 2, "t12")
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert %{state: :reviewing} = view(runner, ctx)
    assert File.read!("#{dir}/evidence/runner-reviewer-1.md") =~ "Head: #{second}"

    doc(ctx.repo, "demo-1", "review.md", "Fresh verdict\n")

    respond(ctx.repo, %{
      "hc get t11 --json" => %{address: "t11", state: "finished"},
      "validate_result.py verdict #{dir}/review.md" => %{
        ticket: "demo-1",
        round: 1,
        head: second,
        base: first,
        verdict: "pass",
        reviewer: %{worker: "reviewer", terminal: "t11", model: "provider/model", harness: "pi"}
      }
    })

    assert %{state: :trying} = poll(runner)[ctx.repo].builds["demo-1"]
    assert File.read!("#{dir}/evidence/runner-presenter-2.md") =~ "Head: #{second}"

    assert Enum.filter(calls(ctx.repo), &(&1 in [review_start, reviewer, try_it, presenter])) ==
             [review_start, reviewer, try_it, presenter]

    refute Enum.any?(
             calls(ctx.repo),
             &String.starts_with?(&1, ["closeout.py publish", "launch.py worker writer"])
           )
  end

  for outcome <- ["try_failed", "presented"] do
    @outcome outcome
    test "#{outcome} without try-it proof for the current head sends one round", ctx do
      mode(ctx.repo, "drive")
      first = scratch_head(ctx.repo)
      path = loop(ctx.repo, "demo-1", "try-it", "head #{first}")
      visible(ctx.repo)
      File.write!(path, "- Branch: feat/demo-1\n", [:append])
      dir = Path.dirname(path)
      result = "#{dir}/evidence/runner-presenter-1-result.md"

      receipt = %{
        kind: "agent",
        worker: "presenter",
        round: 1,
        head: first,
        terminal: "t10",
        inputs: ["try-it"]
      }

      File.write!(path, "- Runner: " <> JSON.encode!(receipt) <> "\n", [:append])

      doc(
        ctx.repo,
        "demo-1",
        "evidence/runner-presenter-1-result.md",
        "Outcome: #{@outcome}\nHead: #{first}\n\nScratch evidence\n"
      )

      if @outcome == "presented", do: advance_head(ctx.repo)
      round = "launch.py round demo-1 --from #{dir}/evidence/runner-presenter-1-round.md"

      respond(ctx.repo, %{
        "hc get t10 --json" => %{address: "t10", state: "finished"},
        round => append_reply(path, stage_line("try-it", "build"))
      })

      opts = drive_opts(ctx)
      runner = start_supervised!({Runner, opts})
      assert view(runner, ctx).state == :building
      :ok = stop_supervised!(Runner)
      assert view(start_supervised!({Runner, opts}), ctx).state == :building
      assert Enum.count(calls(ctx.repo), &(&1 == round)) == 1
      refute Enum.any?(calls(ctx.repo), &String.contains?(&1, ["--to publish", "worker writer"]))
      assert File.regular?(result)
    end
  end

  defp route_during_verdict(repo, route, verdict) do
    %{
      "$merge_answers" => %{"docket coordinator --json" => %{repo => route}},
      "$raw" => JSON.encode!(verdict)
    }
  end

  defp visual_calls(repo),
    do:
      Enum.filter(
        calls(repo),
        &String.starts_with?(&1, ["launch.py", "loop_record.py", "closeout.py"])
      )

  defp advance_head(repo) do
    assert {"", 0} =
             System.cmd(
               "git",
               [
                 "-c",
                 "user.name=Fixture",
                 "-c",
                 "user.email=fixture@example.test",
                 "commit",
                 "--allow-empty",
                 "-qm",
                 "correction"
               ],
               cd: repo
             )

    assert {head, 0} = System.cmd("git", ["rev-parse", "HEAD"], cd: repo)
    String.trim(head)
  end

  defp retired_design(path, ctx) do
    File.write!(path, "- Retiring design tip: #{@head}\n- Worktree: #{ctx.root}/retired\n", [
      :append
    ])
  end

  defp put_design_question(ctx, status, approved \\ true) do
    question = %{
      id: "demo-q-owner",
      ticket: "demo-1",
      kind: "design",
      status: status,
      proposal: String.duplicate("b", 64),
      design_approved: approved,
      approved_option: if(approved, do: "Expanded Blue"),
      answer: %{pick: [if(approved, do: "Expanded Blue", else: "Neither")]},
      design_options: %{"Neither" => %{}, "Expanded Blue" => %{"badge" => ["scratch image"]}}
    }

    respond(ctx.repo, %{
      "docket question ls --json" => [Map.take(question, [:id, :ticket, :kind, :status])],
      "docket question show #{question.id} --json" => question
    })

    question
  end

  defp design_fixture(ctx) do
    mode(ctx.repo, "drive")
    head = scratch_head(ctx.repo)
    path = loop(ctx.repo, "demo-1", "design", "prototype started")
    dir = Path.dirname(path)
    visible(ctx.repo)
    File.mkdir_p!("#{dir}/evidence")
    File.cp!(@fixture, Path.join(ctx.opts[:dispatch], "validate_result.py"))

    File.write!(
      path,
      "- Branch: feat/demo-1\n- Base SHA: #{head}\n- Worktree: #{ctx.repo}\n- Build name: demo-1-build\n- Tickets: demo-1\n- Design: Design round: mockups only\n- Terminal: t8\n- Coordinator: t75\n",
      [:append]
    )

    respond(ctx.repo, %{
      "hc get t8 --json" => %{address: "t8", state: "live", status: %{state: "working"}},
      "hc ls --json --label ticket=demo-1" => terminals([])
    })

    {path, head, dir}
  end

  defp visible(repo, visual \\ "yes") do
    label = if visual == "yes", do: ["design"], else: []

    respond(repo, %{
      "docket ls --json" => [%{id: "demo-1", status: "open", labels: label}],
      "docket show demo-1 --json" => %{
        id: "demo-1",
        status: "open",
        visual: visual,
        labels: label,
        visual_quote: "Keep the same layout."
      }
    })
  end

  for {effect, attempt} <- [
        file_design_question: "design-filing",
        retire_design_round: "design-retiring"
      ] do
    @tag design_attempt: attempt
    test "an unconfirmed #{effect} attempt holds after restart without repeating it", ctx do
      {path, head, dir} = design_fixture(ctx)
      recovery_fixture(ctx, path)
      draft = "#{dir}/evidence/runner-writer-1-result.json"
      question = put_design_question(ctx, "open")

      rows = [
        %{
          kind: "agent",
          worker: "writer",
          round: 1,
          head: head,
          terminal: "t12",
          inputs: ["design question"]
        },
        %{kind: "result", worker: "writer", path: draft, outcome: "design-filing"}
      ]

      rows =
        if ctx.design_attempt == "design-retiring",
          do:
            rows ++
              [
                %{
                  kind: "result",
                  worker: "writer",
                  path: draft,
                  outcome: "design-open:#{question.id}"
                },
                %{kind: "result", worker: "writer", path: draft, outcome: "design-retiring"}
              ],
          else: rows

      for row <- rows, do: File.write!(path, "- Runner: " <> JSON.encode!(row) <> "\n", [:append])

      opts = drive_opts(ctx)
      runner = start_supervised!({Runner, opts})

      assert %{state: :held, cause: "result-unknown", return_to: :filing_design_question} =
               view(runner, ctx)

      :ok = stop_supervised!(Runner)

      assert %{state: :held, cause: "result-unknown"} =
               view(start_supervised!({Runner, opts}), ctx)

      assert [%{"state" => "filing_design_question"}] = hold_entries(path)
      assert_one_recovery(ctx.repo)

      refute Enum.any?(
               calls(ctx.repo),
               &String.starts_with?(&1, ["closeout.py retire", "file-design-question.py"])
             )
    end
  end

  test "a closed pull records a missing-rule hold and starts one recovery worker", ctx do
    path = closed_pull_fixture(ctx)
    runner = start_supervised!({Runner, drive_opts(ctx)})

    assert %{state: :held, cause: "missing-rule", return_to: :awaiting_approve} =
             view(runner, ctx)

    assert [%{"cause" => "missing-rule", "state" => "awaiting_approve", "fact" => fact}] =
             hold_entries(path)

    assert fact =~ "no_row (world)"
    assert [%{"recovery" => "t80", "hold_index" => 2}] = event_entries(path, "hold-recovery")

    assert {:ok, %{hold: %{"recovery" => "t80"}}} =
             Foreman.Runner.Records.read(drive_opts(ctx), ctx.repo, :driving)["demo-1"]

    assert read_answers(ctx.repo)["docket hold --list --json"]["demo-1"]["reason"] =~
             "missing-rule: pull closed"

    assert_receive {:line, line}
    assert line =~ "HOLD missing-rule"
    assert_receive {:line, agent}
    assert agent =~ "AGENT recovery t80"
    assert File.read!(Path.join(Path.dirname(path), "evidence/runner-recovery-1.md")) =~ path

    assert Enum.count(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker recovery ")) ==
             1
  end

  test "restart links an already launched recovery without another worker", ctx do
    path = closed_pull_fixture(ctx)
    respond(ctx.repo, %{"$refuse_hold_link" => true})
    opts = drive_opts(ctx)
    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :held
    assert event_entries(path, "hold-recovery") == []
    assert_one_recovery(ctx.repo)
    :ok = stop_supervised!(Runner)

    respond(ctx.repo, %{"$refuse_hold_link" => false})
    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :held
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :held
    assert [%{"recovery" => "t80"}] = event_entries(path, "hold-recovery")
    assert_one_recovery(ctx.repo)
  end

  test "an approval attempt holds without reissuing approval", ctx do
    {path, _, approved} = integration_fixture(ctx)
    recovery_fixture(ctx, path)
    head = Runner.Packet.fields_in(File.read!(path))["Base SHA"]
    attempt = JSON.encode!(%{pull: @pull, head: head, status: "started"})
    File.write!(path, "- Approval attempt: " <> attempt <> "\n", [:append])

    runner = start_supervised!({Runner, drive_opts(ctx)})

    assert %{state: :held, return_to: :awaiting_approve, cause: "result-unknown"} =
             view(runner, ctx)

    assert [%{"reason" => reason}] = hold_entries(path)
    assert reason =~ @pull
    assert reason =~ head
    refute approved in calls(ctx.repo)
  end

  for {target, outcome, expected} <- [
        {"awaiting_approve", "resume", :awaiting_approve},
        {"merging", "resume", :held},
        {nil, "owner", :held}
      ] do
    @tag target: target, outcome: outcome, expected: expected
    test "recovery #{outcome} to #{target || "owner"} stays on the recorded edge", ctx do
      path = closed_pull_fixture(ctx)
      runner = start_supervised!({Runner, drive_opts(ctx)})
      assert view(runner, ctx).state == :held

      result = %{
        outcome: ctx.outcome,
        reason: "examined the stopped build",
        evidence: "scratch evidence"
      }

      result = if ctx.target, do: Map.put(result, :resume_at, ctx.target), else: result
      recovery_result(ctx, path, result)
      assert view(runner, ctx).state == :held
      assert poll(runner)[ctx.repo].builds["demo-1"].state == ctx.expected

      if ctx.expected == :awaiting_approve do
        assert ["docket release demo-1 --json"] ==
                 Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "docket release "))

        assert [%{"outcome" => "resume", "resume_at" => "awaiting_approve"}] =
                 event_entries(path, "recovery")
      else
        refute "docket release demo-1 --json" in calls(ctx.repo)
        _ = poll(runner)

        if ctx.outcome == "owner" do
          assert event_entries(path, "recovery") == []
        else
          assert event_entries(path, "recovery") == []

          assert Enum.any?(drain_lines(), fn {:line, line} ->
                   line =~ "resume must name awaiting_approve"
                 end)
        end

        assert length(hold_entries(path)) == 1
      end
    end
  end

  for {kind, infix, field, resolved} <- [
        {"question", "q", "status", "answered"},
        {"step", "s", "state", "done"}
      ] do
    @tag ask_kind: kind,
         ask_infix: infix,
         ask_state: field,
         ask_resolved: resolved,
         timeout: 120_000
    test "recovery waits for the exact Docket #{kind} across restart", ctx do
      path = closed_pull_fixture(ctx)
      opts = drive_opts(ctx)
      runner = start_supervised!({Runner, opts})
      assert view(runner, ctx).state == :held
      id = "demo-#{ctx.ask_infix}-0123456789abcdef"
      ask = %{"id" => id, "ticket" => "demo-1", ctx.ask_state => "open"}
      ask_read = "docket #{ctx.ask_kind} show #{id} --json"
      respond(ctx.repo, %{ask_read => ask, "docket hold --list --json" => %{}})

      recovery_result(ctx, path, %{
        outcome: "owner",
        reason: "Needs owner input",
        evidence: "Filed Docket ask",
        waits_on: id
      })

      assert poll(runner)[ctx.repo].builds["demo-1"].state == :held
      assert [%{"outcome" => "owner", "evidence" => evidence}] = event_entries(path, "recovery")
      assert %{"waits_on" => ^id} = JSON.decode!(evidence)
      :ok = stop_supervised!(Runner)

      respond(ctx.repo, %{
        "docket hold --list --json" => %{},
        "docket question ls --json" => [
          %{id: "demo-q-aaaaaaaaaaaaaaaa", ticket: "demo-1", status: "answered"}
        ]
      })

      runner = start_supervised!({Runner, opts})
      assert view(runner, ctx).state == :held
      done = Map.put(ask, ctx.ask_state, ctx.ask_resolved)
      respond(ctx.repo, %{ask_read => %{done | "ticket" => "demo-2"}})
      assert poll(runner)[ctx.repo].builds["demo-1"].state == :held
      respond(ctx.repo, %{ask_read => done})
      assert poll(runner)[ctx.repo].builds["demo-1"].state == :awaiting_approve
      assert [%{"outcome" => "owner"}, %{"outcome" => "resume"}] = event_entries(path, "recovery")
      refute "docket release demo-1 --json" in calls(ctx.repo)
    end
  end

  test "owner's Docket hold records the interrupted state and release does not start recovery",
       ctx do
    {path, _, _} = integration_fixture(ctx)
    recovery_fixture(ctx, path)

    respond(ctx.repo, %{
      "docket hold --list --json" => %{
        "demo-1" => %{reason: "owner asked to wait", waits_on: "owner", by: "t6"}
      }
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert %{state: :held, cause: "owner", return_to: :awaiting_approve} = view(runner, ctx)
    assert [%{"cause" => "owner", "state" => "awaiting_approve"}] = hold_entries(path)
    refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker recovery "))

    respond(ctx.repo, %{"docket hold --list --json" => %{}})
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :awaiting_approve

    assert [%{"outcome" => "resume", "resume_at" => "awaiting_approve"}] =
             event_entries(path, "recovery")

    refute "docket release demo-1 --json" in calls(ctx.repo)
  end

  test "a stop instruction wins over Approve and is neither interrupted nor recorded twice",
       ctx do
    {path, _, approved} = integration_fixture(ctx)
    recovery_fixture(ctx, path)
    id = "123456abcdef"
    stop = "instruct.py stop demo-1 #{id}"

    hold = %{
      "demo-1" => %{
        reason: "Stopped on the owner's instruction #{id}",
        waits_on: "instruction:#{id}",
        by: "t75"
      }
    }

    pending(ctx, [%{id: id, ticket: "demo-1", kind: "stop"}], %{
      stop => %{
        "$raw" => "done #{id} t9 state=live status=idle held\n",
        "$merge_answers" => %{"docket hold --list --json" => hold}
      }
    })

    opts = drive_opts(ctx)
    runner = start_supervised!({Runner, opts})
    assert %{state: :held, cause: "owner", return_to: :awaiting_approve} = view(runner, ctx)
    assert [%{"cause" => "owner", "fact" => fact}] = hold_entries(path)
    assert fact =~ id

    assert ["loop_record.py event demo-1 hold " <> _, ^stop] =
             Enum.filter(
               calls(ctx.repo),
               &(&1 == stop or String.starts_with?(&1, "loop_record.py event demo-1 hold "))
             )

    refute approved in calls(ctx.repo)
    :ok = stop_supervised!(Runner)

    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :held
    assert Enum.count(calls(ctx.repo), &(&1 == stop)) == 1
    assert length(hold_entries(path)) == 1
  end

  test "restart completes a recorded owner hold whose stop was not attempted", ctx do
    {path, _, _} = integration_fixture(ctx)
    recovery_fixture(ctx, path)
    id = "123456abcdef"
    stop = "instruct.py stop demo-1 #{id}"
    fields = "- Fix rounds: 0\n- Terminal: t9\n"

    hold = %{
      kind: "event",
      event: "hold",
      cause: "owner",
      state: "awaiting_approve",
      reason: "Owner stop instruction #{id}",
      fact: "stop instruction #{id}"
    }

    File.write!(path, fields <> "- Stage log: " <> JSON.encode!(hold) <> "\n", [:append])
    note = "- 2026-12-21 user: [instruction #{id} stop round 1 terminal t9] stop\n"
    row = fn body -> [%{id: "demo-1", status: "in_progress", body: body}] end
    docket_hold = %{"demo-1" => %{reason: "Owner stop", waits_on: "instruction:#{id}"}}

    pending(ctx, [%{id: id, ticket: "demo-1", kind: "stop"}], %{
      "docket ls --json" => row.(note),
      stop => %{
        "$raw" => "done #{id}\n",
        "$merge_answers" => %{
          "docket ls --json" =>
            row.(note <> "- 2026-12-21 user: [instruction #{id} done] verified\n"),
          "docket hold --list --json" => docket_hold
        }
      }
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :held
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :held
    assert Enum.count(calls(ctx.repo), &(&1 == stop)) == 1
    assert length(hold_entries(path)) == 1
  end

  for status <- ["recorded", "seen", "acting", "done"] do
    @tag resume_status: status, timeout: 150_000
    test "owner resume reconciles after restart from #{status}", ctx do
      {path, _, approved} = integration_fixture(ctx)
      recovery_fixture(ctx, path)
      File.write!(path, "- Fix rounds: 0\n- Terminal: t9\n", [:append])
      stop_id = "123456abcdef"
      resume_id = "abcdef123456"
      stop_call = "instruct.py stop demo-1 #{stop_id}"
      hold = %{"demo-1" => %{reason: "Owner stop", waits_on: "instruction:#{stop_id}"}}
      note = fn text -> "- 2026-12-21 user: #{text}\n" end
      stop_note = note.("[instruction #{stop_id} stop round 1 terminal t9] stop")

      stop_done =
        stop_note <> note.("[instruction #{stop_id} done] t9 state=live status=idle held")

      ticket = fn body -> %{"id" => "demo-1", "status" => "in_progress", "body" => body} end
      stop_row = %{id: stop_id, ticket: "demo-1", kind: "stop"}
      resume_row = %{id: resume_id, ticket: "demo-1", kind: "resume"}

      pending(ctx, [stop_row], %{
        "docket ls --json" => [ticket.(stop_note)],
        stop_call => %{
          "$raw" => "done #{stop_id}\n",
          "$merge_answers" => %{"docket hold --list --json" => hold}
        }
      })

      opts = drive_opts(ctx)
      runner = start_supervised!({Runner, opts})
      assert view(runner, ctx).state == :held
      :ok = stop_supervised!(Runner)
      assert [%{"state" => "awaiting_approve", "cause" => "owner"}] = hold_entries(path)

      # Other instructions and an unverifiable resume cannot move this build.
      pending(ctx, [resume_row], %{"docket ls --json" => [ticket.(stop_done)]})
      runner = start_supervised!({Runner, opts})
      assert view(runner, ctx).state == :held
      refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "instruct.py outcome"))
      :ok = stop_supervised!(Runner)

      base = stop_done <> note.("[instruction #{resume_id}] resume demo-1")

      text = fn
        "recorded" -> base
        status -> base <> note.("[instruction #{resume_id} #{status}] verified stop #{stop_id}")
      end

      steps = ~w(seen acting done)
      completed? = ctx.resume_status == "done"
      go = read_answers(ctx.repo)["go-state.py"]["body"]
      empty_pending = %{"$exit" => 4, "body" => Map.put(go, "pending_instructions", [])}

      responses =
        Map.new(steps, fn status ->
          command =
            "instruct.py outcome demo-1 #{resume_id} #{status} --evidence verified stop #{stop_id}"

          updates = %{"docket ls --json" => [ticket.(text.(status))]}

          updates =
            if status == "done",
              do:
                Map.merge(updates, %{
                  "docket hold --list --json" => %{},
                  "go-state.py" => empty_pending
                }),
              else: updates

          {command, %{"$raw" => "#{status} #{resume_id}\n", "$merge_answers" => updates}}
        end)

      pending(
        ctx,
        if(completed?, do: [], else: [resume_row]),
        Map.put(responses, "docket ls --json", [ticket.(text.(ctx.resume_status))])
      )

      runner = start_supervised!({Runner, opts})
      actual = view(runner, ctx).state

      expected =
        if completed?,
          do: ["done"],
          else:
            Enum.drop(steps, Enum.find_index(["recorded" | steps], &(&1 == ctx.resume_status)))

      assert Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "instruct.py outcome")) ==
               Enum.map(
                 expected,
                 &"instruct.py outcome demo-1 #{resume_id} #{&1} --evidence verified stop #{stop_id}"
               )

      assert actual == :awaiting_approve

      assert [%{"outcome" => "resume", "resume_at" => "awaiting_approve"}] =
               event_entries(path, "recovery")

      assert Enum.count(calls(ctx.repo), &(&1 == stop_call)) == 1
      refute "docket release demo-1 --json" in calls(ctx.repo)
      refute approved in calls(ctx.repo)
    end
  end

  test "a replay that leaves the stop hold active is not retried on polls or restart", ctx do
    {path, replay, _} = completed_resume_fixture(ctx)
    # The script can exit successfully without releasing a hold.
    respond(ctx.repo, %{replay => %{"$raw" => "done abcdef123456\n"}})
    opts = drive_opts(ctx)

    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :held
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :held
    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :held
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :held

    assert Enum.filter(calls(ctx.repo), &String.starts_with?(&1, "instruct.py outcome")) == [
             replay
           ]

    assert Enum.count(drain_lines(), fn {:line, line} ->
             line =~ "Resume abcdef123456 is done but hold instruction:123456abcdef remains"
           end) == 1

    assert event_entries(path, "recovery") == []
    refute "docket release demo-1 --json" in calls(ctx.repo)

    respond(ctx.repo, %{"docket hold --list --json" => %{}})
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :awaiting_approve
  end

  @history "instruct.py status demo-1 --json"
  defp history_rows do
    [
      %{
        id: "123456abcdef",
        kind: "stop",
        status: "done",
        round: "1",
        terminal: "t9",
        order: 1,
        created_order: 0,
        binding: true
      },
      %{
        id: "abcdef123456",
        kind: "resume",
        status: "done",
        round: nil,
        terminal: nil,
        order: 3,
        created_order: 2,
        binding: nil
      }
    ]
  end

  test "the instruction history comes from instruct.py status, not from the ticket's notes",
       ctx do
    {path, replay, _} = completed_resume_fixture(ctx)
    [ticket] = read_answers(ctx.repo)["docket ls --json"]

    # Notes in a form only skills' script understands: the runner has no parser of its own.
    respond(ctx.repo, %{
      "docket ls --json" => [%{ticket | "body" => "- some later note format\n"}],
      @history => history_rows(),
      replay => %{
        "$raw" => "done abcdef123456\n",
        "$merge_answers" => %{"docket hold --list --json" => %{}}
      }
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :awaiting_approve
    assert @history in calls(ctx.repo)
    assert [%{"outcome" => "resume"}] = event_entries(path, "recovery")
  end

  test "an unreadable or malformed instruction history never resumes", ctx do
    {path, replay, _} = completed_resume_fixture(ctx)
    [stop, resume] = history_rows()

    cases = [
      {"command fails", %{"$exit" => 1, "body" => []}},
      {"not a list", %{rows: [stop, resume]}},
      {"not rows", ["stop", "resume"]},
      {"no creation index", [stop, Map.delete(resume, :created_order)]},
      {"created after its latest note", [stop, %{resume | created_order: 4}]},
      {"negative index", [%{stop | created_order: -1}, resume]},
      {"repeated id", [stop, resume, resume]},
      {"repeated creation index", [stop, %{resume | created_order: 0}]},
      {"unknown kind", [stop, %{resume | kind: "restart"}]},
      {"unknown status", [stop, %{resume | status: "finished"}]},
      {"malformed id", [stop, %{resume | id: "ABCDEF123456"}]},
      {"stop without a round", [%{stop | round: nil}, resume]},
      {"resume created before its stop completed",
       [%{stop | order: 2}, %{resume | created_order: 1}]}
    ]

    for {reason, answer} <- cases do
      respond(ctx.repo, %{@history => answer, replay => %{"$raw" => "done abcdef123456\n"}})
      runner = start_supervised!({Runner, drive_opts(ctx)})
      assert view(runner, ctx).state == :held, reason
      refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "instruct.py outcome")), reason
      :ok = stop_supervised!(Runner)
    end

    assert event_entries(path, "recovery") == []
  end

  @tag timeout: 150_000
  test "completed resumes do not replay for a different stop, round, terminal or hold", ctx do
    {path, replay, approved} = completed_resume_fixture(ctx)
    [ticket] = read_answers(ctx.repo)["docket ls --json"]
    [stop, stop_done, resume, resume_done] = String.split(ticket["body"], "\n", trim: true)
    original_hold = read_answers(ctx.repo)["docket hold --list --json"]
    other_stop = "- 2026-12-21 user: [instruction 111111111111 stop round 1 terminal t9] stop"
    other_done = "- 2026-12-21 user: [instruction 111111111111 done] stop held"
    other_resume_done = String.replace(resume_done, "123456abcdef", "111111111111")
    other_wait = fn target -> put_in(original_hold, ["demo-1", "waits_on"], target) end

    cases = [
      {"previous stop", [other_stop, other_done, resume, other_resume_done, stop, stop_done],
       original_hold},
      {"wrong round",
       [String.replace(stop, "round 1", "round 2"), stop_done, resume, resume_done],
       original_hold},
      {"wrong terminal", [String.replace(stop, "t9", "t8"), stop_done, resume, resume_done],
       original_hold},
      {"newer stop", [stop, stop_done, resume, resume_done, other_stop], original_hold},
      {"unfinished stop", [stop, resume, resume_done], original_hold},
      {"another stop hold", [stop, stop_done, resume, resume_done],
       other_wait.("instruction:111111111111")},
      {"unrelated hold", [stop, stop_done, resume, resume_done], other_wait.("owner")}
    ]

    for {reason, notes, hold} <- cases do
      respond(ctx.repo, %{
        "docket ls --json" => [%{ticket | "body" => Enum.join(notes, "\n")}],
        "docket hold --list --json" => hold,
        replay => %{"$raw" => "done abcdef123456\n"}
      })

      runner = start_supervised!({Runner, drive_opts(ctx)})
      assert view(runner, ctx).state == :held, reason
      refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "instruct.py outcome")), reason
      :ok = stop_supervised!(Runner)
    end

    assert event_entries(path, "recovery") == []
    refute "docket release demo-1 --json" in calls(ctx.repo)
    refute approved in calls(ctx.repo)
  end

  test "ordinary instruction on a live build wins over Approve and reaches recovery once", ctx do
    {path, _, approved} = integration_fixture(ctx)
    recovery_fixture(ctx, path)
    id = "123456abcdef"
    instruction = %{id: id, ticket: "demo-1", kind: "ordinary"}
    pending(ctx, [instruction], %{})
    opts = drive_opts(ctx)
    runner = start_supervised!({Runner, opts})

    assert %{state: :held, cause: "missing-rule", return_to: :awaiting_approve} =
             view(runner, ctx)

    assert [%{"fact" => fact}] = hold_entries(path)
    assert fact =~ id
    packet = File.read!(Path.join(Path.dirname(path), "evidence/runner-recovery-1.md"))
    assert packet =~ id
    assert packet =~ "instruct.py outcome demo-1 #{id}"
    refute approved in calls(ctx.repo)
    :ok = stop_supervised!(Runner)

    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :held

    assert Enum.count(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker recovery ")) ==
             1

    assert length(hold_entries(path)) == 1
  end

  for phase <- [:designing, :trying] do
    @phase phase
    test "an instruction holds #{phase}, starts one recovery, and resumes there after restart",
         ctx do
      phase = @phase
      {path, dir} = visual_recovery_fixture(ctx, phase)
      opts = question_opts(ctx)
      runner = start_supervised!({Runner, opts})
      assert %{state: ^phase} = view(runner, ctx)

      id = "123456abcdef"
      pending(ctx, [%{id: id, ticket: "demo-1", kind: "ordinary"}], %{})

      assert %{state: :held, cause: "missing-rule", return_to: ^phase, local: false} =
               poll(runner)[ctx.repo].builds["demo-1"]

      recorded_phase = Atom.to_string(phase)
      assert [%{"state" => ^recorded_phase, "fact" => "instruction " <> _}] = hold_entries(path)
      packet = File.read!(Path.join(dir, "evidence/runner-recovery-1.md"))
      assert packet =~ ~s("return_to":"#{recorded_phase}")
      assert packet =~ "instruct.py outcome demo-1 #{id}"

      capture = make_held_capture(ctx, phase)
      Runner.wake(runner, "[demo-1 images] fresh scratch captures")
      assert %{state: :held, return_to: ^phase} = view(runner, ctx)
      :ok = stop_supervised!(Runner)
      runner = start_supervised!({Runner, opts})
      assert %{state: :held, cause: "missing-rule", return_to: ^phase} = view(runner, ctx)
      assert ["launch.py worker recovery " <> _] = visual_worker_calls(ctx.repo)
      if capture, do: File.rm!(capture)

      respond(ctx.repo, %{"go-state.py" => %{"pending_instructions" => []}})

      recovery_result(ctx, path, %{
        outcome: "resume",
        resume_at: recorded_phase,
        reason: "instruction settled",
        evidence: "scratch outcome"
      })

      assert %{state: ^phase} = poll(runner)[ctx.repo].builds["demo-1"]

      assert [%{"outcome" => "resume", "resume_at" => ^recorded_phase}] =
               event_entries(path, "recovery")

      :ok = stop_supervised!(Runner)
      assert %{state: ^phase} = view(start_supervised!({Runner, opts}), ctx)
      assert ["launch.py worker recovery " <> _] = visual_worker_calls(ctx.repo)
    end
  end

  test "owner stop during try-it records trying and starts no recovery worker", ctx do
    {path, _dir} = visual_recovery_fixture(ctx, :trying)
    id = "123456abcdef"
    stop = "instruct.py stop demo-1 #{id}"

    pending(ctx, [%{id: id, ticket: "demo-1", kind: "stop"}], %{
      stop => %{
        "$raw" => "done #{id}\n",
        "$merge_answers" => %{
          "docket hold --list --json" => %{
            "demo-1" => %{reason: "owner stop", waits_on: "instruction:#{id}", by: "t75"}
          }
        }
      }
    })

    opts = question_opts(ctx)
    runner = start_supervised!({Runner, opts})
    assert %{state: :held, cause: "owner", return_to: :trying} = view(runner, ctx)
    assert [%{"state" => "trying", "cause" => "owner"}] = hold_entries(path)
    :ok = stop_supervised!(Runner)

    assert %{state: :held, cause: "owner", return_to: :trying} =
             view(start_supervised!({Runner, opts}), ctx)

    assert Enum.count(calls(ctx.repo), &(&1 == stop)) == 1
    assert visual_worker_calls(ctx.repo) == []
  end

  defp visual_recovery_fixture(ctx, phase) do
    {path, head, dir} = design_fixture(ctx)
    recovery_fixture(ctx, path)

    if phase == :trying do
      File.write!(
        path,
        stage_line("design", "build") <>
          stage_line("build", "review") <>
          stage_line("review", "try-it", %{at: "2026-12-19T21:50:26Z"}),
        [:append]
      )

      row = %{
        kind: "agent",
        worker: "presenter",
        round: 1,
        head: head,
        terminal: "t10",
        at: "2026-12-19T21:50:26Z",
        inputs: ["try-it"]
      }

      File.write!(path, "- Runner: " <> JSON.encode!(row) <> "\n", [:append])
      worker = Path.join([ctx.root, "factory", "workers", "presenter", "worker.md"])
      File.mkdir_p!(Path.dirname(worker))
      File.write!(worker, "---\nx-house:\n  timeoutSeconds: 1800\n---\n")

      respond(ctx.repo, %{
        "hc get t10 --json" => %{address: "t10", state: "live", status: %{state: "working"}}
      })
    end

    {path, dir}
  end

  defp make_held_capture(_ctx, :trying), do: nil

  defp make_held_capture(ctx, :designing) do
    path = Path.join(ctx.repo, ".pi/design/demo-1/blue/layout.png")
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, "scratch capture")
    doc(ctx.repo, "demo-1", "evidence/design-pack.md", "Blue layout\n")
    doc(ctx.repo, "demo-1", "report.md", "Mockup report while held\n")
    path
  end

  defp visual_worker_calls(repo),
    do: Enum.filter(calls(repo), &String.starts_with?(&1, "launch.py worker "))

  defp assert_one_recovery(repo) do
    assert ["launch.py worker recovery " <> _] =
             Enum.filter(
               visual_worker_calls(repo),
               &String.starts_with?(&1, "launch.py worker recovery ")
             )
  end

  test "ordinary instruction on an owner hold stays pending across restart without starting recovery",
       ctx do
    {path, _, approved} = integration_fixture(ctx)
    recovery_fixture(ctx, path)

    respond(ctx.repo, %{
      "docket hold --list --json" => %{
        "demo-1" => %{reason: "owner asked to wait", waits_on: "owner", by: "t6"}
      }
    })

    opts = drive_opts(ctx)
    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :held
    id = "123456abcdef"
    instruction = %{"id" => id, "ticket" => "demo-1", "kind" => "ordinary"}
    pending(ctx, [instruction], %{})
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :held

    assert Enum.count(drain_lines(), fn {:line, line} ->
             String.contains?(line, "instruction #{id} pending")
           end) == 1

    _ = poll(runner)
    refute_received {:line, _}
    :ok = stop_supervised!(Runner)

    runner = start_supervised!({Runner, opts})
    assert view(runner, ctx).state == :held
    assert length(hold_entries(path)) == 1
    assert read_answers(ctx.repo)["go-state.py"]["body"]["pending_instructions"] == [instruction]
    refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker recovery "))
    refute approved in calls(ctx.repo)
  end

  test "a pending instruction defers Go pickup before there is a loop", ctx do
    mode(ctx.repo, "drive")
    select(ctx.repo, "demo-1")
    id = "123456abcdef"
    prepare = "launch.py prepare demo-1 --name demo-1-build --branch feat/demo-1"
    dir = Path.join([ctx.repo, "builds", "demo-1"])
    path = Path.join(dir, "loop.md")
    File.mkdir_p!(dir)

    briefer =
      "launch.py worker briefer demo-1 --round 1 --packet #{dir}/evidence/runner-briefer-1.md"

    prepared =
      "- Base SHA: #{@head}\n" <> stage_line("start", "select") <> stage_line("select", "prepare")

    pending(ctx, [%{id: id, ticket: "demo-1", kind: "ordinary"}], %{
      prepare => %{"$write" => [path, prepared], "body" => dir},
      briefer => worker_reply("briefer", 1, "t70")
    })

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :waiting
    refute prepare in calls(ctx.repo)
    refute File.exists?(path)
    assert_receive {:line, line}
    assert line =~ "demo-1 instruction #{id} pending: Go pickup deferred"
    _ = poll(runner)
    refute_received {:line, _}

    refute Enum.any?(
             calls(ctx.repo),
             &String.starts_with?(&1, ["docket hold demo-1", "instruct.py "])
           )

    respond(ctx.repo, %{"go-state.py" => %{"pending_instructions" => []}})
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :briefing
    assert prepare in calls(ctx.repo)
    assert briefer in calls(ctx.repo)
  end

  @abandon_id "demo-q-0123456789abcdef"
  @abandon_reason "Owner dropped this scratch build"
  @abandon_acceptance "accepted 2026-12-21T10:00:00Z"
  @abandon_retire "closeout.py retire demo-1 --keep Owner dropped this scratch build --abandon"
  @abandon_outcome "instruct.py abandon-outcome demo-1 demo-q-0123456789abcdef --acceptance accepted 2026-12-21T10:00:00Z --detail retired by closeout.py retire --keep --abandon; worktree, branch and terminal gone"
  @abandon_list "docket instruction list demo-1 --json"

  defp abandon_fixture(ctx) do
    path = closed_pull_fixture(ctx)
    brief = Path.join(Path.dirname(path), "brief.md")
    tree = Path.join(ctx.root, "demo-1-worktree")

    fields =
      "- Brief: #{brief}\n- Terminal: t9\n- Worktree: #{tree}\n- Branch: feat/demo-1-retired\n"

    File.write!(path, fields, [:append])

    row = %{
      "id" => @abandon_id,
      "kind" => "abandon",
      "ticket" => "demo-1",
      "state" => "pending",
      "reason" => @abandon_reason,
      "acceptance" => @abandon_acceptance,
      "build" => %{"brief" => brief, "terminal" => "t9"}
    }

    respond(ctx.repo, %{
      "$stage_fixture" => true,
      "docket branch --json" => %{work_branch: "main", default_branch: "main"},
      "hc ls --all --json" => terminals([]),
      @abandon_retire => %{"$raw" => "remove_branch demo-1: ok\n"}
    })

    {path, row, tree}
  end

  defp offer_abandon(ctx, rows, listed) do
    go = Map.put(read_answers(ctx.repo)["go-state.py"], "pending_abandons", rows)
    respond(ctx.repo, %{"go-state.py" => go, @abandon_list => listed})
  end

  defp abandon_handled(ctx, row) do
    handled = %{row | "state" => "handled"}
    go = Map.delete(read_answers(ctx.repo)["go-state.py"], "pending_abandons")

    respond(ctx.repo, %{
      @abandon_outcome => %{
        "$raw" => JSON.encode!(handled),
        "$merge_answers" => %{@abandon_list => [handled], "go-state.py" => go}
      }
    })
  end

  defp abandon_calls(ctx) do
    Enum.filter(
      calls(ctx.repo),
      &String.starts_with?(&1, [
        "loop_record.py stage demo-1 --to end",
        "closeout.py retire",
        "instruct.py abandon-outcome"
      ])
    )
  end

  defp retire_receipts(path) do
    for "- Runner: " <> json <- path |> File.read!() |> String.split("\n"),
        %{"worker" => "retire-keep", "outcome" => outcome} <- [JSON.decode!(json)],
        do: outcome
  end

  @tag timeout: 150_000
  test "an accepted abandonment of the current build ends, retires and is recorded once", ctx do
    {path, row, _tree} = abandon_fixture(ctx)
    offer_abandon(ctx, [row], [row])
    abandon_handled(ctx, row)

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :abandoned
    _ = poll(runner)

    assert [end_call, @abandon_retire, @abandon_outcome] = abandon_calls(ctx)
    assert end_call =~ "--reason owner abandoned"
    assert end_call =~ @abandon_id
    assert retire_receipts(path) == ["attempted", "retired", "handled"]

    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :abandoned
    _ = poll(runner)
    assert length(abandon_calls(ctx)) == 3
    # Row 34 creates no ask or hold.
    assert hold_entries(path) == []
  end

  @tag timeout: 150_000
  test "the abandonment outcome waits until retirement is verified", ctx do
    {path, row, tree} = abandon_fixture(ctx)
    offer_abandon(ctx, [row], [row])
    abandon_handled(ctx, row)
    # The retire command reports success but the worktree is still there.
    File.mkdir_p!(tree)

    runner = start_supervised!({Runner, drive_opts(ctx)})
    _ = view(runner, ctx)
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :abandoned
    assert [_, @abandon_retire] = abandon_calls(ctx)
    assert retire_receipts(path) == ["attempted", "retired"]

    :ok = stop_supervised!(Runner)
    File.rmdir!(tree)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :abandoned
    _ = poll(runner)
    assert [_, @abandon_retire, @abandon_outcome] = abandon_calls(ctx)
    assert retire_receipts(path) == ["attempted", "retired", "handled"]
  end

  @tag timeout: 150_000
  test "an outcome docket does not list as handled is not receipted", ctx do
    {path, row, _tree} = abandon_fixture(ctx)
    offer_abandon(ctx, [row], [row])
    # The script exits 0, but docket still lists the abandonment as pending.
    respond(ctx.repo, %{@abandon_outcome => %{"$raw" => JSON.encode!(row)}})

    runner = start_supervised!({Runner, drive_opts(ctx)})
    _ = view(runner, ctx)
    assert poll(runner)[ctx.repo].builds["demo-1"].state == :abandoned
    assert retire_receipts(path) == ["attempted", "retired"]
    assert Enum.count(abandon_calls(ctx), &(&1 == @abandon_retire)) == 1
  end

  @tag timeout: 150_000
  test "abandon retirement resumes after the recorded end, once", ctx do
    {path, row, _tree} = abandon_fixture(ctx)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :held

    [{_, repo, _, _}] =
      runner |> Runner.child(DynamicSupervisor) |> DynamicSupervisor.which_children()

    [{_, build, _, _}] =
      repo |> Runner.child(DynamicSupervisor) |> DynamicSupervisor.which_children()

    _ = poll(runner)

    assert {:error, :owner_abandonment_unverified} =
             Runner.Build.step(build, :abandoned, %{abandon: row, evidence: "scratch owner fact"})

    assert abandon_calls(ctx) == []
    :ok = stop_supervised!(Runner)

    # Simulate power loss after a successful row 34 end write, before retire.
    evidence = JSON.encode!(%{"owner_abandonment" => row})
    File.write!(path, stage_line("merge-approval", "end", evidence, "owner abandoned"), [:append])
    respond(ctx.repo, %{@abandon_list => [row]})
    abandon_handled(ctx, row)

    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :abandoned
    _ = poll(runner)
    assert abandon_calls(ctx) == [@abandon_retire, @abandon_outcome]
    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :abandoned
    _ = poll(runner)
    assert abandon_calls(ctx) == [@abandon_retire, @abandon_outcome]
    assert length(hold_entries(path)) == 1
  end

  @tag timeout: 300_000
  test "an abandonment that is not pending for this build does nothing", ctx do
    {_path, row, _tree} = abandon_fixture(ctx)
    build = row["build"]

    cases = [
      {"earlier brief", [%{row | "build" => %{build | "brief" => build["brief"] <> ".old"}}],
       :same},
      {"earlier terminal", [%{row | "build" => %{build | "terminal" => "t8"}}], :same},
      {"already handled", [%{row | "state" => "handled"}], :same},
      {"stale", [%{row | "state" => "stale"}], :same},
      {"not an abandonment", [%{row | "kind" => "ordinary"}], :same},
      {"no acceptance", [Map.delete(row, "acceptance")], :same},
      {"blank reason", [%{row | "reason" => " "}], :same},
      {"two for one ticket", [row, %{row | "id" => "demo-q-fedcba9876543210"}], :same},
      {"another ticket's record", [%{row | "ticket" => "demo-2"}], :same},
      {"acceptance changed before acting", [row], [%{row | "acceptance" => "accepted later"}]},
      {"handled before acting", [row], [%{row | "state" => "handled"}]},
      {"gone before acting", [row], []},
      {"list unreadable before acting", [row], %{"$exit" => 1, "body" => []}}
    ]

    for {reason, offered, listed} <- cases do
      offer_abandon(ctx, offered, if(listed == :same, do: offered, else: listed))
      runner = start_supervised!({Runner, drive_opts(ctx)})
      assert view(runner, ctx).state == :held, reason
      assert poll(runner)[ctx.repo].builds["demo-1"].state == :held, reason
      assert abandon_calls(ctx) == [], reason
      :ok = stop_supervised!(Runner)
    end

    # A list go-state.py cannot vouch for leaves the whole repo unobserved.
    go = Map.put(read_answers(ctx.repo)["go-state.py"], "pending_abandons", "unknown")
    respond(ctx.repo, %{"go-state.py" => go})
    _ = start_supervised!({Runner, drive_opts(ctx)})
    assert abandon_calls(ctx) == []
  end

  test "recovery cannot abandon on free-text evidence", ctx do
    path = closed_pull_fixture(ctx)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :held
    _ = drain_lines()

    recovery_result(ctx, path, %{
      outcome: "abandon",
      reason: "stop",
      evidence: "the owner said so"
    })

    assert poll(runner)[ctx.repo].builds["demo-1"].state == :held
    assert_receive {:line, line}
    assert line =~ "abandon lacks recorded owner authorization"

    refute Enum.any?(
             calls(ctx.repo),
             &String.starts_with?(&1, "loop_record.py stage demo-1 --to end")
           )
  end

  for {cause, stage, interrupted} <- [
        {"timeout", "build", "building"},
        {"agent-failed", "build", "building"},
        {"launch-failed", "prepare", "briefing"},
        {"usage-limit", "prepare", "briefing"},
        {"result-unknown", "integrate", "merging"},
        {"install-failed", "merge-approval", "merging"}
      ] do
    @tag cause: cause, stage: stage, interrupted: interrupted
    test "#{cause} is recorded and starts a fresh recovery worker", ctx do
      path = fault_fixture(ctx)

      opts =
        drive_opts(ctx)
        |> with_stub_merge(ctx.root)
        |> Keyword.put(:clock, fn -> ~U[2026-12-20 12:00:00Z] end)

      runner = start_supervised!({Runner, opts})
      if ctx.cause == "install-failed", do: poll(runner)
      assert %{state: :held, cause: cause, return_to: phase} = view(runner, ctx)
      assert cause == ctx.cause
      assert Atom.to_string(phase) == ctx.interrupted
      assert [%{"cause" => ^cause, "state" => interrupted}] = hold_entries(path)
      assert interrupted == ctx.interrupted

      assert read_answers(ctx.repo)["docket hold --list --json"]["demo-1"]["reason"] =~
               "#{cause}:"

      assert Enum.count(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker recovery ")) ==
               1
    end
  end

  for action <- [:approved, :guarded_merge, :publish, :skip_publish, :restart_integrate] do
    @tag interrupted_action: action
    test "interrupted #{action} holds and does not replay after recovery or restart", ctx do
      {path, command, target, attempts} = interrupted_fixture(ctx, ctx.interrupted_action)
      opts = drive_opts(ctx) |> with_stub_merge(ctx.root)
      runner = start_supervised!({Runner, opts})
      assert %{state: :held, cause: "result-unknown", return_to: ^target} = view(runner, ctx)
      assert [%{"cause" => "result-unknown"}] = hold_entries(path)
      :ok = stop_supervised!(Runner)
      runner = start_supervised!({Runner, opts})
      assert %{state: :held, return_to: ^target} = view(runner, ctx)

      recovery_result(ctx, path, %{
        outcome: "resume",
        resume_at: Atom.to_string(target),
        reason: "looked up the command",
        evidence: "no retry without a new fact"
      })

      assert poll(runner)[ctx.repo].builds["demo-1"].state == target
      _ = poll(runner)
      :ok = stop_supervised!(Runner)
      runner = start_supervised!({Runner, opts})
      assert view(runner, ctx).state == target
      assert Enum.count(calls(ctx.repo), &(&1 == command)) == attempts
      assert length(hold_entries(path)) == 1
      assert length(event_entries(path, "recovery")) == 1
    end
  end

  defp interrupted_fixture(ctx, action) when action in [:publish, :skip_publish] do
    stage = if action == :skip_publish, do: "build", else: "publish"

    {path, command} =
      publish_fixture(
        ctx,
        failed_reply(1, "failed at push feat/demo-1: connection lost\n"),
        stage
      )

    if action == :skip_publish do
      respond(ctx.repo, %{
        "docket repo review-routing --json" => %{needs_review: false},
        "docket show demo-1 --json" => %{id: "demo-1", visual: "no"}
      })
    end

    recovery_fixture(ctx, path)
    {path, command, :publishing, 1}
  end

  defp interrupted_fixture(ctx, action) do
    {path, merge, approved} = integration_fixture(ctx)
    recovery_fixture(ctx, path)

    case action do
      :approved ->
        respond(ctx.repo, %{approved => failed_reply(137, "interrupted\n")})
        {path, approved, :merging, 1}

      :guarded_merge ->
        respond(ctx.repo, %{merge => failed_reply(137, "interrupted\n")})
        {path, merge, :merging, 1}

      :restart_integrate ->
        File.write!(path, stage_line("merge-approval", "integrate"), [:append])
        {path, approved, :merging, 0}
    end
  end

  test "held build ignores unrelated facts while the other build advances", ctx do
    path = closed_pull_fixture(ctx)
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :held

    [{_, repo, _, _}] =
      runner |> Runner.child(DynamicSupervisor) |> DynamicSupervisor.which_children()

    [{_, build, _, _}] =
      repo |> Runner.child(DynamicSupervisor) |> DynamicSupervisor.which_children()

    _ = poll(runner)

    for event <- [:reported, :approved, :go_ready, :answered, :question] do
      assert {:error, :held} = Runner.Build.step(build, event, %{})
    end

    head = scratch_head_from_loop(path)
    assert {_, 0} = System.cmd("git", ["branch", "feat/demo-2", head], cd: ctx.repo)
    other = loop(ctx.repo, "demo-2", "build", "terminal t17")
    File.write!(other, "- Base SHA: #{head}\n- Branch: feat/demo-2\n", [:append])
    doc(ctx.repo, "demo-2", "report.md", "Second build's report\n")

    reviewer =
      "launch.py worker reviewer demo-2 --round 1 --packet #{Path.dirname(other)}/evidence/runner-reviewer-1.md"

    respond(ctx.repo, %{
      "docket question ls --json" => [%{ticket: "demo-1", id: "unrelated", status: "answered"}],
      "launch.py review-start demo-2" => append_reply(other, stage_line("build", "review")),
      reviewer => worker_reply("reviewer", 1, "t81")
    })

    builds = poll(runner)[ctx.repo].builds
    assert builds["demo-1"].state == :held
    assert builds["demo-2"].state == :reviewing
    assert reviewer in calls(ctx.repo)
    assert length(hold_entries(path)) == 1

    assert Enum.count(calls(ctx.repo), &String.starts_with?(&1, "launch.py worker recovery ")) ==
             1
  end

  defp fault_fixture(%{cause: "install-failed"} = ctx) do
    {path, merge, _} = integration_fixture(ctx)
    recovery_fixture(ctx, path)
    File.cp!(@fixture, Path.join(ctx.opts[:dispatch], "sync-main.py"))

    respond(ctx.repo, %{
      merge => %{"$raw" => "merged\n"},
      "sync-main.py ." => %{"$raw" => "synced\n"},
      "closeout.py install demo-1" => failed_reply(1, "installer refused\n")
    })

    path
  end

  defp fault_fixture(ctx) do
    mode(ctx.repo, "drive")
    path = loop(ctx.repo, "demo-1", ctx.stage, "head #{@head}")
    File.write!(path, "- Base SHA: #{@head}\n- Terminal: t9\n", [:append])
    recovery_fixture(ctx, path)

    case ctx.cause do
      "timeout" ->
        respond(ctx.repo, %{
          "hc get t9 --json" => %{address: "t9", state: "live", status: %{state: "working"}}
        })

      "agent-failed" ->
        respond(ctx.repo, %{"hc get t9 --json" => %{address: "t9", state: "finished"}})

      "launch-failed" ->
        File.write!(path, "- Launch: attempted\n", [:append])

      "usage-limit" ->
        File.write!(
          path,
          "- Check launch: usage limit on provider/model at startup (t9): quota\n- Launch: attempted\n",
          [:append]
        )

      _ ->
        :ok
    end

    path
  end

  defp pending(ctx, instructions, responses) do
    go = Map.put(read_answers(ctx.repo)["go-state.py"], "pending_instructions", instructions)
    # go-state exits 4 for an empty board even when owner instructions are pending.
    respond(ctx.repo, Map.put(responses, "go-state.py", %{"$exit" => 4, "body" => go}))
  end

  defp recovery_result(ctx, path, result) do
    result_path = Path.join(Path.dirname(path), "evidence/runner-recovery-1-result.md")
    File.write!(result_path, JSON.encode!(result))
    File.cp!(@fixture, Path.join(ctx.opts[:dispatch], "validate_result.py"))

    respond(ctx.repo, %{
      "validate_result.py recovery #{result_path}" => result,
      "hc get t80 --json" => %{address: "t80", state: "live", status: %{state: "done"}, turn: 1}
    })
  end

  defp closed_pull_fixture(ctx) do
    {path, _, _} = integration_fixture(ctx)
    head = scratch_head_from_loop(path)
    recovery_fixture(ctx, path)

    respond(ctx.repo, %{
      "docket pull show #{@pull} --json" => %{pull_answer() | head: head, reason: "closed"}
    })

    path
  end

  defp scratch_head_from_loop(path) do
    [_, head] = Regex.run(~r/^- Base SHA: (\w+)$/m, File.read!(path))
    head
  end

  defp completed_resume_fixture(ctx) do
    {path, _, approved} = integration_fixture(ctx)
    recovery_fixture(ctx, path)

    hold = %{
      kind: "event",
      event: "hold",
      cause: "owner",
      state: "awaiting_approve",
      fact: "stop instruction 123456abcdef",
      reason: "Owner stop instruction 123456abcdef"
    }

    fields = "- Fix rounds: 0\n- Terminal: t9\n"
    File.write!(path, fields <> "- Stage log: " <> JSON.encode!(hold) <> "\n", [:append])

    notes = """
    - 2026-12-21 user: [instruction 123456abcdef stop round 1 terminal t9] stop
    - 2026-12-21 user: [instruction 123456abcdef done] stop held
    - 2026-12-21 user: [instruction abcdef123456] resume demo-1
    - 2026-12-21 user: [instruction abcdef123456 done] verified stop 123456abcdef
    """

    ticket = %{id: "demo-1", status: "in_progress", body: notes}
    docket_hold = %{reason: "Owner stop", waits_on: "instruction:123456abcdef"}
    replay = "instruct.py outcome demo-1 abcdef123456 done --evidence verified stop 123456abcdef"

    respond(ctx.repo, %{
      "docket ls --json" => [ticket],
      "docket hold --list --json" => %{"demo-1" => docket_hold}
    })

    {path, replay, approved}
  end

  defp recovery_fixture(ctx, path) do
    dir = Path.dirname(path)
    worker = Path.join(ctx.root, "factory/workers/recovery/worker.md")
    File.mkdir_p!(Path.dirname(worker))
    File.write!(worker, "---\nx-house:\n  timeoutSeconds: 1800\n---\n")

    respond(ctx.repo, %{
      "$hold_fixture" => true,
      "launch.py worker recovery demo-1 --round 1 --packet #{dir}/evidence/runner-recovery-1.md" =>
        worker_reply("recovery", 1, "t80"),
      "hc get t80 --json" => %{address: "t80", state: "live", status: %{state: "working"}}
    })
  end

  defp hold_entries(path), do: event_entries(path, "hold")

  defp event_entries(path, event) do
    for "- Stage log: " <> json <- path |> File.read!() |> String.split("\n"),
        entry = JSON.decode!(json),
        entry["event"] == event,
        do: entry
  end

  defp drain_lines(acc \\ []) do
    receive do
      {:line, _} = line -> drain_lines([line | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  defp publish_fixture(ctx, reply, stage \\ "publish") do
    mode(ctx.repo, "drive")
    head = scratch_head(ctx.repo)
    path = loop(ctx.repo, "demo-1", stage, "head #{head}")

    File.write!(
      path,
      "- Branch: feat/demo-1\n- Base SHA: #{head}\n- Brief: builds/demo-1/brief.md\n",
      [:append]
    )

    receipt = %{
      kind: "agent",
      at: DateTime.utc_now(),
      worker: "writer",
      head: head,
      round: 1,
      terminal: "t9",
      inputs: ["publish"]
    }

    File.write!(path, "- Runner: " <> JSON.encode!(receipt) <> "\n", [:append])
    doc(ctx.repo, "demo-1", "brief.md", "## Done when\nGate: `mix precommit`\n")

    doc(
      ctx.repo,
      "demo-1",
      "evidence/runner-writer-1-result.md",
      "Title: Demo\n\n## Summary\nDemo\n"
    )

    command = "closeout.py publish demo-1 --title Demo --gate mix precommit"

    respond(ctx.repo, %{
      command => reply,
      "hc get t9 --json" => %{address: "t9", state: "finished", exit_code: 0}
    })

    {path, command}
  end

  defp integration_fixture(ctx) do
    mode(ctx.repo, "drive")
    head = scratch_head(ctx.repo)
    path = loop(ctx.repo, "demo-1", "merge-approval", "#{@pull} at #{head}")

    File.write!(
      path,
      "- Branch: feat/demo-1\n- Base SHA: #{head}\n- Brief: builds/demo-1/brief.md\n",
      [:append]
    )

    doc(ctx.repo, "demo-1", "brief.md", "## Done when\nGate: `mix precommit`\n")
    approved = "closeout.py approved demo-1"
    merge = "gh pr merge 12 --merge --repo example/scratch --match-head-commit #{head}"

    respond(ctx.repo, %{
      "docket pull show #{@pull} --json" => %{approved_answer() | head: head},
      approved => %{
        "$raw" => "approved #{@pull}\n#{merge}\n",
        "$append" => [path, stage_line("merge-approval", "integrate")]
      }
    })

    {path, merge, approved}
  end

  defp approved_answer,
    do: %{
      pull_answer()
      | approved: true,
        approved_at: "2026-12-19T21:53:00Z",
        reason: "owner_approved"
    }

  defp failed_reply(status, stderr), do: %{"$raw" => "", "$stderr" => stderr, "$exit" => status}

  defp assert_ignored(runner, message, ticket, reason) do
    Runner.wake(runner, message)
    _ = Runner.snapshot(runner)
    assert [{:line, line}] = drain_lines()
    assert String.ends_with?(line, " #{ticket} QUESTION ignored: #{reason}")
  end

  defp refute_answerer(repo) do
    refute Enum.any?(calls(repo), &String.starts_with?(&1, "launch.py worker answerer"))
    refute File.exists?(Path.join(repo, "builds/demo-1/evidence/runner-answerer-1.json"))
  end

  defp change_during_question_read(repo, :mode) do
    yaml = Path.join([repo, ".factory", "imports", "house.yaml"])

    respond(repo, %{
      "docket question ls --json" => %{
        "$write" => [yaml, "x-house:\n  runner: watch\n"],
        "body" => []
      }
    })
  end

  defp change_during_question_read(repo, change) do
    route = if change == :park, do: %{source: "parked"}, else: %{source: "label", address: "t99"}

    respond(repo, %{
      "docket question ls --json" => %{
        "$merge_answers" => %{"docket coordinator --json" => %{repo => route}},
        "$raw" => "[]"
      }
    })
  end

  defp ask_parser(ctx) do
    runner = start_supervised!({Runner, question_opts(ctx)})
    Runner.wake(runner, "[demo-1 question] Which parser?")
    assert %{state: :asked} = view(runner, ctx)
    runner
  end

  defp question_record(ctx) do
    assert {:ok, record} = Runner.Records.read(question_opts(ctx), ctx.repo, :driving)["demo-1"]
    record
  end

  defp restart_question(ctx) do
    :ok = stop_supervised!(Runner)
    runner = start_supervised!({Runner, question_opts(ctx)})
    {runner, view(runner, ctx)}
  end

  defp append_receipt(path, fields) do
    entry = Map.put(fields, :at, "2026-12-19T21:51:01Z")
    File.write!(path, "- Runner: " <> JSON.encode!(entry) <> "\n", [:append])
  end

  defp rewrite_packet(path, change) do
    File.write!(path, path |> File.read!() |> JSON.decode!() |> change.() |> JSON.encode!())
  end

  defp cited_answer,
    do: %{outcome: "answered", answer: "Use the parser.", citation: "brief.md#parser"}

  defp owner_ask do
    %{
      id: @owner_question,
      kind: "text",
      ticket: "demo-1",
      status: "open",
      answer: nil,
      asked_by: %{address: "t91"}
    }
  end

  defp relay_calls(repo) do
    Enum.filter(
      calls(repo),
      &String.starts_with?(&1, ["hc send ", "loop_record.py runner demo-1 relay_"])
    )
  end

  defp finish_answerer(ctx, result, extra \\ %{}) do
    bytes = if is_binary(result), do: result, else: JSON.encode!(result)
    name = "evidence/runner-answerer-1-result.md"
    doc(ctx.repo, "demo-1", name, bytes)
    path = Path.join([ctx.repo, "builds/demo-1", name])
    File.cp!(@fixture, Path.join(ctx.opts[:dispatch], "validate_result.py"))

    respond(
      ctx.repo,
      Map.merge(
        %{
          "hc get t91 --json" => answerer_terminal("finished"),
          "validate_result.py answerer #{path}" => %{"$raw" => bytes}
        },
        extra
      )
    )

    path
  end

  defp question_opts(ctx) do
    Keyword.put(drive_opts(ctx), :clock, fn -> ~U[2026-12-19 21:51:00Z] end)
  end

  defp question_fixture(ctx, stage) do
    mode(ctx.repo, "drive")
    path = loop(ctx.repo, "demo-1", stage, "terminal t9")
    doc(ctx.repo, "demo-1", "brief.md", "See `docs/specs/demo.md`.")
    brief = Path.join(Path.dirname(path), "brief.md")
    ticket = Path.join(ctx.repo, "tickets/demo-1.md")
    spec = Path.join(ctx.root, "docs/specs/demo.md")

    for file <- [ticket, spec] do
      File.mkdir_p!(Path.dirname(file))
      File.write!(file, "Use the existing parser.\n")
    end

    File.write!(
      path,
      "- Brief: #{brief}\n- Base SHA: #{@head}\n- Terminal: t9\n- Coordinator: t75\n- Worktree: #{ctx.repo}\n",
      [:append]
    )

    packet = Path.join(Path.dirname(path), "evidence/runner-answerer-1.json")
    working = question_terminal(ctx.repo)

    respond(ctx.repo, %{
      "hc get t9 --json" => working,
      "hc get t91 --json" => answerer_terminal("live"),
      "launch.py worker answerer demo-1 --round 1 --packet #{packet}" =>
        worker_reply("answerer", 1, "t91")
    })

    worker = Path.join(ctx.root, "factory/workers/answerer/worker.md")
    File.mkdir_p!(Path.dirname(worker))
    File.write!(worker, "---\nx-house:\n  timeoutSeconds: 900\n---\n")

    %{path: path, packet: packet, brief: brief, ticket: ticket, spec: spec}
  end

  defp answerer_terminal(state, round \\ "1") do
    %{
      address: "t91",
      state: state,
      status: %{state: "working"},
      turn: 1,
      labels: %{"ticket" => "demo-1", "runner.worker" => "answerer", "runner.round" => round}
    }
  end

  defp question_terminal(repo) do
    %{
      address: "t9",
      state: "live",
      status: %{state: "working"},
      turn: 1,
      cwd: repo,
      pid: 1009,
      created_ms: 1234,
      labels: %{ticket: "demo-1"}
    }
  end

  defp research_fixture(ctx, status, questions, labels \\ ["wayfinder:research"]) do
    mode(ctx.repo, "drive")
    path = loop(ctx.repo, "demo-1", "review", "research report")
    File.write!(path, "- Tickets: demo-1\n", [:append])
    shown = %{id: "demo-1", status: status, labels: labels}

    respond(ctx.repo, %{
      "docket ls --json" => [shown],
      "docket show demo-1 --json" => shown,
      "docket question ls --json" => questions,
      "hc ls --json --label ticket=demo-1 --label runner.worker=reviewer" => terminals([])
    })

    path
  end

  defp research_revision_fixture(ctx, blocker \\ nil) do
    send_back = research_review("answered", "send_back")

    questions =
      case blocker do
        :accept ->
          [research_review("answered", "accept")]

        :open ->
          [research_review("open", nil)]

        :later_accept ->
          [
            send_back,
            %{
              research_review("answered", "accept")
              | id: "demo-q-fedcba9876543210",
                created: "2026-12-19T23:00:00Z"
            }
          ]

        _ ->
          [send_back]
      end

    labels = if blocker == :code, do: [], else: ["wayfinder:research"]
    path = research_fixture(ctx, "in_progress", questions, labels)
    head = scratch_head(ctx.repo)
    if blocker == :branch, do: System.cmd("git", ["branch", "feat/research"], cd: ctx.repo)
    tree = Path.join(ctx.root, "retired-worktree")
    if blocker == :worktree, do: File.mkdir!(tree)
    if blocker == :dangling_worktree, do: File.ln_s!(tree <> "-missing", tree)
    dir = Path.dirname(path)
    old_brief = Path.join(dir, "brief")
    brief = old_brief <> "-r2.md"
    File.write!(brief, "<<FILL: Goal>>\n")

    File.write!(
      path,
      "- Build name: demo-1-research\n- Branch: feat/research\n- Worktree: #{tree}\n- Terminal: t1\n- Brief: #{old_brief}.md\n- Base SHA: #{head}\n",
      [:append]
    )

    if blocker == :unconfirmed_restart do
      File.write!(
        path,
        "- Restart: 2026-12-19T21:50:00Z previous terminal t1, reason terminal gone\n",
        [:append]
      )
    end

    old_briefer = %{
      kind: "agent",
      worker: "briefer",
      round: 1,
      terminal: "t1",
      inputs: [old_brief <> ".md"]
    }

    File.write!(path, "- Runner: #{JSON.encode!(old_briefer)}\n", [:append])

    all =
      case blocker do
        :unknown -> %{"$exit" => 2, "body" => []}
        :terminal -> terminals([%{address: "t1", state: "finished"}])
        _ -> terminals([])
      end

    respond(ctx.repo, %{
      "docket branch --json" => %{work_branch: "main", default_branch: "main"},
      "docket show demo-1 --json" => %{
        id: "demo-1",
        status: "in_progress",
        labels: labels,
        visual: "no"
      },
      "hc ls --all --json" => all,
      "hc get t91 --json" => %{address: "t91", state: "live", status: %{state: "working"}},
      "$hold_fixture" => true
    })

    prepared =
      "- Brief: #{brief}\n" <>
        stage_line(
          "review",
          "prepare",
          @research_evidence,
          @research_send_back
        )

    worker =
      "launch.py worker briefer demo-1 --round 2 --packet #{dir}/evidence/runner-briefer-2.md"

    {path, worker, old_brief, prepared}
  end

  defp research_launches(repo) do
    Enum.filter(
      calls(repo),
      &String.starts_with?(&1, ["launch.py prepare ", "launch.py worker briefer "])
    )
  end

  defp strip_research_hold(repo, path) do
    before =
      path
      |> File.read!()
      |> String.split("\n")
      |> Enum.take_while(fn line ->
        not String.starts_with?(line, "- Stage log: ") or
          not String.contains?(line, ~s|"event": "hold"|)
      end)

    File.write!(path, Enum.join(before, "\n") <> "\n")
    _ = File.rm(Path.join(Path.dirname(path), "evidence/runner-recovery-1.md"))
    respond(repo, %{"docket hold --list --json" => %{}})
  end

  defp research_review(status, decision) do
    %{
      id: @research_accept,
      ticket: "demo-1",
      kind: "review",
      created: "2026-12-19T21:52:00.123456789Z",
      status: status,
      answer: if(decision, do: %{review: %{decision: decision, comments: []}})
    }
  end

  defp assert_research_waits(ctx) do
    runner = start_supervised!({Runner, drive_opts(ctx)})
    assert view(runner, ctx).state == :reviewing
    refute Enum.any?(calls(ctx.repo), &String.starts_with?(&1, "closeout.py "))
  end

  defp review_fixture(ctx, verdict, round \\ 1) do
    mode(ctx.repo, "drive")
    head = scratch_head(ctx.repo)
    path = loop(ctx.repo, "demo-1", "review", "head #{head}")
    File.write!(path, "- Branch: feat/demo-1\n- Base SHA: #{head}\n", [:append])
    meta = %{worker: "reviewer", model: "provider/model", harness: "pi", terminal: "t9"}

    receipt =
      Map.merge(meta, %{
        kind: "agent",
        at: DateTime.utc_now(),
        head: head,
        round: round,
        inputs: []
      })

    File.write!(path, "- Runner: " <> JSON.encode!(receipt) <> "\n", [:append])
    file = if round == 1, do: "review.md", else: "review-r#{round}.md"
    doc(ctx.repo, "demo-1", file, "Recorded verdict\n")
    File.mkdir_p!(Path.join(Path.dirname(path), "evidence"))
    File.cp!(@fixture, Path.join(ctx.opts[:dispatch], "validate_result.py"))
    respond(ctx.repo, %{"hc get t9 --json" => %{address: "t9", state: "finished", exit_code: 0}})

    {path, head,
     %{ticket: "demo-1", verdict: verdict, round: round, base: head, head: head, reviewer: meta}}
  end

  defp review_text(head, fields) do
    """
    ---
    verdict: pass
    ticket: #{fields[:ticket]}
    round: #{fields[:round]}
    base: #{fields[:base]}
    head: #{head}
    reviewer:
      worker: reviewer
      harness: pi
      model: provider/model
      terminal: #{fields[:terminal]}
    ---
    """
  end

  defp finding,
    do: %{severity: "important", axis: "spec", where: "demo", what: "missing", fix: "add it"}

  defp review_start(dir, round),
    do:
      "launch.py worker reviewer demo-1 --round #{round} --packet #{dir}/evidence/runner-reviewer-#{round}.md"

  defp worker_reply(worker, round, address),
    do: %{
      worker: worker,
      round: round,
      address: address,
      harness: "pi",
      model: "provider/model",
      timeout_seconds: 1800
    }

  defp stage_line(from, to, extra \\ %{}, reason \\ nil)

  defp stage_line(from, to, evidence, reason) when is_binary(evidence),
    do: stage_line(from, to, %{evidence: evidence}, reason)

  defp stage_line(from, to, extra, reason) do
    base = %{
      kind: "stage",
      graph: "allowed",
      from: from,
      to: to,
      foreman: "t75",
      evidence: "recorded",
      reason: reason
    }

    "- Stage log: " <> JSON.encode!(Map.merge(base, extra)) <> "\n"
  end

  defp append_reply(path, text), do: %{"$append" => [path, text], "$raw" => ""}

  defp view(runner, ctx), do: Runner.snapshot(runner)[ctx.repo].builds["demo-1"]
  defp drive_opts(ctx), do: ctx.opts |> Keyword.delete(:effects) |> Keyword.put(:terminal, "t75")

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

  defp mode(repo, value, notes \\ []) do
    dir = Path.join([repo, ".factory", "imports"])
    File.mkdir_p!(dir)
    path = Path.join(dir, "house.yaml")

    differences =
      if notes == [],
        do: "",
        else:
          "  differences:\n" <>
            Enum.map_join(notes, fn {stage, note} ->
              "    - stage: #{stage}\n      note: \"#{note}\"\n"
            end)

    File.write!(path, "x-house:\n  runner: #{value}\n" <> differences)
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

  defp unchanged_settings,
    do: %{
      "version" => 1,
      "unreadable" => nil,
      "custom_steps" => [],
      "settings" => [%{"setting" => "go", "changed" => false}]
    }

  defp baseline(repo) do
    %{
      "docket settings show --json" => unchanged_settings(),
      "docket repo status --json" => %{"status" => "Added"},
      "docket coordinator --json" => %{
        "global" => %{"source" => "global", "address" => "t0"},
        repo => %{"source" => "covered", "global_address" => "t0"}
      },
      "docket ready --go --json" => [],
      "docket hold --list --json" => %{},
      "docket question ls --json" => [],
      "docket ls --json" => [],
      "docket show demo-1 --json" => %{id: "demo-1", visual: "no"},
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

  defp legacy_ticket_body do
    """
    ## For you
    Scratch ticket.

    ## Why now
    Reproduce a watcher disagreement.

    ## Touches
    Scratch tickets and build history.

    ## Leaves alone
    Real tickets and builds.

    ## How to check
    Poll the watcher.

    ## Risk or cost
    None outside this scratch repo.

    ## Visual change
    No
    """
  end

  defp live_disagreement(ctx) do
    home = Path.join(ctx.root, "home")

    env = [
      {"HOME", home},
      {"XDG_CONFIG_HOME", Path.join(home, ".config")},
      {"XDG_DATA_HOME", Path.join(home, ".local/share")}
    ]

    env =
      env ++ for({key, _} <- System.get_env(), String.starts_with?(key, "GIT_"), do: {key, nil})

    scratch = [cd: ctx.repo, env: env, stderr_to_stdout: true]
    assert {_, 0} = System.cmd("git", ["init", "-q"], scratch)
    File.rm!(Path.join(ctx.repo, "docket.toml"))
    scratch_docket!(scratch, ["init", "--prefix", "demo"])
    %{"id" => ticket} = scratch_docket!(scratch, ["new", "Build", "--body", legacy_ticket_body()])
    doc(ctx.repo, ticket, "loop.md", "# Loop: #{ticket}\n")
    path = Path.join([ctx.repo, "builds", ticket, "loop.md"])
    respond(ctx.repo, %{"$live_docket_tickets" => true})
    log(path, "prepare", "build", "pi build started")
    opts = Keyword.update!(ctx.opts, :command, &Keyword.put(&1, :env, env))
    {scratch, opts, ticket, path}
  end

  defp docket_bugs(scratch), do: scratch_docket!(scratch, ["ls", "--type", "bug"])

  defp seed_disagreement(scratch, ticket, title, body) do
    scratch_docket!(scratch, [
      "new",
      title,
      "--type",
      "bug",
      "--discovered-from",
      ticket,
      "--body",
      body
    ])
  end

  defp scratch_docket!(scratch, args) do
    {output, status} = System.cmd("docket", args ++ ["--json"], scratch)
    assert status == 0, "docket #{hd(args)} exited #{status}: #{output}"
    JSON.decode!(output)
  end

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
      %{
        "build" => "prepare",
        "design" => "prepare",
        "merge-approval" => "publish",
        "close-out" => "integrate"
      }[stage] ||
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
