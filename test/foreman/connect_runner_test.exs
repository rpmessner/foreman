defmodule Foreman.ConnectRunnerTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO, only: [capture_io: 1]

  alias Foreman.{FactorySpec, Runs}
  alias Foreman.Connect.Session

  @factory Path.expand("../fixtures/ofs/gated", __DIR__)
  @pin String.duplicate("a", 40)

  defmodule Peer do
    @behaviour Foreman.Connect.Transport
    def open({_, [test]}, _cwd), do: {:ok, {test, {self(), make_ref()}}}

    def write({test, ref}, bytes) do
      frame = bytes |> IO.iodata_to_binary() |> JSON.decode!()
      send(test, {:frame, ref, frame})

      if frame == %{"type" => "ack", "id" => "d-checkpoint"} do
        receive do
          :resume_write -> :ok
        end
      end

      :ok
    end

    def close(_), do: :ok
  end

  defmodule LookupObserver do
    def handle({kind, _} = event, test, ticket)
        when kind in [:agent_lookup_timeout, :records_problem],
        do: send(test, {event, ticket})

    def handle(_event, _test, _ticket), do: :ok
  end

  defmodule RefusalCheckpoint do
    def handle({:refusal, _, %{"type" => "finish"}}, test, _) do
      send(test, :saved_refusal)

      receive do
        :resume_refusal -> :ok
      end
    end

    def handle(_, _, _), do: :ok
  end

  defmodule OpenPull do
    def check(_), do: {:ok, %{unmerged_commits?: false, open_pull_request?: true}}
  end

  defmodule Commands do
    @behaviour Foreman.Connect.RunnerCommands

    def run({test, root, opts}, program, args, cwd) do
      if program in ["git", "sh"] and File.exists?(Path.join(root, ".git")) do
        limits =
          if program == "sh" and opts[:shell_timeout],
            do: [timeout: opts[:shell_timeout]],
            else: []

        result = Foreman.Connect.RunnerCommands.System.run(limits, program, args, cwd)

        cond do
          program == "sh" and opts[:hold_shell_result] ->
            send(test, {:shell_result, self(), result})

            receive do
              :release_shell_result -> result
            after
              5_000 -> result
            end

          (program == "git" and opts[:hold_git]) && opts[:hold_git].(args, cwd) ->
            send(test, {:held_git, self(), args, result})

            receive do
              :release_git_result -> result
            after
              5_000 -> result
            end

          true ->
            result
        end
      else
        run(test, program, args, cwd)
      end
    end

    def run(test, program, args, cwd) do
      ref = Process.monitor(test)
      send(test, {:command, self(), program, args, cwd})

      receive do
        {:reply, result} ->
          Process.demonitor(ref, [:flush])
          result

        {:DOWN, ^ref, :process, ^test, _} ->
          exit(:normal)
      end
    end
  end

  @tag :tmp_dir
  test "an offer starts from an origin whose default branch is master", %{tmp_dir: dir} do
    base = master_origin(dir)
    {session, peer} = start_runner(dir, real_git: true)
    offer(session, peer, dir)

    assert_receive result, 1_000
    assert {:command, worker, "hc", ["run" | _] = args, ^dir} = result
    assert List.last(args) =~ "open a pull request into master"
    assert git!(option(args, "--cwd"), ["rev-parse", "HEAD"]) == base
    reply(worker, live_terminal(args))
    assert_receive {:frame, ^peer, %{"type" => "progress"}}
  end

  for ticket <- ~w(sk-04s.22 docket-uba.14 docket-illuminated.123456) do
    @tag :tmp_dir
    test "the branch keeps the entire ticket ID #{ticket}", %{tmp_dir: dir} do
      master_origin(dir)
      {session, peer} = start_runner(dir, real_git: true)
      ticket = unquote(ticket)
      offer(session, peer, dir, "d-1", ticket)
      {worker, args} = launch_command()
      name = option(args, "--name")
      path = option(args, "--cwd")
      assert String.length(name) <= 32
      assert Path.basename(path) == name
      assert [_, nonce] = Regex.run(~r/-([0-9a-f]{16})\z/, name)
      assert git!(path, ["branch", "--show-current"]) == "feat/#{ticket}-#{nonce}"
      assert saved(dir)["launch"]["workspace"]["branch"] == "feat/#{ticket}-#{nonce}"
      reply(worker, live_terminal(args))
      assert_receive {:frame, ^peer, %{"type" => "progress"}}
    end
  end

  @tag :tmp_dir
  test "an invalid ticket ID is refused instead of rewritten", %{tmp_dir: dir} do
    {session, peer} = start_runner(dir)
    offer(session, peer, dir, "d-1", "sk-unsafe/name")
    expect_failed(peer, dir, "The ticket ID cannot be used in a branch name.")
    refute_received {:command, _, _, _, _}
  end

  @tag :tmp_dir
  test "an offer launches the blueprint worker, then the foreign entry stage in the same workspace",
       %{
         tmp_dir: dir
       } do
    {:ok, factory} = FactorySpec.load(@factory)
    {session, peer} = start_runner(dir, factory: factory)
    offer(session, peer, dir)

    {path, branch, name} = reach_launch(dir)
    {worker, args} = launch_command()
    assert ["run", "--json", "--bg" | _] = args
    assert option(args, "--name") == name
    assert option(args, "--cwd") == path
    assert "ticket=test-1" in args
    assert "herdr.space=#{name}" in args

    assert ["pi", "--model", "openai-codex/gpt-6.2-sol", prompt] =
             Enum.drop_while(args, &(&1 != "--")) |> tl()

    assert prompt =~ "test-1"
    assert prompt =~ "acme/app"
    assert prompt =~ "#{path}"
    assert prompt =~ branch
    assert prompt =~ "spec"
    assert prompt =~ "Coordinate the work."
    assert prompt =~ "foreman stage"
    assert prompt =~ "foreman ask"
    assert prompt =~ "Wait for its result"
    assert prompt =~ "`foreman answer-child <question-id> '<answer>'`"
    assert prompt =~ "Only send a question to the owner when the owner has a real choice to make."
    assert prompt =~ "Do not edit the worktree while your child runs."
    assert prompt =~ "You may edit again only after Foreman returns the child's result."
    assert prompt =~ "`foreman done '<summary>' 'mix precommit'`"
    reply(worker, live_terminal(args))

    assert_receive {:frame, ^peer, %{"type" => "progress", "stage" => ["spec"]}}
    {child, child_args} = launch_command()
    assert option(child_args, "--parent") == "t123"
    assert option(child_args, "--cwd") == path
    assert "herdr.space=#{name}" in child_args

    assert ["--", "pi", "--model", "openai-codex/gpt-6.2-sol", child_prompt] =
             Enum.drop_while(child_args, &(&1 != "--"))

    assert child_prompt =~ "`foreman ask-lead '<question>'`"
    assert child_prompt =~ "ask your lead about files, publishing or who edits what"
    assert child_prompt =~ "You are the only worker who may edit while you own the active stage."
    assert child_prompt =~ "Do not edit the worktree while your child runs."
    reply(child, live_terminal(child_args, "t124"))

    assert {:ok, %{"run" => "run-1", "workspace" => workspace, "child" => true}} =
             await_terminal(session, "t124")

    assert workspace == %{
             "worktree" => path,
             "base_commit" => @pin,
             "base_branch" => "main",
             "branch" => branch,
             "terminals" => ["t123", "t124"]
           }

    assert {:ok, %{"run-1" => %{"status" => "working", "workspace" => ^workspace}}, []} =
             Runs.open(Path.join(dir, "runs"))
  end

  @tag :tmp_dir
  test "only the active worker drives its scope; a grandchild returns to its own parent", %{
    tmp_dir: dir
  } do
    {session, peer} = start_runner(dir, factory: nested_factory())
    start_agent(session, peer, dir)

    assert {:error, message} = agent(session, "t123", ["stage", "build/work"])
    assert message =~ "build"

    assert {:ok,
            "Stage build set. Do not edit the worktree until Foreman returns the child's result."} =
             agent(session, "t123", ["stage", "build"])

    assert_receive {:frame, ^peer, %{"type" => "progress", "stage" => ["build"]}}
    child = start_child(session, "t123", "t124")
    assert List.last(child) =~ "Work only within your initial stage"

    assert {:error, message} = agent(session, "t123", ["stage", "handoff"])
    assert message =~ "Only the active worker"
    assert {:error, message} = agent(session, "t124", ["stage", "handoff"])
    assert message =~ "build/work"
    assert {:error, message} = agent(session, "t124", ["done", "Too early"])
    assert message =~ "has not reached an exit"

    assert {:ok, _} = agent(session, "t124", ["stage", "build/work"])
    assert_receive {:frame, ^peer, %{"type" => "progress", "stage" => ["build", "work"]}}
    assert {:ok, _} = agent(session, "t124", ["stage", "build/review"])
    assert_receive {:frame, ^peer, %{"type" => "progress", "stage" => ["build", "review"]}}
    start_child(session, "t124", "t125")

    frame = %{
      "type" => "finish",
      "run" => "run-1",
      "outcome" => "failed",
      "summary" => "Not a child result."
    }

    assert {:error, %{code: :not_allowed}} =
             Session.request(session, {:send, :agent, frame}, terminal_context(session, "t125"))

    assert {:ok, "Child result recorded."} = agent(session, "t125", ["done", "Looks good"])
    kill(dir, "t125")
    deliver(dir, "t124", "Child build/review finished: \"Looks good\"")
    await(fn -> saved(dir)["execution"]["notices"] == [] end)
    assert {:error, %{code: :unknown_run}} = Session.run_for_terminal(session, "t125")

    assert {:ok, "Child result recorded."} = agent(session, "t124", ["done", "Work tested"])
    kill(dir, "t124")
    result = deliver(dir, "t123", "Child build finished: \"Work tested\"")
    assert result =~ "You may edit the worktree again."
    await(fn -> saved(dir)["execution"]["notices"] == [] end)
    assert {:ok, _} = agent(session, "t123", ["stage", "handoff"])
    assert_receive {:frame, ^peer, %{"type" => "progress", "stage" => ["handoff"]}}
    refute_received {:frame, ^peer, %{"type" => "finish"}}
  end

  @tag :tmp_dir
  test "a root terminal confirmed finished fails the run and keeps its workspace", %{tmp_dir: dir} do
    {session, peer} = start_runner(dir, agent_check_interval: 20)
    start_agent(session, peer, dir)
    finish_probe(dir, "t123", "finished")

    assert_receive {:frame, ^peer,
                    %{"type" => "finish", "outcome" => "failed", "summary" => summary}},
                   1_000

    assert summary =~ "t123"
    assert summary =~ "without foreman done"
    kill(dir, "t123")
    await(fn -> saved(dir)["workspace"]["terminals"] == [] end)
    refute_received {:command, _, "git", _, _}
  end

  @tag :tmp_dir
  test "a live worker that stays done gets a reminder", %{tmp_dir: dir} do
    {session, peer} = start_runner(dir, agent_check_interval: 20, agent_quiet_after: 1)
    start_agent(session, peer, dir)
    done = done_status("t123", 1)

    for _ <- 1..3, do: reply(terminal_probe(dir, "t123"), done)

    deliver(dir, "t123", "You finished your turn without handing off this run.")
    assert saved(dir)["status"] == "working"
  end

  @tag :tmp_dir
  test "brief completion and a resumed turn at delivery do not consume a reminder", %{
    tmp_dir: dir
  } do
    {session, peer} = start_runner(dir, agent_check_interval: 20, agent_quiet_after: 1)
    start_agent(session, peer, dir)

    done_sweep(dir, [{"t123", 1}])
    reply(terminal_probe(dir, "t123"), working_status("t123", 2))
    done_sweep(dir, [{"t123", 2}])
    done_sweep(dir, [{"t123", 2}])
    reply(terminal_probe(dir, "t123"), working_status("t123", 3))

    done_sweep(dir, [{"t123", 3}])
    done_sweep(dir, [{"t123", 3}])
    done_sweep(dir, [{"t123", 3}])
    deliver(dir, "t123", "You finished your turn")

    assert get_in(saved(dir), ["execution", "stack", Access.at(0), "quiet", "phase"]) ==
             "reminded_once"
  end

  @tag :tmp_dir
  test "restart keeps reminder attempts and the one owner question on the run", %{tmp_dir: dir} do
    opts = [agent_check_interval: 20, agent_quiet_after: 1]
    {session, peer} = start_runner(dir, opts)
    start_agent(session, peer, dir)

    for _ <- 1..3, do: done_sweep(dir, [{"t123", 1}])
    assert_receive {:command, worker, "hc", ["send", "--json", "t123", _], ^dir}
    assert quiet_phase(dir) == "reminded_once"
    crash(session)
    reply(worker, {:ok, "{}"})

    {session, peer} = start_runner(dir, opts)
    for _ <- 1..3, do: done_sweep(dir, [{"t123", 2}])
    deliver(dir, "t123", "You finished your turn")
    assert quiet_phase(dir) == "reminded_twice"
    for _ <- 1..2, do: done_sweep(dir, [{"t123", 3}])

    assert_receive {:frame, ^peer,
                    %{
                      "type" => "ask",
                      "kind" => "question",
                      "run" => "run-1",
                      "ask" => ask,
                      "id" => id,
                      "content" => %{
                        "title" => "Foreman is waiting on test-1",
                        "text" =>
                          "The agent for test-1 stopped responding after 2 reminders. The run is waiting. What should the agent do next?"
                      }
                    } = ask_frame}

    crash(session)
    {session, peer} = start_runner(dir, opts)
    assert_receive {:frame, ^peer, ^ask_frame}
    incoming(session, peer, %{"type" => "ack", "id" => id})
    await(fn -> not Enum.any?(saved(dir)["outbox"], &(&1["id"] == id)) end)
    crash(session)

    {session, peer} = start_runner(dir, opts)
    for _ <- 1..3, do: done_sweep(dir, [{"t123", 3}])
    assert Map.keys(saved(dir)["asks"]) == [ask]
    assert saved(dir)["status"] == "waiting"

    incoming(session, peer, %{
      "type" => "answer",
      "id" => "d-quiet-answer",
      "run" => "run-1",
      "ask" => ask,
      "outcome" => "answered",
      "text" => "Try the smaller patch."
    })

    deliver(dir, "t123", "Try the smaller patch.")
    for _ <- 1..3, do: done_sweep(dir, [{"t123", 4}])
    refute_received {:frame, ^peer, %{"type" => "ask"}}
    refute_received {:command, _, "hc", ["send", _, _, _], _}
  end

  @tag :tmp_dir
  test "a quiet child waits on an open lead question, then escalates only to its direct lead", %{
    tmp_dir: dir
  } do
    {:ok, factory} = FactorySpec.load(@factory)

    {session, peer} =
      start_runner(dir, factory: factory, agent_check_interval: 20, agent_quiet_after: 1)

    start_agent(session, peer, dir)
    {launch, args} = launch_command()
    assert option(args, "--parent") == "t123"
    refute_receive {:command, _, "hc", ["get" | _], ^dir}, 80
    reply(launch, live_terminal(args, "t124"))
    assert {:ok, _} = await_terminal(session, "t124")

    assert {:error, message} = agent(session, "t123", ["abort", "Not escalated"])
    assert message =~ "Only the active worker"

    assert {:ok, _} = agent(session, "t124", ["ask-lead", "Which branch?"])
    notice = deliver(dir, "t123", "Which branch?")
    assert [_, question] = Regex.run(~r/answer-child ([a-z0-9-]+)/, notice)

    for _ <- 1..3, do: done_sweep(dir, [{"t124", 1}, {"t123", 1}])
    refute_received {:command, _, "hc", ["send", _, _, _], _}

    assert {:ok, _} = agent(session, "t123", ["answer-child", question, "Use this branch."])
    deliver(dir, "t124", "Use this branch.")

    for turn <- 2..3 do
      for _ <- 1..2, do: done_sweep(dir, [{"t124", turn}, {"t123", 1}])
      done_sweep(dir, [{"t124", turn}])
      deliver(dir, "t124", "You finished your turn")
    end

    for _ <- 1..2, do: done_sweep(dir, [{"t124", 4}, {"t123", 1}])
    done_sweep(dir, [{"t124", 4}])

    deliver(
      dir,
      "t123",
      "Child spec (terminal t124) stopped responding after 2 reminders. Send it guidance with hc send t124, wait, or use abort with a reason."
    )

    for _ <- 1..3, do: done_sweep(dir, [{"t124", 4}, {"t123", 1}])
    refute_received {:frame, ^peer, %{"type" => "ask"}}
    assert {:ok, _} = agent(session, "t123", ["abort", "Child did not respond"])
    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "stopped"}}
    kill(dir, "t124")
    kill(dir, "t123")
  end

  @tag :tmp_dir
  test "an ordinary owner ask suspends reminders and counts as progress", %{tmp_dir: dir} do
    {session, peer} = start_runner(dir, agent_check_interval: 20, agent_quiet_after: 1)
    start_agent(session, peer, dir)
    for _ <- 1..3, do: done_sweep(dir, [{"t123", 1}])
    deliver(dir, "t123", "You finished your turn")

    question = %{"title" => "Fixtures", "text" => "Use the shared fixtures?"}
    assert {:ok, _} = agent(session, "t123", ["ask", "question", question])
    assert_receive {:frame, ^peer, %{"type" => "ask", "ask" => ask}}
    assert quiet_phase(dir) == nil
    for _ <- 1..3, do: done_sweep(dir, [{"t123", 2}])
    refute_received {:command, _, "hc", ["send", _, _, _], _}

    waiting_probe = terminal_probe(dir, "t123")

    incoming(session, peer, %{
      "type" => "answer",
      "id" => "d-answer",
      "run" => "run-1",
      "ask" => ask,
      "outcome" => "answered",
      "text" => "Yes."
    })

    assert_receive {:command, answer_worker, "hc", ["send", "--json", "t123", answer], ^dir}
    assert answer =~ "Yes."
    reply(waiting_probe, done_status("t123", 2))
    refute_receive {:command, _, "hc", ["get" | _], ^dir}, 80
    reply(answer_worker, {:ok, "{}"})

    for _ <- 1..3, do: done_sweep(dir, [{"t123", 3}])
    deliver(dir, "t123", "You finished your turn")
    assert quiet_phase(dir) == "reminded_once"
  end

  @tag :tmp_dir
  test "the worker is not quiet while Foreman handles its finish checks", %{tmp_dir: dir} do
    {session, _peer, path, _branch} =
      enter_merge(dir, agent_check_interval: 20, agent_quiet_after: 1)

    in_flight = terminal_probe(dir, "t123")
    assert {:ok, _} = agent(session, "t123", ["done", "Ready for checks", "mix precommit"])
    reply(in_flight, done_status("t123", 1))

    assert_receive {:command, _, "git", ["config", "--local", "--get-all", "remote.origin.url"],
                    ^path}

    refute_receive {:command, _, "hc", ["get" | _], ^dir}, 80
    refute_received {:command, _, "hc", ["send", _, _, _], _}
  end

  @tag :tmp_dir
  test "a missing child names its worker and stage and fails the whole run", %{tmp_dir: dir} do
    {session, peer} = start_runner(dir, factory: nested_factory(), agent_check_interval: 20)
    start_agent(session, peer, dir)
    root_probe = terminal_probe(dir, "t123")
    assert {:ok, _} = agent(session, "t123", ["stage", "build"])
    start_child(session, "t123", "t124")
    reply(root_probe, {:ok, ~s({"address":"t123","state":"live"})})
    reply(terminal_probe(dir, "t124"), {:error, 3, ~s({"error":{"kind":"not_found"}})})

    assert_receive {:frame, ^peer,
                    %{"type" => "finish", "outcome" => "failed", "summary" => summary}},
                   1_000

    assert summary == "Agent implementer at build (t124) ended without foreman done."
    kill(dir, "t124")
    kill(dir, "t123")
    await(fn -> saved(dir)["workspace"]["terminals"] == [] end)
  end

  @tag :tmp_dir
  test "a liveness check cannot fail a child Foreman is ending", %{tmp_dir: dir} do
    factory =
      put_in(
        nested_factory().manifest["blueprint"]["stages"]["build"]["stages"]["work"]["to"],
        "end"
      )

    {session, peer} = start_runner(dir, factory: factory, agent_check_interval: 20)
    start_agent(session, peer, dir)
    root_probe = terminal_probe(dir, "t123")
    assert {:ok, _} = agent(session, "t123", ["stage", "build"])
    start_child(session, "t123", "t124")
    reply(root_probe, {:ok, ~s({"address":"t123","state":"live"})})
    in_flight = terminal_probe(dir, "t124")
    assert {:ok, _} = agent(session, "t124", ["stage", "build/work"])
    assert {:ok, _} = agent(session, "t124", ["done", "Child work done"])
    reply(in_flight, {:ok, ~s({"address":"t124","state":"finished"})})
    kill(dir, "t124")
    deliver(dir, "t123", "Child build finished: \"Child work done\"")
    finish_probe(dir, "t123", "live")
    assert saved(dir)["status"] == "working"
    refute_received {:frame, ^peer, %{"type" => "finish"}}
  end

  @tag :tmp_dir
  test "errors or ambiguous replies from Herdr leave the run working", %{tmp_dir: dir} do
    {session, peer} = start_runner(dir, agent_check_interval: 20)
    start_agent(session, peer, dir)

    for reply <- [
          {:error, 1, ~s({"error":{"kind":"unreachable"}})},
          {:error, :timeout, ""},
          {:ok, ~s({"terminals":[]})},
          {:ok, ~s({"address":"t999","state":"finished"})}
        ] do
      reply(terminal_probe(dir, "t123"), reply)
    end

    finish_probe(dir, "t123", "live")
    assert saved(dir)["status"] == "working"
    refute_received {:frame, ^peer, %{"type" => "finish"}}
  end

  @tag :tmp_dir
  test "a run reports a lookup timeout once until Herdr answers again", %{tmp_dir: dir} do
    {session, peer} =
      start_runner(dir,
        factory: nested_factory(),
        agent_check_interval: 20,
        handler: {LookupObserver, self()}
      )

    start_agent(session, peer, dir)
    root_probe = terminal_probe(dir, "t123")
    assert {:ok, _} = agent(session, "t123", ["stage", "build"])
    start_child(session, "t123", "t124")
    reply(root_probe, {:ok, ~s({"address":"t123","state":"live"})})
    timeout = {:error, :timeout, ""}

    reply(terminal_probe(dir, "t124"), timeout)
    finish_probe(dir, "t123", "live")
    assert_receive {{:agent_lookup_timeout, "t124"}, "test-1"}

    reply(terminal_probe(dir, "t124"), timeout)
    finish_probe(dir, "t123", "live")

    for terminal <- ~w(t124 t123),
        do: reply(terminal_probe(dir, terminal), {:error, 1, "Herdr unavailable"})

    finish_probe(dir, "t124", "live")
    finish_probe(dir, "t123", "live")
    worker = terminal_probe(dir, "t124")
    refute_received {{:agent_lookup_timeout, _}, "test-1"}

    reply(worker, timeout)
    finish_probe(dir, "t123", "live")
    assert_receive {{:agent_lookup_timeout, "t124"}, "test-1"}
    assert saved(dir)["status"] == "working"
  end

  @tag :tmp_dir
  test "restart checks the saved root for a death while Foreman was down", %{tmp_dir: dir} do
    {session, peer} = start_runner(dir)
    start_agent(session, peer, dir)
    crash(session)

    {_session, peer} = start_runner(dir, agent_check_interval: 20)
    finish_probe(dir, "t123", "finished")
    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "failed"}}, 1_000
    kill(dir, "t123")
    await(fn -> saved(dir)["workspace"]["terminals"] == [] end)
  end

  @tag :tmp_dir
  test "root done asks Docket about the PR and commit read from the run's branch", %{tmp_dir: dir} do
    {session, peer, path, branch} = enter_merge(dir)
    assert {:ok, _} = agent(session, "t123", ["done", "Ready to land"])
    discover_pull(path, branch)

    merge_ask(peer, @pin)
    refute_received {:command, _, "gh", ["api" | _], _}
  end

  @tag :tmp_dir
  test "Docket sees which final check is running before it passes", %{tmp_dir: dir} do
    timer = fn
      30_000, pid, {:final_check_tick, _} = message -> :erlang.start_timer(1_000, pid, message)
      ms, pid, message -> :erlang.start_timer(ms, pid, message)
    end

    output =
      capture_io(fn ->
        {session, peer, path, branch, pin} =
          real_merge(dir,
            hold_shell_result: true,
            handler: {Foreman.RunConsole, nil},
            timer: timer
          )

        assert {:ok, _} = agent(session, "t123", ["done", "Ready", "test -f ready"])
        list_pull(path, branch, [pull(branch, pin)])
        assert_receive {:shell_result, worker, {:ok, _}}, 1_000

        assert_receive {:frame, ^peer,
                        %{
                          "type" => "progress",
                          "run" => "run-1",
                          "stage" => ["handoff", "running final checks"],
                          "note" => "Running final checks: test -f ready (0s elapsed)."
                        }},
                       1_000

        assert_receive {:frame, ^peer,
                        %{
                          "type" => "progress",
                          "run" => "run-1",
                          "stage" => ["handoff", "running final checks"],
                          "note" => note
                        }},
                       2_000

        assert note =~ ~r/Running final checks: test -f ready \([1-9]\d*s elapsed\)\./
        assert saved(dir)["stage"] == ["handoff"]
        send(worker, :release_shell_result)
        assert_receive {:frame, ^peer, %{"type" => "progress", "stage" => ["handoff"]}}, 1_000
        merge_ask(peer, pin)
        GenServer.stop(session)
      end)

    assert output =~ "test-1: Running final checks: test -f ready (0s elapsed)."
    assert output =~ ~r/test-1: Final check passed: test -f ready \([1-9]\d*s\)\./
  end

  @tag :tmp_dir
  test "a failed final check is logged and clears the running stage without asking", %{
    tmp_dir: dir
  } do
    output =
      capture_io(fn ->
        {session, peer, path, branch, pin} = real_merge(dir, handler: {Foreman.RunConsole, nil})
        assert {:ok, _} = agent(session, "t123", ["done", "Ready", "false"])
        list_pull(path, branch, [pull(branch, pin)])

        assert_receive {:frame, ^peer,
                        %{"type" => "progress", "stage" => ["handoff", "running final checks"]}},
                       1_000

        assert_receive {:frame, ^peer, %{"type" => "progress", "stage" => ["handoff"]}}, 1_000
        assert deliver(dir, "t123", "false") =~ "failed (1)"
        refute_received {:frame, ^peer, %{"type" => "ask"}}
        GenServer.stop(session)
      end)

    assert output =~ "test-1: Running final checks: false (0s elapsed)."
    assert output =~ ~r/test-1: Final check failed: false \(\d+s\)\./
  end

  @tag :tmp_dir
  test "restart during a final check reports the new attempt and restores the blueprint stage", %{
    tmp_dir: dir
  } do
    opts = [hold_shell_result: true, real_git: true]
    {session, peer, path, branch, pin} = real_merge(dir, opts)
    assert {:ok, _} = agent(session, "t123", ["done", "Ready", "true"])
    list_pull(path, branch, [pull(branch, pin)])
    assert_receive {:shell_result, interrupted, {:ok, _}}, 1_000

    assert_receive {:frame, ^peer,
                    %{
                      "type" => "progress",
                      "stage" => ["handoff", "running final checks"],
                      "id" => id
                    }},
                   1_000

    incoming(session, peer, %{"type" => "ack", "id" => id})
    await(fn -> saved(dir)["outbox"] == [] end)
    crash(session)
    send(interrupted, :release_shell_result)

    {_session, peer} = start_runner(dir, opts)
    list_pull(path, branch, [pull(branch, pin)])
    assert_receive {:shell_result, resumed, {:ok, _}}, 1_000

    assert_receive {:frame, ^peer,
                    %{
                      "type" => "progress",
                      "stage" => ["handoff", "running final checks"],
                      "note" => "Running final checks: true (0s elapsed)."
                    }},
                   1_000

    refute_received {:frame, ^peer, %{"type" => "ask"}}
    send(resumed, :release_shell_result)

    assert_receive {:frame, ^peer, %{"type" => "progress", "stage" => ["handoff"], "note" => ""}},
                   1_000

    merge_ask(peer, pin)
    assert saved(dir)["stage"] == ["handoff"]
  end

  @tag :tmp_dir
  test "only checks that pass at the current pull head can appear on its ask", %{tmp_dir: dir} do
    {session, peer, path, branch, pin} = real_merge(dir)
    evidence = Path.join(dir, "checked")
    check = "git rev-parse HEAD >> '#{evidence}'; test -f ready"

    assert {:ok, _} = lead_cli(session, "t123", ["done", "Ready", check, "true"])
    list_pull(path, branch, [pull(branch, pin)])
    merge_ask(peer, pin)
    assert File.read!(evidence) == pin <> "\n"

    assert [%{"content" => %{"checks" => [^check, "true"]}}] =
             Enum.filter(saved(dir)["outbox"], &(&1["type"] == "ask"))

    ask = saved(dir)["merge"]["ask"]

    git!(path, ["rm", "ready"])
    git!(path, ["commit", "-m", "break the check"])
    next = git!(path, ["rev-parse", "HEAD"])
    answer_merge(session, peer, ask, "out_of_date", commit: pin)
    view_pull(path, pull(branch, next))
    assert deliver(dir, "t123", check) =~ "failed (1)"
    assert File.read!(evidence) == "#{pin}\n#{next}\n"
    refute_receive {:frame, ^peer, %{"type" => "ask"}}
  end

  @tag :tmp_dir
  test "verified merge installs the declaration from the merged commit and reports the work pin",
       %{tmp_dir: dir} do
    evidence = Path.join(dir, "installed")
    command = "git rev-parse HEAD >> '#{evidence}'"
    {session, peer, path, branch, pin} = real_merge(dir)
    merged = verify_declared_merge(session, peer, dir, path, branch, pin, command)

    assert_receive {:frame, ^peer,
                    %{
                      "type" => "finish",
                      "outcome" => "merged",
                      "commit" => ^pin,
                      "after_merge" => [^command]
                    }},
                   1_000

    assert File.read!(evidence) == merged <> "\n"
    assert git!(dir, ["rev-parse", "HEAD"]) == merged
    ack_finish(peer, dir)
    kill(dir, "t123")
    await(fn -> not File.exists?(path) end)
  end

  @tag :tmp_dir
  test "a restarted run keeps master for its work PR, records PR and install", %{tmp_dir: dir} do
    master_origin(dir)
    {session, _peer, path, branch} = enter_merge(dir, real_git: true, origin_ready: true)
    put_record(path, "ready", "ready\n")

    put_record(
      path,
      ".agents/closeout.toml",
      "target = 'main'\ninstall = 'git rev-parse HEAD > installed'\n"
    )

    git!(path, ["add", "."])
    git!(path, ["commit", "-m", "work"])
    pin = git!(path, ["rev-parse", "HEAD"])
    git!(path, ["push", "origin", branch])

    trees = dir <> "-worktrees"
    origin = Path.join(trees, "origin.git")
    forge = Path.join(trees, "forge")
    git!(trees, ["clone", origin, forge])
    git!(forge, ["checkout", "-b", "main"])
    git!(forge, ["push", "origin", "main"])
    git!(origin, ["symbolic-ref", "HEAD", "refs/heads/main"])
    git!(forge, ["checkout", "master"])
    git!(forge, ["config", "user.name", "Foreman test"])
    git!(forge, ["config", "user.email", "test@example.com"])
    git!(forge, ["config", "commit.gpgsign", "false"])
    git!(forge, ["merge", "--no-ff", "--no-edit", "origin/#{branch}"])
    git!(forge, ["push", "origin", "master"])
    work_merge = git!(forge, ["rev-parse", "HEAD"])
    put_record(dir, "tickets/test-1.md", "saved record\n")

    crash(session)
    {session, peer} = start_runner(dir, real_git: true)
    assert saved(dir)["workspace"]["base_branch"] == "master"
    assert {:ok, _} = agent(session, "t123", ["done", "Ready to land"])
    list_pull(path, branch, [pull(branch, pin)])
    deliver(dir, "t123", "into master in its origin repository")
    await(fn -> saved(dir)["execution"]["notices"] == [] end)
    work_pull = %{pull(branch, pin) | "baseRefName" => "master"}
    assert {:ok, _} = agent(session, "t123", ["done", "Ready to land"])
    list_pull(path, branch, [work_pull])
    ask = merge_ask(peer, pin)
    answer_merge(session, peer, ask, "merged", commit: pin)
    view_pull(path, %{work_pull | "state" => "MERGED", "mergeCommit" => %{"oid" => work_merge}})

    records_branch = "chore/test-1-records"
    assert_receive {:command, job, "gh", ["pr", "list" | _], records_tree}, 1_000
    records_pin = git!(origin, ["rev-parse", records_branch])
    assert git!(origin, ["rev-parse", "#{records_pin}^"]) == work_merge
    reply(job, {:ok, "[]"})
    assert_receive {:command, job, "gh", ["pr", "create" | args], ^records_tree}, 1_000
    assert option(args, "--base") == "master"
    reply(job, {:ok, "https://github.com/acme/app/pull/8\n"})
    records_pull = %{records_pull(records_pin) | "baseRefName" => "master"}
    records_list(records_tree, records_branch, [records_pull])
    ask = records_ask(peer, records_pin)

    git!(forge, ["fetch", "origin", records_branch])
    git!(forge, ["merge", "--no-ff", "--no-edit", "FETCH_HEAD"])
    git!(forge, ["push", "origin", "master"])
    merged = git!(forge, ["rev-parse", "HEAD"])
    answer_merge(session, peer, ask, "approved", commit: records_pin, id: "d-records-answer")
    records_view(dir, %{records_pull | "state" => "MERGED", "mergeCommit" => %{"oid" => merged}})

    assert_receive {:frame, ^peer,
                    %{
                      "type" => "finish",
                      "outcome" => "merged",
                      "commit" => ^pin,
                      "after_merge" => ["git rev-parse HEAD > installed"]
                    }},
                   1_000

    assert git!(dir, ["branch", "--show-current"]) == "master"
    assert git!(dir, ["rev-parse", "HEAD"]) == merged
    assert File.read!(Path.join(dir, "installed")) == merged <> "\n"
    ack_finish(peer, dir)
    kill(dir, "t123")
    await(fn -> not File.exists?(path) end)
  end

  @tag :tmp_dir
  test "a verified work merge publishes the run's records and idle records before finish", %{
    tmp_dir: dir
  } do
    {session, peer, path, branch, work_pin} = real_merge(dir)
    File.write!(Path.join(dir, "tickets/test-1.md"), "run record\r\n")
    File.write!(Path.join(dir, "tickets/other.md"), "idle update\n")
    put_record(dir, "tickets/test-busy.md", "busy ticket\n")
    put_record(dir, "builds/test-busy/deep/results.json", "busy build\n")
    put_record(dir, "builds/test-1/gate-results.json", <<255, 0, 13, 10>>)
    put_record(dir, "builds/test-1/ignored.txt", "ignored bytes")
    File.write!(Path.join(dir, ".git/info/exclude"), "/builds/test-1/ignored.txt\n", [:append])
    put_record(dir, "outside.md", "outside records scope")
    {work_ask, work_merge} = declared_merge(session, peer, dir, path, branch, work_pin, nil)
    start_other_build(session, peer, dir)
    verified_pull(session, peer, path, branch, work_pin, work_ask, work_merge)

    records_branch = "chore/test-1-records"
    forge = Path.join(dir <> "-worktrees", "forge")

    assert_receive {:command, job, "gh", ["pr", "list" | rest], records_tree}, 1_000
    assert option(rest, "--head") == records_branch
    records_pin = git!(forge, ["rev-parse", records_branch])
    assert git!(forge, ["show", "#{records_pin}:tickets/test-1.md"]) == "run record"
    assert git!(forge, ["show", "#{records_pin}:tickets/other.md"]) == "idle update"

    assert git!(forge, ["diff", "--name-only", work_merge, records_pin]) ==
             "builds/test-1/gate-results.json\ntickets/other.md\ntickets/test-1.md"

    assert System.cmd("git", ["show", "#{records_pin}:builds/test-1/gate-results.json"],
             cd: forge
           ) ==
             {<<255, 0, 13, 10>>, 0}

    reply(job, {:ok, "[]"})

    assert_receive {:command, job, "gh", ["pr", "create" | _], ^records_tree}, 1_000
    reply(job, {:ok, "https://github.com/acme/app/pull/8\n"})

    records_pull = %{
      pull(records_branch, records_pin)
      | "number" => 8,
        "url" => "https://github.com/acme/app/pull/8"
    }

    records_list(records_tree, records_branch, [records_pull])
    ask = records_ask(peer, records_pin)

    answer_merge(session, peer, ask, "approved", commit: records_pin, id: "d-records-answer")
    records_view(dir, records_pull)
    assert_receive {:command, job, "gh", ["api" | args], ^dir}, 1_000
    assert "sha=#{records_pin}" in args
    refute "sha=#{work_pin}" in args
    git!(forge, ["merge", "--no-ff", "--no-edit", records_branch])
    merged = git!(forge, ["rev-parse", "HEAD"])
    reply(job, {:ok, ""})
    records_view(dir, %{records_pull | "state" => "MERGED", "mergeCommit" => %{"oid" => merged}})

    assert_receive {:frame, ^peer,
                    %{"type" => "finish", "outcome" => "merged", "commit" => ^work_pin}},
                   1_000

    assert git!(dir, ["rev-parse", "HEAD"]) == merged
    assert File.read!(Path.join(dir, "tickets/test-1.md")) == "run record\r\n"
    assert File.read!(Path.join(dir, "tickets/other.md")) == "idle update\n"
    assert File.read!(Path.join(dir, "tickets/test-busy.md")) == "busy ticket\n"
    assert File.read!(Path.join(dir, "builds/test-busy/deep/results.json")) == "busy build\n"
    assert File.read!(Path.join(dir, "builds/test-1/ignored.txt")) == "ignored bytes"
    assert File.read!(Path.join(dir, "outside.md")) == "outside records scope"
    assert git!(forge, ["branch", "--list", records_branch]) == ""
    refute File.exists?(records_tree)
    ack_finish(peer, dir)
    kill(dir, "t123")
    await(fn -> saved(dir)["workspace"]["terminals"] == [] end)
  end

  @tag :tmp_dir
  test "no eligible records means no records PR, ask, or checkout update", %{tmp_dir: dir} do
    {session, peer, path, branch, pin} = real_merge(dir)
    base = git!(dir, ["rev-parse", "HEAD"])
    put_record(dir, "other.md", "not a record")
    verify_declared_merge(session, peer, dir, path, branch, pin, nil)

    assert_receive {:frame, ^peer,
                    %{"type" => "finish", "outcome" => "merged", "commit" => ^pin}},
                   1_000

    refute_received {:command, _, "gh", ["pr", "create" | _], _}
    refute_received {:frame, ^peer, %{"type" => "ask"}}
    assert git!(dir, ["rev-parse", "HEAD"]) == base
    ack_finish(peer, dir)
    kill(dir, "t123")
    await(fn -> saved(dir)["workspace"]["terminals"] == [] end)
  end

  for response <- ~w(unanswered out_of_date refusal) do
    @tag :tmp_dir
    test "#{response} records close without returning to build, then install and finish", %{
      tmp_dir: dir
    } do
      reject_records(dir, unquote(response))
    end
  end

  defp reject_records(dir, response) do
    command = "touch installed"
    {session, peer, path, branch, pin} = real_merge(dir)
    put_record(dir, "tickets/test-1.md", "still local")
    merged = verify_declared_merge(session, peer, dir, path, branch, pin, command)
    {tree, forge, pull} = open_records(dir)
    ask = records_ask(peer, pull["headRefOid"])

    case response do
      "refusal" ->
        incoming(session, peer, %{"type" => "ack", "id" => ask})

        incoming(session, peer, %{
          "type" => "refusal",
          "id" => ask,
          "code" => "unavailable",
          "message" => "Docket cannot verify the records pull request."
        })

      "out_of_date" ->
        answer_merge(session, peer, ask, response, commit: @pin, id: "d-records-answer")

      "unanswered" ->
        answer_merge(session, peer, ask, response,
          commit: pull["headRefOid"],
          id: "d-records-answer"
        )
    end

    records_view(dir, pull)

    assert_receive {:command, job, "gh", ["pr", "close", "8", "--repo", "github.com/acme/app"],
                    ^dir},
                   1_000

    reply(job, {:ok, ""})

    assert_receive {:frame, ^peer,
                    %{
                      "type" => "finish",
                      "outcome" => "merged",
                      "commit" => ^pin,
                      "after_merge" => [^command]
                    }},
                   1_000

    refute_received {:frame, ^peer, %{"type" => "progress"}}
    refute_received {:command, _, "hc", ["run" | _], _}
    refute_received {:command, _, "gh", ["api" | _], _}
    assert File.exists?(Path.join(dir, "installed"))
    assert File.read!(Path.join(dir, "tickets/test-1.md")) == "still local"
    assert git!(dir, ["rev-parse", "HEAD"]) == merged
    assert git!(forge, ["branch", "--list", "chore/test-1-records"]) == ""
    refute File.exists?(tree)
    ack_finish(peer, dir)
    kill(dir, "t123")
    await(fn -> saved(dir)["workspace"]["terminals"] == [] end)
  end

  @tag :tmp_dir
  test "records edited after snapshot keep their exact bytes when fast-forward is blocked", %{
    tmp_dir: dir
  } do
    {session, peer, path, branch, pin} =
      real_merge(dir, handler: {LookupObserver, self()})

    command = "touch installed"
    put_record(dir, "tickets/other.md", "snapshot")
    put_record(dir, "tickets/test-1.md", "first draft")
    work_merge = verify_declared_merge(session, peer, dir, path, branch, pin, command)
    {_tree, forge, pull} = open_records(dir)
    ask = records_ask(peer, pull["headRefOid"])
    new_bytes = "docket wrote these later\r\n"
    put_record(dir, "tickets/test-1.md", new_bytes)
    # Git would consider this clean and would overwrite it during an ordinary fast-forward.
    put_record(dir, "tickets/other.md", "committed ticket\n")

    answer_merge(session, peer, ask, "approved",
      commit: pull["headRefOid"],
      id: "d-records-answer"
    )

    records_view(dir, pull)
    assert_receive {:command, job, "gh", ["api" | _], ^dir}, 1_000
    git!(forge, ["merge", "--no-ff", "--no-edit", "chore/test-1-records"])
    record_merge = git!(forge, ["rev-parse", "HEAD"])
    reply(job, {:ok, ""})
    records_view(dir, %{pull | "state" => "MERGED", "mergeCommit" => %{"oid" => record_merge}})
    assert_receive {{:records_problem, reason}, "test-1"}, 1_000
    assert reason =~ "Could not fast-forward"

    assert_receive {:frame, ^peer,
                    %{
                      "type" => "finish",
                      "outcome" => "merged",
                      "commit" => ^pin,
                      "after_merge" => [^command]
                    }},
                   1_000

    assert git!(dir, ["rev-parse", "HEAD"]) == work_merge
    assert File.exists?(Path.join(dir, "installed"))
    assert File.read!(Path.join(dir, "tickets/test-1.md")) == new_bytes
    assert File.read!(Path.join(dir, "tickets/other.md")) == "committed ticket\n"
    assert reason =~ "tickets/other.md"
    assert reason =~ "tickets/test-1.md"
    assert git!(forge, ["show", "HEAD:tickets/other.md"]) == "snapshot"
    ack_finish(peer, dir)
    kill(dir, "t123")
    await(fn -> saved(dir)["workspace"]["terminals"] == [] end)
  end

  @tag :tmp_dir
  test "records resume across the snapshot, push, PR, ask, merge dispatch, fast-forward and cleanup",
       %{tmp_dir: dir} do
    hold = fn args, cwd ->
      (String.starts_with?(Path.basename(cwd), "records-") and
         Enum.any?(args, &(&1 in ~w(commit push)))) or
        "--ff-only" in args or
        ("worktree" in args and "remove" in args and
           Enum.any?(args, &String.contains?(&1, "/records-")))
    end

    opts = [real_git: true, hold_git: hold]
    {session, peer, path, branch, work_pin} = real_merge(dir, opts)
    put_record(dir, "tickets/test-1.md", "record bytes")
    verify_declared_merge(session, peer, dir, path, branch, work_pin, nil)
    {session, _} = restart_after_git(session, dir, opts, "commit")

    assert_receive {:held_git, worker, push_args, {:ok, _}}, 1_000
    assert "push" in push_args
    crash(session)
    send(worker, :release_git_result)
    assert_receive {:command, old_job, "gh", ["pr", "list" | _], tree}, 1_000
    reply(old_job, {:error, 1, "Client exited before opening the PR"})

    {session, _} = start_runner(dir, opts)
    records_branch = "chore/test-1-records"
    forge = Path.join(dir <> "-worktrees", "forge")
    record_pin = git!(forge, ["rev-parse", records_branch])
    pull = records_pull(record_pin)
    records_list(tree, records_branch, [])
    assert_receive {:command, creator, "gh", ["pr", "create" | _], ^tree}, 1_000
    crash(session)
    reply(creator, {:ok, pull["url"]})
    records_list(tree, records_branch, [pull])

    {session, peer} = start_runner(dir, opts)
    records_list(tree, records_branch, [pull])
    ask = records_ask(peer, record_pin)
    crash(session)
    {session, peer} = start_runner(dir, opts)
    assert records_ask(peer, record_pin) == ask
    answer_merge(session, peer, ask, "approved", commit: record_pin, id: "d-records-answer")
    assert_receive {:command, reader, "gh", ["pr", "view", "8" | _], ^dir}, 1_000

    assert {:error, %{code: :not_allowed}} =
             Session.request(
               session,
               {:send, :foreman,
                %{
                  "type" => "finish",
                  "run" => "run-1",
                  "outcome" => "merged",
                  "commit" => record_pin,
                  "summary" => "Wrong pin"
                }}
             )

    assert Foreman.Connect.MergeGate.dispatch(saved(dir)) == {:error, :not_approved}
    crash(session)
    reply(reader, {:error, 1, "Client exited before dispatch"})

    {session, _} = start_runner(dir, opts)
    records_view(dir, pull)
    assert_receive {:command, merger, "gh", ["api" | args], ^dir}, 1_000
    assert "repos/acme/app/pulls/8/merge" in args
    assert "sha=#{record_pin}" in args
    refute "sha=#{work_pin}" in args
    git!(forge, ["merge", "--no-ff", "--no-edit", records_branch])
    merged = git!(forge, ["rev-parse", "HEAD"])
    pull = %{pull | "state" => "MERGED", "mergeCommit" => %{"oid" => merged}}
    crash(session)
    reply(merger, {:ok, ""})
    records_view(dir, pull)

    {session, _} = start_runner(dir, opts)
    records_view(dir, pull)
    {session, _} = restart_after_git(session, dir, opts, "--ff-only")
    {_, peer} = restart_after_git(session, dir, opts, "remove")

    assert_receive {:frame, ^peer,
                    %{"type" => "finish", "commit" => ^work_pin, "outcome" => "merged"}},
                   1_000

    assert git!(dir, ["rev-parse", "HEAD"]) == merged
    refute File.exists?(tree)
    assert git!(forge, ["branch", "--list", records_branch]) == ""
    refute_received {:held_git, _, _, _}
    refute_received {:command, _, "gh", ["pr", "create" | _], _}
    refute_received {:command, _, "gh", ["api" | _], _}
    refute_received {:frame, _, %{"type" => "ask"}}
    ack_finish(peer, dir)
    kill(dir, "t123")
    await(fn -> saved(dir)["workspace"]["terminals"] == [] end)
  end

  @tag :tmp_dir
  test "named checks cannot run in a dirty worktree", %{tmp_dir: dir} do
    {session, peer, path, branch, pin} = real_merge(dir)
    File.write!(Path.join(path, "dirty"), "uncommitted")
    evidence = Path.join(dir, "checked")
    assert {:ok, _} = agent(session, "t123", ["done", "Ready", "touch '#{evidence}'"])
    list_pull(path, branch, [pull(branch, pin)])
    deliver(dir, "t123", "Merge checks require a clean worktree")
    refute File.exists?(evidence)
    refute_receive {:frame, ^peer, %{"type" => "ask"}}
  end

  @tag :tmp_dir
  test "no committed declaration means no install or fast-forward, even with a local declaration",
       %{tmp_dir: dir} do
    {session, peer, path, branch, pin} = real_merge(dir)
    base = git!(dir, ["rev-parse", "HEAD"])
    File.mkdir_p!(Path.join(dir, ".agents"))

    File.write!(
      Path.join(dir, ".agents/closeout.toml"),
      "target = 'test'\ninstall = 'touch installed'\n"
    )

    verify_declared_merge(session, peer, dir, path, branch, pin, nil)

    assert_receive {:frame, ^peer,
                    %{"type" => "finish", "outcome" => "merged", "commit" => ^pin} = finish},
                   1_000

    refute Map.has_key?(finish, "after_merge")
    refute File.exists?(Path.join(dir, "installed"))
    assert git!(dir, ["rev-parse", "HEAD"]) == base
    ack_finish(peer, dir)
    kill(dir, "t123")
    await(fn -> not File.exists?(path) end)
  end

  @tag :tmp_dir
  test "a check timeout tells the lead which command failed and shows its output tail", %{
    tmp_dir: dir
  } do
    {session, peer, path, branch, pin} = real_merge(dir, shell_timeout: 200)
    check = "printf '%0600d last message\\n' 0; sleep 5"
    assert {:ok, _} = agent(session, "t123", ["done", "Ready", check])
    list_pull(path, branch, [pull(branch, pin)])
    notice = deliver(dir, "t123", "timed out")
    assert notice =~ "sleep 5"
    assert notice =~ "last message Return to build"
    refute notice =~ String.duplicate("0", 550)
    refute_receive {:frame, ^peer, %{"type" => "ask"}}
  end

  @tag :tmp_dir
  test "install fast-forwards without touching unrelated local Docket records", %{tmp_dir: dir} do
    {session, peer, path, branch, pin} = real_merge(dir)
    ticket = Path.join(dir, "tickets/other.md")
    build = Path.join(dir, "builds/other/report.md")
    ticket_text = "uncommitted ticket update\n\n"
    build_text = "untracked build report\n"
    File.write!(ticket, ticket_text)
    File.mkdir_p!(Path.dirname(build))
    File.write!(build, build_text)

    command = "touch installed"
    merged = verify_declared_merge(session, peer, dir, path, branch, pin, command)
    # Docket refuses the records merge; install still fast-forwards without
    # touching either local record.
    {_tree, _forge, pull} = open_records(dir)
    ask = records_ask(peer, pull["headRefOid"])

    incoming(session, peer, %{
      "type" => "refusal",
      "id" => ask,
      "code" => "not_allowed",
      "message" => "Records rejected."
    })

    records_view(dir, pull)

    assert_receive {:command, job, "gh", ["pr", "close", "8", "--repo", "github.com/acme/app"],
                    ^dir}

    reply(job, {:ok, ""})

    assert_receive {:frame, ^peer,
                    %{
                      "type" => "finish",
                      "outcome" => "merged",
                      "commit" => ^pin,
                      "after_merge" => [^command]
                    }},
                   1_000

    assert git!(dir, ["rev-parse", "HEAD"]) == merged
    assert File.exists?(Path.join(dir, "installed"))
    assert File.read!(ticket) == ticket_text
    assert File.read!(build) == build_text
    ack_finish(peer, dir)
    kill(dir, "t123")
    await(fn -> not File.exists?(path) end)
  end

  @tag :tmp_dir
  test "Git refuses an install fast-forward that would overwrite a local change", %{tmp_dir: dir} do
    {session, peer, path, branch, _pin} = real_merge(dir)
    File.write!(Path.join(path, "tickets/other.md"), "incoming ticket update\n")
    git!(path, ["commit", "-am", "incoming ticket update"])
    pin = git!(path, ["rev-parse", "HEAD"])
    base = git!(dir, ["rev-parse", "HEAD"])
    ticket = Path.join(dir, "tickets/other.md")
    local = "uncommitted ticket update\n\n"
    File.write!(ticket, local)

    verify_declared_merge(session, peer, dir, path, branch, pin, "touch installed")
    failed_install(peer, dir, path, pin, "would be overwritten by merge:\n\ttickets/other.md")
    assert git!(dir, ["rev-parse", "HEAD"]) == base
    refute File.exists?(Path.join(dir, "installed"))
    assert File.read!(ticket) == local
  end

  @tag :tmp_dir
  test "install does not run or move main when main cannot fast-forward", %{tmp_dir: dir} do
    {session, peer, path, branch, pin} = real_merge(dir)
    {ask, merged} = declared_merge(session, peer, dir, path, branch, pin, "touch installed")
    git!(dir, ["commit", "--allow-empty", "-m", "diverged main"])
    previous = git!(dir, ["rev-parse", "HEAD"])
    verified_pull(session, peer, path, branch, pin, ask, merged)
    failed_install(peer, dir, path, pin, "fast-forward")
    refute File.exists?(Path.join(dir, "installed"))
    assert git!(dir, ["rev-parse", "HEAD"]) == previous
  end

  @tag :tmp_dir
  test "a failing install reports its exit, not after_merge, and the worktree is removed", %{
    tmp_dir: dir
  } do
    {session, peer, path, branch, pin} = real_merge(dir)
    command = "printf 'install log'; exit 7"
    merged = verify_declared_merge(session, peer, dir, path, branch, pin, command)
    failed_install(peer, dir, path, pin, "failed (7). install log")
    assert git!(dir, ["rev-parse", "HEAD"]) == merged
  end

  @tag :tmp_dir
  test "an install timeout reports failure without attesting to the command", %{tmp_dir: dir} do
    {session, peer, path, branch, pin} = real_merge(dir, shell_timeout: 200)
    verify_declared_merge(session, peer, dir, path, branch, pin, "printf 'install log'; sleep 5")
    failed_install(peer, dir, path, pin, "timed out. install log")
  end

  @tag :tmp_dir
  test "restart fails an install whose result was not saved rather than executing it twice", %{
    tmp_dir: dir
  } do
    {session, peer, path, branch, pin} = real_merge(dir, hold_shell_result: true)
    command = "echo once >> installed"
    verify_declared_merge(session, peer, dir, path, branch, pin, command)
    assert_receive {:shell_result, worker, {:ok, _}}, 1_000
    crash(session)
    send(worker, :release_shell_result)
    {_, peer} = start_runner(dir, real_git: true)
    failed_install(peer, dir, path, pin, "result is unknown; Foreman did not retry it")
    assert File.read!(Path.join(dir, "installed")) == "once\n"
  end

  @tag :tmp_dir
  test "a refused finish runs the missing command without repeating the saved install", %{
    tmp_dir: dir
  } do
    opts = [real_git: true]
    {session, peer, path, branch, pin} = real_merge(dir, opts)
    install = "echo install >> installed"
    missing = "git rev-parse HEAD >> installed"
    merged = verify_declared_merge(session, peer, dir, path, branch, pin, install)

    assert_receive {:frame, ^peer,
                    %{"type" => "finish", "id" => id, "after_merge" => [^install]} = finish},
                   1_000

    crash(session)
    {session, peer} = start_runner(dir, opts ++ [handler: {RefusalCheckpoint, self()}])
    assert_receive {:frame, ^peer, ^finish}, 1_000
    missing_lines(session, peer, finish, [missing])
    assert_receive :saved_refusal
    assert saved(dir)["status"] == "working"
    assert File.read!(Path.join(dir, "installed")) == "install\n"
    crash(session)
    {session, peer} = start_runner(dir, opts)

    assert_receive {:frame, ^peer,
                    %{
                      "type" => "finish",
                      "id" => corrected,
                      "commit" => ^pin,
                      "after_merge" => [^install, ^missing]
                    } = retry},
                   1_000

    assert corrected != id
    missing_lines(session, peer, finish, [missing])
    crash(session)
    {session, peer} = start_runner(dir, opts)
    assert_receive {:frame, ^peer, ^retry}, 1_000
    assert saved(dir)["status"] == "working"
    assert File.read!(Path.join(dir, "installed")) == "install\n#{merged}\n"
    incoming(session, peer, %{"type" => "ack", "id" => corrected})
    kill(dir, "t123")
    await(fn -> saved(dir)["status"] == "finished" and not File.exists?(path) end)
  end

  @tag :tmp_dir
  test "an empty first attestation allows two correction rounds, but never a third",
       %{tmp_dir: dir} do
    {session, peer, path, branch, pin} = real_merge(dir)
    merged = verify_declared_merge(session, peer, dir, path, branch, pin, nil)
    first = finish_frame(peer)
    refute Map.has_key?(first, "after_merge")
    one = "git rev-parse HEAD >> installed"
    two = "echo two >> installed"
    three = "echo three >> installed"

    missing_lines(session, peer, first, [one, two])
    second = finish_frame(peer)
    assert %{"commit" => ^pin, "after_merge" => [^one, ^two]} = second
    missing_lines(session, peer, second, [three])
    third = finish_frame(peer)
    assert %{"commit" => ^pin, "after_merge" => [^one, ^two, ^three]} = third
    assert Enum.uniq(for finish <- [first, second, third], do: finish["id"]) |> length() == 3

    fourth_step = "echo do-not-run >> installed"
    missing_lines(session, peer, third, [fourth_step])
    question = closeout_question(peer)
    assert question["content"]["text"] =~ "after two corrections"
    assert question["content"]["text"] =~ fourth_step
    fail_after_question(session, peer, dir, path, pin, question, "withdrawn")
    assert File.read!(Path.join(dir, "installed")) == "#{merged}\ntwo\nthree\n"
  end

  for source <- [:install, :correction] do
    @tag :tmp_dir
    test "a refusal naming a command already run by #{source} does not start another correction",
         %{tmp_dir: dir} do
      {session, peer, path, branch, pin} = real_merge(dir)
      command = "echo once >> installed"
      install = if unquote(source) == :install, do: " #{command} "
      verify_declared_merge(session, peer, dir, path, branch, pin, install)
      first = finish_frame(peer)

      latest =
        if unquote(source) == :correction do
          missing_lines(session, peer, first, [command])
          finish_frame(peer)
        else
          first
        end

      missing_lines(session, peer, latest, [command, "echo do-not-run >> installed"])
      question = closeout_question(peer)
      assert question["content"]["text"] =~ "already accounted for"
      assert question["content"]["text"] =~ command
      fail_after_question(session, peer, dir, path, pin, question, "unanswered")
      assert File.read!(Path.join(dir, "installed")) == "once\n"
    end
  end

  @tag :tmp_dir
  test "a failed correction asks the run owner once, survives reconnect, then finishes failed", %{
    tmp_dir: dir
  } do
    {session, peer, path, branch, pin} = real_merge(dir)
    install = "echo install >> installed"
    verify_declared_merge(session, peer, dir, path, branch, pin, install)
    first = finish_frame(peer)
    failing = "echo failure >> installed; printf '%0600d last line\\n' 0; exit 7"
    missing_lines(session, peer, first, [failing, "echo later >> installed"])
    question = closeout_question(peer)
    reason = question["content"]["text"]

    assert reason =~
             "test-1 merged, but this step did not finish: #{inspect(failing)}. It failed (exit 7)."

    assert reason =~
             "Required after-merge commands not reported.\nmissing: #{JSON.encode!(failing)}"

    assert reason =~ "Foreman will not try it again by itself.\n\nEnd of output:\n"
    assert String.ends_with?(reason, "last line")
    refute reason =~ String.duplicate("0", 550)
    assert saved(dir)["status"] == "waiting"
    refute_received {:frame, ^peer, %{"type" => "finish"}}

    crash(session)
    {session, peer} = start_runner(dir, real_git: true)
    assert_receive {:frame, ^peer, ^question}
    incoming(session, peer, %{"type" => "ack", "id" => question["id"]})
    await(fn -> saved(dir)["outbox"] == [] end)
    crash(session)
    {session, peer} = start_runner(dir, real_git: true)
    refute_received {:frame, ^peer, %{"type" => "ask"}}
    fail_after_question(session, peer, dir, path, pin, question, "answered")
    assert File.read!(Path.join(dir, "installed")) == "install\nfailure\n"
  end

  @tag :tmp_dir
  test "a missing command that times out is not retried", %{tmp_dir: dir} do
    {session, peer, path, branch, pin} = real_merge(dir, shell_timeout: 200)
    verify_declared_merge(session, peer, dir, path, branch, pin, nil)

    missing_lines(session, peer, finish_frame(peer), [
      "echo once >> installed; printf 'still working'; sleep 5"
    ])

    question = closeout_question(peer)
    assert question["content"]["text"] =~ "It ran out of time after 30 minutes."
    assert String.ends_with?(question["content"]["text"], "still working")
    fail_after_question(session, peer, dir, path, pin, question, "unanswered")
    assert File.read!(Path.join(dir, "installed")) == "once\n"
  end

  @tag :tmp_dir
  test "restart during the missing command reports an unknown result without stopping or rerunning it",
       %{tmp_dir: dir} do
    {session, peer, path, branch, pin} =
      real_merge(dir, hold_shell_result: true, shell_timeout: 4_000)

    verify_declared_merge(session, peer, dir, path, branch, pin, nil)
    assert {_, 0} = System.cmd("mkfifo", [Path.join(dir, "gate")])
    missing = "echo started >> installed; read result < gate; echo finished >> installed"
    missing_lines(session, peer, finish_frame(peer), [missing])
    await(fn -> File.read(Path.join(dir, "installed")) == {:ok, "started\n"} end)
    crash(session)
    {session, peer} = start_runner(dir, real_git: true)
    question = closeout_question(peer)

    assert question["content"]["text"] =~
             "Foreman was interrupted while it ran, so the result is unknown."

    assert question["content"]["text"] =~
             "Required after-merge commands not reported.\nmissing: #{JSON.encode!(missing)}"

    assert {_, 0} = System.cmd("timeout", ["2", "sh", "-c", "echo continue > gate"], cd: dir)
    assert_receive {:shell_result, worker, {:ok, _}}, 1_000
    send(worker, :release_shell_result)
    fail_after_question(session, peer, dir, path, pin, question, "unanswered")
    assert File.read!(Path.join(dir, "installed")) == "started\nfinished\n"
  end

  @tag :tmp_dir
  test "an unrelated refusal stays open and never runs prose or resends with a different ID", %{
    tmp_dir: dir
  } do
    {session, peer, path, branch, pin} = real_merge(dir)
    verify_declared_merge(session, peer, dir, path, branch, pin, nil)
    first = finish_frame(peer)

    incoming(session, peer, %{
      "type" => "refusal",
      "id" => first["id"],
      "code" => "not_allowed",
      "message" => ~s(Docket did not approve this head. "echo do-not-run >> installed")
    })

    await(fn -> saved(dir)["refusals"] != [] end)
    crash(session)
    {session, peer} = start_runner(dir, real_git: true)
    stop(session, peer)
    refute_received {:frame, ^peer, %{"type" => "finish"}}
    refute_received {:command, _, "hc", ["kill" | _], _}
    refute File.exists?(Path.join(dir, "installed"))
    assert File.exists?(path)
    assert saved(dir)["status"] == "stopping"
  end

  defp closeout_question(peer) do
    assert_receive {:frame, ^peer,
                    %{
                      "type" => "ask",
                      "kind" => "question",
                      "run" => "run-1",
                      "id" => id,
                      "ask" => id,
                      "content" => %{
                        "title" => "A step after the merge could not be finished",
                        "text" => _
                      }
                    } = question},
                   1_000

    refute Map.has_key?(question["content"], "options")
    question
  end

  defp fail_after_question(session, peer, dir, path, pin, question, outcome) do
    refute_received {:frame, ^peer, %{"type" => "finish"}}
    answer_merge(session, peer, question["ask"], outcome, id: "d-closeout-answer", commit: nil)
    failed = finish_frame(peer)
    reason = question["content"]["text"]
    assert %{"outcome" => "failed", "commit" => ^pin, "summary" => ^reason} = failed
    refute Map.has_key?(failed, "after_merge")
    assert saved(dir)["status"] == "working"
    refute_received {:frame, ^peer, %{"type" => "ask"}}
    crash(session)
    {session, peer} = start_runner(dir, real_git: true)
    assert_receive {:frame, ^peer, ^failed}, 1_000
    incoming(session, peer, %{"type" => "ack", "id" => failed["id"]})
    kill(dir, "t123")
    await(fn -> saved(dir)["status"] == "finished" and not File.exists?(path) end)
  end

  defp finish_frame(peer) do
    assert_receive {:frame, ^peer, %{"type" => "finish"} = finish}, 1_000
    finish
  end

  defp missing_lines(session, peer, frame, commands) do
    suffix = Enum.map_join(commands, "\n", &("missing: " <> JSON.encode!(&1)))

    incoming(session, peer, %{
      "type" => "refusal",
      "id" => frame["id"],
      "code" => "not_allowed",
      "message" => "Required after-merge commands not reported.\n" <> suffix
    })
  end

  @tag :tmp_dir
  test "approval dispatches one pinned merge, then checks GitHub before finishing", %{
    tmp_dir: dir
  } do
    {session, peer, path, branch, ask} = waiting_merge(dir)
    answer_merge(session, peer, ask, "approved")
    view_pull(path, pull(branch))
    local_head(path, branch, @pin)
    merge_command(path, {:ok, ""})
    refute_received {:frame, ^peer, %{"type" => "finish"}}
    view_pull(path, pull(branch, @pin, "MERGED"))
    merged_finish(peer, dir)
  end

  @tag :tmp_dir
  @tag capture_log: true
  test "a timed-out PUT uses read-back only", %{tmp_dir: dir} do
    {session, peer, path, branch, ask} = waiting_merge(dir, retry_interval: 25)
    answer_merge(session, peer, ask, "approved")
    view_pull(path, pull(branch))
    local_head(path, branch, @pin)
    merge_command(path, {:error, :timeout, ""})
    view_pull(path, pull(branch))
    view_pull(path, pull(branch, @pin, "MERGED"))
    merged_finish(peer, dir)
    refute_received {:command, _, "gh", ["api" | _], _}
  end

  for outcome <- ~w(answered withdrawn) do
    @tag :tmp_dir
    test "#{outcome} releases the root worker without merging", %{tmp_dir: dir} do
      {session, peer, _path, _branch, ask} = waiting_merge(dir)
      answer_merge(session, peer, ask, unquote(outcome))
      deliver(dir, "t123", "Merge approval ended with #{unquote(outcome)}")
      refute_received {:command, _, "gh", _, _}
      refute_received {:frame, ^peer, %{"type" => "finish"}}
    end
  end

  @tag :tmp_dir
  test "a sent-back answer must match the old pin and does not invent a retry route", %{
    tmp_dir: dir
  } do
    {session, peer, _path, _branch, ask} = waiting_merge(dir)

    answer_merge(session, peer, ask, "unanswered",
      id: "d-other-head",
      commit: String.duplicate("b", 40)
    )

    assert saved(dir)["status"] == "waiting"
    answer_merge(session, peer, ask, "unanswered")
    deliver(dir, "t123", "The blueprint does not name a single retry stage.")
    assert saved(dir)["stage"] == ["handoff"]
    refute_received {:command, _, "gh", _, _}
  end

  for outcome <- ~w(out_of_date approved) do
    @tag :tmp_dir
    test "a changed head at #{outcome} needs a new ask", %{tmp_dir: dir} do
      {session, peer, path, branch, ask} = waiting_merge(dir)
      new_head = String.duplicate("b", 40)
      answer_merge(session, peer, ask, unquote(outcome))
      view_pull(path, pull(branch, new_head))
      local_head(path, branch, new_head)
      new_ask = merge_ask(peer, new_head)
      assert new_ask != ask
      refute_received {:command, _, "gh", ["api" | _], _}
    end
  end

  @tag :tmp_dir
  test "a changed remote head not present in the run's worktree returns to the agent", %{
    tmp_dir: dir
  } do
    {session, peer, path, branch, ask} = waiting_merge(dir)
    answer_merge(session, peer, ask, "out_of_date")
    view_pull(path, pull(branch, String.duplicate("b", 40)))
    local_head(path, branch, @pin)
    deliver(dir, "t123", "does not match the run's worktree HEAD")
    refute_received {:frame, ^peer, %{"type" => "ask"}}
    refute_received {:command, _, "gh", ["api" | _], _}
  end

  @tag :tmp_dir
  test "a merged answer confirms the merge without dispatching a command", %{tmp_dir: dir} do
    {session, peer, path, branch, ask} = waiting_merge(dir)
    answer_merge(session, peer, ask, "merged")
    view_pull(path, pull(branch, @pin, "MERGED"))
    merged_finish(peer, dir)
    refute_received {:command, _, "gh", ["api" | _], _}
  end

  @tag :tmp_dir
  test "a merged answer alone never authorizes merging or finishing", %{tmp_dir: dir} do
    {session, peer, path, branch, ask} = waiting_merge(dir, retry_interval: 25)
    answer_merge(session, peer, ask, "merged")
    for _ <- 1..3, do: view_pull(path, pull(branch))
    deliver(dir, "t123", "GitHub did not yet confirm a merge of the approved head")
    refute_received {:command, _, "gh", ["api" | _], _}
    refute_received {:frame, ^peer, %{"type" => "finish"}}
  end

  @tag :tmp_dir
  test "a GitHub refusal returns to the root without finishing", %{tmp_dir: dir} do
    {session, peer, path, branch, ask} = waiting_merge(dir)
    answer_merge(session, peer, ask, "approved")
    view_pull(path, pull(branch))
    local_head(path, branch, @pin)
    merge_command(path, {:error, 1, "Checks have not passed (HTTP 405)"})
    deliver(dir, "t123", "Checks have not passed (HTTP 405)")
    refute_received {:frame, ^peer, %{"type" => "finish"}}
  end

  @tag :tmp_dir
  test "a head move at the write receives a 409 without a fallback merge", %{tmp_dir: dir} do
    {session, peer, path, branch, ask} = waiting_merge(dir)
    answer_merge(session, peer, ask, "approved")
    view_pull(path, pull(branch))
    local_head(path, branch, @pin)
    merge_command(path, {:error, 1, "Head changed (HTTP 409)"})
    deliver(dir, "t123", "Head changed (HTTP 409)")
    refute_received {:command, _, "gh", _, _}
    refute_received {:frame, ^peer, %{"type" => "finish"}}
  end

  for lag <- [:open, :missing_merge_commit] do
    @tag :tmp_dir
    test "a successful PUT waits for a definitive read after #{lag}", %{tmp_dir: dir} do
      {session, peer, path, branch, ask} = waiting_merge(dir, retry_interval: 25)
      answer_merge(session, peer, ask, "approved")
      view_pull(path, pull(branch))
      local_head(path, branch, @pin)
      merge_command(path, {:ok, ~s({"merged":true})})
      view_pull(path, lagging_pull(branch, unquote(lag)))
      refute_received {:frame, ^peer, %{"type" => "finish"}}
      view_pull(path, pull(branch, @pin, "MERGED"))
      merged_finish(peer, dir)
      refute_received {:command, _, "gh", ["api" | _], _}
    end
  end

  @tag :tmp_dir
  test "a persistently open readback returns control and a new done asks again", %{tmp_dir: dir} do
    {session, peer, path, branch, ask} = waiting_merge(dir, retry_interval: 25)
    answer_merge(session, peer, ask, "approved")
    view_pull(path, pull(branch))
    local_head(path, branch, @pin)
    merge_command(path, {:ok, ~s({"merged":true})})
    for _ <- 1..3, do: view_pull(path, pull(branch))
    deliver(dir, "t123", "GitHub did not yet confirm a merge of the approved head")
    refute_received {:command, _, "gh", _, _}
    refute_received {:frame, ^peer, %{"type" => "finish"}}
    await(fn -> saved(dir)["execution"]["notices"] == [] end)

    assert {:ok, _} = agent(session, "t123", ["done", "Ready to land"])
    view_pull(path, pull(branch))
    local_head(path, branch, @pin)
    next = merge_ask(peer, @pin, ask)
    refute_received {:command, _, "gh", ["api" | _], _}
    answer_merge(session, peer, next, "approved", id: "d-approved-again")
    view_pull(path, pull(branch))
    local_head(path, branch, @pin)
    merge_command(path, {:ok, ~s({"merged":true})})
    view_pull(path, pull(branch, @pin, "MERGED"))
    merged_finish(peer, dir)
  end

  @tag :tmp_dir
  test "root done verifies the approved PR after a failed command and a restart", %{tmp_dir: dir} do
    {session, peer, path, branch, ask} = waiting_merge(dir)
    answer_merge(session, peer, ask, "approved")
    view_pull(path, pull(branch))
    local_head(path, branch, @pin)
    merge_command(path, {:error, 1, "The connection was interrupted"})
    deliver(dir, "t123", "The connection was interrupted")
    await(fn -> saved(dir)["execution"]["notices"] == [] end)

    question = %{
      "title" => "Check",
      "text" => "Still on this branch?",
      "options" => [],
      "evidence" => []
    }

    assert {:ok, _} = agent(session, "t123", ["ask", "question", question])
    assert_receive {:frame, ^peer, %{"type" => "ask", "kind" => "question", "ask" => question_id}}
    answer_merge(session, peer, question_id, "answered", id: "d-question-answer", commit: nil)
    deliver(dir, "t123", "Owner question outcome: answered")
    await(fn -> saved(dir)["execution"]["notices"] == [] end)
    crash(session)

    {session, peer} = start_runner(dir)
    assert {:ok, _} = agent(session, "t123", ["done", "Ready to land"])
    view_pull(path, pull(branch, @pin, "MERGED"))
    merged_finish(peer, dir)
    refute_received {:command, _, "gh", ["api" | _], _}
    refute_received {:command, _, "git", _, _}
  end

  @tag :tmp_dir
  test "a refusal of the merge ask unblocks the root without granting approval", %{tmp_dir: dir} do
    {session, peer, _path, _branch, ask} = waiting_merge(dir)

    incoming(session, peer, %{
      "type" => "refusal",
      "id" => ask,
      "code" => "out_of_date",
      "message" => "Cannot read the run's pull request: WrongPull."
    })

    notice = deliver(dir, "t123", "Docket refused the merge request (out_of_date)")
    assert notice =~ "Cannot read the run's pull request: WrongPull."
    assert notice =~ "If you ask the owner, quote Docket's message."
    await(fn -> saved(dir)["execution"]["notices"] == [] end)
    assert {:ok, _} = agent(session, "t123", ["done", "Retry from this exit"])
  end

  @tag :tmp_dir
  test "an approval for a different commit cannot authorize the open ask", %{tmp_dir: dir} do
    {session, peer, _path, _branch, ask} = waiting_merge(dir)
    answer_merge(session, peer, ask, "approved", commit: String.duplicate("b", 40))
    assert saved(dir)["status"] == "waiting"
    refute_received {:command, _, "gh", _, _}
    refute_received {:frame, ^peer, %{"type" => "finish"}}
  end

  for {git_status, outcome} <- [{0, :done}, {1, :notice}] do
    @tag :tmp_dir
    test "without a pull request, git ancestry yields #{outcome}", %{tmp_dir: dir} do
      {session, peer, path, branch} = enter_merge(dir)
      assert {:ok, _} = agent(session, "t123", ["done", "Nothing to merge"])
      discover_pulls(path, branch, [])
      ref = "refs/heads/#{branch}"

      assert_receive {:command, worker, "git",
                      ["--no-replace-objects", "merge-base", "--is-ancestor", ^ref, @pin], ^path}

      if unquote(git_status) == 0 do
        reply(worker, {:ok, ""})
        assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "done"}}
        kill(dir, "t123")
      else
        reply(worker, {:error, 1, ""})
        deliver(dir, "t123", "No open pull request was found")
        refute_received {:frame, ^peer, %{"type" => "finish"}}
      end

      refute_received {:frame, ^peer, %{"type" => "ask"}}
    end
  end

  @tag :tmp_dir
  test "a legacy run replays its unacknowledged merge request with the same pin after restart", %{
    tmp_dir: dir
  } do
    {session, _peer, path, branch, ask} = waiting_merge(dir)
    crash(session)
    legacy = update_in(saved(dir)["workspace"], &Map.delete(&1, "base_branch"))
    assert :ok = Runs.put(Path.join(dir, "runs"), legacy)
    {session, peer} = start_runner(dir)
    assert merge_ask(peer, @pin) == ask
    refute_received {:command, _, _, _, _}
    answer_merge(session, peer, ask, "approved")
    view_pull(path, pull(branch))
    local_head(path, branch, @pin)
    merge_command(path, {:ok, ""})
    view_pull(path, pull(branch, @pin, "MERGED"))
    merged_finish(peer, dir)
  end

  @tag :tmp_dir
  test "a persisted approval resumes after restart without another answer", %{tmp_dir: dir} do
    {session, peer, path, branch, ask} = waiting_merge(dir)
    answer_merge(session, peer, ask, "approved", id: "d-checkpoint")
    crash(session)

    {_session, peer} = start_runner(dir)
    view_pull(path, pull(branch))
    local_head(path, branch, @pin)
    merge_command(path, {:ok, ""})
    view_pull(path, pull(branch, @pin, "MERGED"))
    merged_finish(peer, dir)
    refute_received {:frame, ^peer, %{"type" => "ask"}}
  end

  @tag :tmp_dir
  test "restart after dispatch retries a lagging read without replaying the merge", %{
    tmp_dir: dir
  } do
    {session, peer, path, branch, ask} = waiting_merge(dir)
    answer_merge(session, peer, ask, "approved")
    view_pull(path, pull(branch))
    local_head(path, branch, @pin)
    merge_command(path, {:ok, ""})
    worker = view_command(path)
    crash(session)

    {_session, peer} = start_runner(dir, retry_interval: 25)
    merged = pull(branch, @pin, "MERGED")
    reply(worker, {:ok, JSON.encode!(merged)})
    view_pull(path, pull(branch))
    refute_received {:frame, ^peer, %{"type" => "finish"}}
    view_pull(path, merged)
    merged_finish(peer, dir)
    refute_received {:command, _, "gh", ["api" | _], _}
  end

  @tag :tmp_dir
  test "stop while waiting cancels the ask and a late approval cannot merge", %{tmp_dir: dir} do
    {session, peer, _path, _branch, ask} = waiting_merge(dir)
    stop(session, peer)
    answer_merge(session, peer, ask, "approved")
    kill(dir, "t123")
    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "stopped"}}
    refute_received {:command, _, "gh", _, _}
  end

  @tag :tmp_dir
  test "stop before dispatch prevents an approved merge", %{tmp_dir: dir} do
    {session, peer, path, branch, ask} = waiting_merge(dir)
    answer_merge(session, peer, ask, "approved")
    worker = view_command(path)
    stop(session, peer)
    reply(worker, {:ok, JSON.encode!(pull(branch))})
    local_head(path, branch, @pin)
    kill(dir, "t123")
    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "stopped"}}
    refute_received {:command, _, "gh", ["api" | _], _}
  end

  @tag :tmp_dir
  test "a restart honors stopping in Docket's hello before resuming a saved approval", %{
    tmp_dir: dir
  } do
    {session, peer, _path, _branch, ask} = waiting_merge(dir)
    answer_merge(session, peer, ask, "approved", id: "d-checkpoint")
    crash(session)

    {_session, peer} =
      start_runner(dir,
        peer_runs: [%{"run" => "run-1", "ticket" => "test-1", "state" => "stopping"}]
      )

    kill(dir, "t123")
    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "stopped"}}
    refute_received {:command, _, "gh", _, _}
  end

  @tag :tmp_dir
  test "stop after dispatch reports stopped if the write was refused", %{tmp_dir: dir} do
    {session, peer, path, branch, ask} = waiting_merge(dir)
    answer_merge(session, peer, ask, "approved")
    view_pull(path, pull(branch))
    local_head(path, branch, @pin)
    worker = view_merge_command(path)
    stop(session, peer)
    reply(worker, {:error, 1, "Not mergeable (HTTP 405)"})
    kill(dir, "t123")
    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "stopped"}}
    refute_received {:command, _, "gh", _, _}
  end

  @tag :tmp_dir
  test "stop after dispatch reports a verified merge instead of claiming it was cancelled", %{
    tmp_dir: dir
  } do
    {session, peer, path, branch, ask} = waiting_merge(dir)
    answer_merge(session, peer, ask, "approved")
    view_pull(path, pull(branch))
    local_head(path, branch, @pin)
    worker = view_merge_command(path)
    stop(session, peer)
    reply(worker, {:ok, ""})
    view_pull(path, pull(branch, @pin, "MERGED"))
    merged_finish(peer, dir)
  end

  @tag :tmp_dir
  test "only the active root worker at a factory exit can start merge discovery", %{tmp_dir: dir} do
    {:ok, factory} = FactorySpec.load(@factory)
    {session, peer} = start_runner(dir, factory: factory)
    start_agent(session, peer, dir)
    start_child(session, "t123", "t124")

    assert {:error, "Only the active root worker can finish the run."} =
             agent(session, "t123", ["done", "Parent cannot skip the child"])

    assert {:error, "Only the active root worker can finish the run."} =
             Session.root_done(session, "t124", "Child cannot merge")

    assert {:error, "This terminal does not belong to a run."} =
             agent(session, "t666", ["done", "Not in the run"])

    refute_received {:command, _, "gh", _, _}
    refute_received {:frame, ^peer, %{"type" => "ask"}}
  end

  @tag :tmp_dir
  test "restart adopts a launched child once and keeps its result across interrupted cleanup", %{
    tmp_dir: dir
  } do
    {:ok, factory} = FactorySpec.load(@factory)
    {session, peer} = start_runner(dir, factory: factory)
    start_agent(session, peer, dir)
    {worker, args} = launch_command()
    name = option(args, "--name")
    path = option(args, "--cwd")
    crash(session)

    {session, _peer} = start_runner(dir, factory: factory)
    reply(worker, live_terminal(args, "t124"))
    lookup(dir, name, path, ["t124"])
    assert {:ok, %{"child" => true}} = await_terminal(session, "t124")
    assert {:ok, _} = agent(session, "t124", ["done", "Result survives"])
    assert_receive {:command, worker, "hc", ["kill", "--json", "t124"], ^dir}
    crash(session)

    {session, _peer} = start_runner(dir, factory: factory)
    reply(worker, {:ok, "{}"})
    kill(dir, "t124")
    assert_receive {:command, worker, "hc", ["send", "--json", "t123", text], ^dir}
    assert text =~ "Result survives"
    crash(session)

    {_session, _peer} = start_runner(dir, factory: factory)
    reply(worker, {:ok, "{}"})
    reminder = deliver(dir, "t123", "Result survives")

    assert reminder ==
             String.replace_prefix(text, "Foreman notice", "Reminder of the same notice")

    await(fn -> saved(dir)["execution"]["notices"] == [] end)
    refute_received {:command, _, "hc", ["run" | _], _}
  end

  @tag :tmp_dir
  test "an interrupted launch with no recoverable child is never relaunched", %{tmp_dir: dir} do
    {:ok, factory} = FactorySpec.load(@factory)
    {session, peer} = start_runner(dir, factory: factory)
    start_agent(session, peer, dir)
    {worker, args} = launch_command()
    crash(session)

    {_session, peer} = start_runner(dir, factory: factory)
    reply(worker, {:error, 1, "client interrupted"})
    lookup(dir, option(args, "--name"), option(args, "--cwd"), [])
    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "failed"}}
    lookup(dir, option(args, "--name"), option(args, "--cwd"), [])
    kill(dir, "t123")
    await(fn -> saved(dir)["workspace"]["terminals"] == [] end)
    refute_received {:command, _, "hc", ["run" | _], _}
  end

  @tag :tmp_dir
  test "stop while a child is starting ends its terminal after the launch returns", %{
    tmp_dir: dir
  } do
    {:ok, factory} = FactorySpec.load(@factory)
    {session, peer} = start_runner(dir, factory: factory)
    start_agent(session, peer, dir)
    {worker, args} = launch_command()
    stop(session, peer)
    reply(worker, live_terminal(args, "t124"))
    kill(dir, "t124")
    kill(dir, "t123")
    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "stopped"}}
    refute_received {:command, _, "hc", ["run" | _], _}
  end

  @tag :tmp_dir
  test "a child spawn failure fails the run and ends the parent without rolling back the workspace",
       %{tmp_dir: dir} do
    {:ok, factory} = FactorySpec.load(@factory)
    {session, peer} = start_runner(dir, factory: factory)
    start_agent(session, peer, dir)
    {worker, args} = launch_command()
    reply(worker, {:error, 1, "spawn_failed: missing child agent"})

    assert_receive {:frame, ^peer,
                    %{"type" => "finish", "outcome" => "failed", "summary" => summary}}

    assert summary =~ "missing child agent"
    lookup(dir, option(args, "--name"), option(args, "--cwd"), [])
    kill(dir, "t123")
    await(fn -> saved(dir)["workspace"]["terminals"] == [] end)
    refute_received {:command, _, "git", _, _}
  end

  for end_run <- [:stop, :finish] do
    @tag :tmp_dir
    test "#{end_run} ends a live child and its parent", %{tmp_dir: dir} do
      {:ok, factory} = FactorySpec.load(@factory)
      {session, peer} = start_runner(dir, factory: factory)
      start_agent(session, peer, dir)
      start_child(session, "t123", "t124")

      case unquote(end_run) do
        :stop ->
          stop(session, peer)

        :finish ->
          frame = %{
            "type" => "finish",
            "run" => "run-1",
            "outcome" => "failed",
            "summary" => "Aborted by Foreman."
          }

          assert {:ok, _} = Session.request(session, {:send, :foreman, frame})
      end

      kill(dir, "t124")
      kill(dir, "t123")
      outcome = if unquote(end_run) == :stop, do: "stopped", else: "failed"
      assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => ^outcome}}
      await(fn -> saved(dir)["workspace"]["terminals"] == [] end)
    end
  end

  @tag :tmp_dir
  test "a child asks its lead and gets a saved reply without sending Docket a frame", %{
    tmp_dir: dir
  } do
    {:ok, factory} = FactorySpec.load(@factory)
    {session, peer} = start_runner(dir, factory: factory)
    start_agent(session, peer, dir)
    start_child(session, "t123", "t124")

    assert {:error, "Only the active child worker can ask its lead."} =
             lead_cli(session, "t123", ["ask-lead", "Can I ask myself?"])

    assert {:ok, "Question recorded. You can keep working."} =
             lead_cli(session, "t124", ["ask-lead", "Where do the pictures go?\nWhich branch?"])

    assert_receive {:command, worker, "hc", ["send", "--json", "t123", question], ^dir}
    assert [_, id] = Regex.run(~r/answer-child ([a-z0-9-]+)/, question)
    assert question =~ ~s(Where do the pictures go?\\nWhich branch?)
    assert saved(dir)["status"] == "working"
    refute_received {:frame, ^peer, %{"type" => "ask"}}
    crash(session)

    {session, _peer} = start_runner(dir, factory: factory)
    reply(worker, {:ok, "{}"})
    assert_same_reminder(dir, "t123", question)
    await(fn -> saved(dir)["execution"]["notices"] == [] end)
    crash(session)

    {session, peer} = start_runner(dir, factory: factory)

    assert {:error, "There is no open child question with that ID for this terminal."} =
             lead_cli(session, "t123", ["answer-child", "wrong-id", "Here."])

    assert {:error, "There is no open child question with that ID for this terminal."} =
             lead_cli(session, "t124", ["answer-child", id, "I can answer myself."])

    assert {:ok, "Answer recorded."} =
             lead_cli(session, "t123", ["answer-child", id, "Use the pr-assets branch."])

    assert_receive {:command, worker, "hc", ["send", "--json", "t124", answer], ^dir}
    assert answer =~ "Use the pr-assets branch."
    refute_received {:frame, ^peer, %{"type" => "answer"}}
    crash(session)

    {session, _peer} = start_runner(dir, factory: factory)
    reply(worker, {:ok, "{}"})
    assert_same_reminder(dir, "t124", answer)
    await(fn -> saved(dir)["execution"]["notices"] == [] end)
    crash(session)

    {session, peer} = start_runner(dir, factory: factory)

    assert {:error, "There is no open child question with that ID for this terminal."} =
             lead_cli(session, "t123", ["answer-child", id, "Not again."])

    refute_received {:command, _, "hc", ["send" | _], _}
    refute_received {:frame, ^peer, %{"type" => "ask"}}
    refute_received {:frame, ^peer, %{"type" => "answer"}}
  end

  @tag :tmp_dir
  test "a grandchild asks its own lead and can finish with an unanswered question", %{
    tmp_dir: dir
  } do
    {session, peer} = start_runner(dir, factory: nested_factory())
    start_agent(session, peer, dir)
    assert {:ok, _} = agent(session, "t123", ["stage", "build"])
    start_child(session, "t123", "t124")
    assert {:ok, _} = agent(session, "t124", ["ask-lead", "Where do I publish?"])
    assert_receive {:command, worker, "hc", ["send", "--json", "t123", text], ^dir}
    assert text =~ "Where do I publish?"
    assert {:ok, _} = agent(session, "t124", ["stage", "build/work"])
    assert {:ok, _} = agent(session, "t124", ["stage", "build/review"])
    reply(worker, {:ok, "{}"})
    start_child(session, "t124", "t125")

    assert {:ok, _} = agent(session, "t125", ["ask-lead", "Which files do I review?"])
    id = lead_question_id(dir, "t124", "Which files do I review?")

    assert {:error, "Your lead already has an open question from you."} =
             agent(session, "t125", ["ask-lead", "And which checks?"])

    assert {:error, "There is no open child question with that ID for this terminal."} =
             agent(session, "t123", ["answer-child", id, "Wrong lead"])

    # A real owner choice is still allowed while the local question is open.
    ask = ask_question(session, peer, "t125")
    answer_merge(session, peer, ask, "answered", id: "d-owner-choice", commit: nil)
    deliver(dir, "t125", "Owner question outcome: answered")
    await(fn -> saved(dir)["execution"]["notices"] == [] end)

    assert {:ok, "Child result recorded."} = agent(session, "t125", ["done", "Review complete"])
    kill(dir, "t125")
    deliver(dir, "t124", "Review complete")

    assert {:error, "There is no open child question with that ID for this terminal."} =
             agent(session, "t124", ["answer-child", id, "Too late"])
  end

  @tag :tmp_dir
  test "a saved owner answer reaches only the child that asked, with one notice ID across a restart",
       %{tmp_dir: dir} do
    {:ok, factory} = FactorySpec.load(@factory)
    {session, peer} = start_runner(dir, factory: factory)
    start_agent(session, peer, dir)
    start_child(session, "t123", "t124")

    assert {:ok, _} =
             agent(session, "t124", [
               "ask",
               "question",
               %{"title" => "Pick", "text" => "What should I do?"}
             ])

    assert_receive {:frame, ^peer, %{"type" => "ask", "id" => ask_frame, "ask" => ask}}
    incoming(session, peer, %{"type" => "ack", "id" => ask_frame})

    answer = %{
      "type" => "answer",
      "id" => "d-answer",
      "run" => "run-1",
      "ask" => ask,
      "outcome" => "answered",
      "text" => "Keep it.\nThanks!"
    }

    incoming(session, peer, answer)
    assert_receive {:frame, ^peer, %{"type" => "ack", "id" => "d-answer"}}
    assert_receive {:command, worker, "hc", ["send", "--json", "t124", original], ^dir}
    assert original =~ "Owner question outcome: answered; text: \"Keep it.\\nThanks!\""
    crash(session)

    {session, peer} = start_runner(dir, factory: factory)
    incoming(session, peer, answer)
    assert_receive {:frame, ^peer, %{"type" => "ack", "id" => "d-answer"}}
    reply(worker, {:ok, "{}"})
    reminder = deliver(dir, "t124", "Owner question outcome: answered")

    assert reminder ==
             String.replace_prefix(original, "Foreman notice", "Reminder of the same notice")

    await(fn -> saved(dir)["execution"]["notices"] == [] end)
    incoming(session, peer, answer)
    assert_receive {:frame, ^peer, %{"type" => "ack", "id" => "d-answer"}}
    refute_received {:command, _, "hc", ["send" | _], _}
  end

  for action <- [:continue, :stop] do
    @tag :tmp_dir
    test "a child can #{action} after a set-aside question survives restart and replay", %{
      tmp_dir: dir
    } do
      factory = nested_factory()
      {session, peer} = start_runner(dir, factory: factory)
      start_agent(session, peer, dir)
      assert {:ok, _} = agent(session, "t123", ["stage", "build"])
      start_child(session, "t123", "t124")
      ask = ask_question(session, peer, "t124", ack?: false)
      detail = if unquote(action) == :continue, do: "Not deciding this now.\nThanks."
      answer = unanswered(ask, detail, nil)
      checkpoint(session, peer, answer)
      refute_received {:command, _, "hc", ["send" | _], _}

      {session, peer} = start_runner(dir, factory: factory)
      replay_answer(session, peer, answer)
      text = deliver(dir, "t124", "The owner set the question aside.")
      refute_received {:frame, ^peer, %{"type" => "ask", "ask" => ^ask}}
      assert text =~ ~s(Foreman notice "answer/#{ask}")
      assert text =~ "your recommendation"
      assert text =~ "stop"
      if detail, do: assert(text =~ JSON.encode!(detail))
      await(fn -> saved(dir)["execution"]["notices"] == [] end)
      GenServer.stop(session)
      {session, peer} = start_runner(dir, factory: factory)
      replay_answer(session, peer, answer)
      refute_received {:command, _, "hc", ["send" | _], _}

      case unquote(action) do
        :continue ->
          assert {:ok, _} = agent(session, "t124", ["stage", "build/work"])
          next = ask_question(session, peer, "t124")
          assert next != ask
          answer_merge(session, peer, next, "answered", id: "d-next", commit: nil)
          deliver(dir, "t124", "Owner question outcome: answered")
          await(fn -> saved(dir)["execution"]["notices"] == [] end)
          assert {:ok, _} = agent(session, "t124", ["stage", "build/review"])
          start_child(session, "t124", "t125")
          assert {:ok, _} = agent(session, "t125", ["done", "Reviewed"])
          kill(dir, "t125")
          deliver(dir, "t124", "Reviewed")
          await(fn -> saved(dir)["execution"]["notices"] == [] end)
          assert {:ok, "Child result recorded."} = agent(session, "t124", ["done", "Built"])
          kill(dir, "t124")
          deliver(dir, "t123", "Built")
          refute_received {:frame, ^peer, %{"type" => "finish"}}

        :stop ->
          assert {:ok, _} = agent(session, "t124", ["abort", "I cannot choose the wording."])

          assert_receive {:frame, ^peer,
                          %{
                            "type" => "finish",
                            "outcome" => "stopped",
                            "summary" => "I cannot choose the wording."
                          }}

          kill(dir, "t124")
          kill(dir, "t123")
          await(fn -> saved(dir)["workspace"]["terminals"] == [] end)
      end
    end
  end

  @tag :tmp_dir
  test "a sent-back pull restarts the blueprint's child stage at most once and needs a new ask",
       %{tmp_dir: dir} do
    factory = retry_factory("implementer")
    {session, peer} = start_runner(dir, factory: factory)
    start_agent(session, peer, dir)
    start_child(session, "t123", "t124")
    finish_build(session, peer, dir, "t124")
    workspace = saved(dir)["workspace"]
    %{"worktree" => path, "branch" => branch} = workspace
    discover_pull(path, branch)
    ask = merge_ask(peer, @pin)
    reason = "Sent back by the owner: Please fix the smoke test.\nChecks failed: smoke"
    answer = unanswered(ask, reason, @pin)
    checkpoint(session, peer, answer)

    {session, peer} = start_runner(dir, factory: factory)
    replay_answer(session, peer, answer)
    {worker, args} = launch_command()
    assert option(args, "--parent") == "t123"
    assert List.last(args) =~ "Initial stage: repair"
    assert List.last(args) =~ JSON.encode!(reason)
    reply(worker, live_terminal(args, "t126"))
    assert {:ok, %{"child" => true}} = await_terminal(session, "t126")
    GenServer.stop(session)
    {session, peer} = start_runner(dir, factory: factory)
    replay_answer(session, peer, answer)
    refute_received {:command, _, "hc", ["send" | _], _}
    refute_received {:command, _, "hc", ["run" | _], _}
    refute_received {:command, _, "gh", _, _}
    refute_received {:frame, ^peer, %{"type" => "finish"}}

    finish_build(session, peer, dir, "t126")
    new_head = String.duplicate("b", 40)
    discover_pulls(path, branch, [pull(branch, new_head)])
    local_head(path, branch, new_head)
    new_ask = merge_ask(peer, new_head, ask)
    answer_merge(session, peer, ask, "approved", id: "d-late-approval")
    assert saved(dir)["status"] == "waiting"
    assert Map.has_key?(saved(dir)["asks"], new_ask)
    refute_received {:command, _, "gh", ["api" | _], _}
  end

  @tag :tmp_dir
  test "a sent-back pull notifies the root if it owns the build stage", %{tmp_dir: dir} do
    factory = retry_factory("lead")
    {session, peer} = start_runner(dir, factory: factory)
    start_agent(session, peer, dir)
    assert {:ok, _} = agent(session, "t123", ["stage", "handoff"])
    assert {:ok, _} = agent(session, "t123", ["done", "Ready to land"])
    %{"worktree" => path, "branch" => branch} = saved(dir)["workspace"]
    discover_pull(path, branch)
    ask = merge_ask(peer, @pin)
    answer = unanswered(ask, "Fix the smoke test.", @pin)
    checkpoint(session, peer, answer)

    {session, peer} = start_runner(dir, factory: factory)
    replay_answer(session, peer, answer)
    text = deliver(dir, "t123", "Fix the smoke test.")
    assert text =~ "repair"
    await(fn -> saved(dir)["execution"]["notices"] == [] end)
    replay_answer(session, peer, answer)
    refute_received {:command, _, "hc", ["send" | _], _}

    assert {:error, "Done requires a factory exit."} =
             agent(session, "t123", ["done", "Cannot skip repair"])

    assert {:ok, _} = agent(session, "t123", ["stage", "handoff"])
    next = ask_question(session, peer, "t123")
    answer_merge(session, peer, next, "answered", id: "d-next", commit: nil)
    deliver(dir, "t123", "Owner question outcome: answered")
    await(fn -> saved(dir)["execution"]["notices"] == [] end)
    assert {:ok, _} = agent(session, "t123", ["done", "Nothing changed"])
    discover_pull(path, branch)
    deliver(dir, "t123", "The pull request is still at the sent-back head.")
    refute_received {:frame, ^peer, %{"type" => "ask", "kind" => "merge"}}
    refute_received {:command, _, "gh", ["api" | _], _}
  end

  @tag :tmp_dir
  test "a picture pick delivers the chosen option and not a second notice on replay", %{
    tmp_dir: dir
  } do
    {session, peer} = start_runner(dir)
    start_agent(session, peer, dir)

    assert {:ok, _} =
             agent(session, "t123", [
               "ask",
               "pictures",
               %{"title" => "Pick", "text" => "Choose", "design_options" => %{}}
             ])

    assert_receive {:frame, ^peer, %{"type" => "ask", "ask" => ask}}

    answer = %{
      "type" => "answer",
      "id" => "d-pick",
      "run" => "run-1",
      "ask" => ask,
      "outcome" => "answered",
      "option" => "Green"
    }

    incoming(session, peer, answer)
    deliver(dir, "t123", "Owner pictures outcome: answered; option: \"Green\"")
    await(fn -> saved(dir)["execution"]["notices"] == [] end)
    incoming(session, peer, answer)
    assert_receive {:frame, ^peer, %{"type" => "ack", "id" => "d-pick"}}
    assert_receive {:frame, ^peer, %{"type" => "ack", "id" => "d-pick"}}
    refute_received {:command, _, "hc", ["send" | _], _}
  end

  for head <- ["#{@pin}\tHEAD\n", "ref: refs/heads/bad:ref\tHEAD\n"] do
    @tag :tmp_dir
    test "an offer without a valid origin HEAD (#{inspect(head)}) fails without fetching", %{
      tmp_dir: dir
    } do
      {session, peer} = start_runner(dir)
      offer(session, peer, dir)
      assert_receive {:command, worker, "git", ["ls-remote", "--symref", "origin", "HEAD"], ^dir}
      reply(worker, {:ok, unquote(head)})
      expect_failed(peer, dir, "Could not determine origin's default branch.")
      refute_received {:command, _, _, _, _}
    end
  end

  for {failure, phase, summary} <- [
        {{:error, :enoent, ""}, :fetch, "git fetch failed"},
        {{:error, 128, "no origin main"}, :fetch, "no origin main"},
        {{:error, 128, "no commit"}, :pin, "no commit"},
        {{:ok, "not-a-commit"}, :pin, "did not return a commit"}
      ] do
    @tag :tmp_dir
    test "#{phase} failure #{summary} finishes without allocating a workspace", %{tmp_dir: dir} do
      {session, peer} = start_runner(dir)
      offer(session, peer, dir)
      origin_head(dir)
      assert_receive {:command, worker, "git", ["fetch" | _], ^dir}

      if unquote(phase) == :pin do
        reply(worker, {:ok, ""})
        assert_receive {:command, worker, "git", ["rev-parse" | _], ^dir}
        reply(worker, unquote(Macro.escape(failure)))
      else
        reply(worker, unquote(Macro.escape(failure)))
      end

      expect_failed(peer, dir, unquote(summary))
      refute_received {:command, _, _, _, _}
    end
  end

  @tag :tmp_dir
  test "a worktree add failure rolls back a partial tree and branch without starting Herdr", %{
    tmp_dir: dir
  } do
    {session, peer} = start_runner(dir)
    offer(session, peer, dir)
    {worker, path, branch} = worktree_command(dir)
    File.mkdir_p!(path)
    reply(worker, {:error, 128, "checkout failed"})

    rollback_tree(dir, path, branch, registered?: false)
    expect_failed(peer, dir, "checkout failed")
    refute File.exists?(path)
    refute_received {:command, _, "hc", _, _}
  end

  for {result, summary, terminal?} <- [
        {{:error, :enoent, ""}, "Could not find hc", false},
        {{:error, 1, "spawn_failed: missing agent"}, "missing agent", false},
        {{:error, 1, "registry save failed"}, "registry save failed", true},
        {{:ok, "not JSON"}, "did not return a live local terminal", true}
      ] do
    @tag :tmp_dir
    test "Herdr failure #{summary} rolls back the launch", %{tmp_dir: dir} do
      {session, peer} = start_runner(dir)
      offer(session, peer, dir)
      {path, branch, name} = reach_launch(dir)
      {worker, _} = launch_command()
      reply(worker, unquote(Macro.escape(result)))

      unless unquote(result == {:error, :enoent, ""}) do
        lookup(dir, name, path, if(unquote(terminal?), do: ["t123"], else: []))
        if unquote(terminal?), do: kill(dir, "t123")
      end

      rollback_tree(dir, path, branch)
      unless unquote(result == {:error, :enoent, ""}), do: lookup(dir, name, path, [])
      expect_failed(peer, dir, unquote(summary))
      assert {:error, %{code: :unknown_run}} = Session.run_for_terminal(session, "t123")
      refute_received {:command, _, _, _, _}
    end
  end

  @tag :tmp_dir
  test "stop kills only the recorded terminal and preserves the worktree", %{tmp_dir: dir} do
    {session, peer} = start_runner(dir)
    start_agent(session, peer, dir)
    stop(session, peer)
    kill(dir, "t123")
    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "stopped"}}
    assert %{"workspace" => %{"terminals" => [], "worktree" => _}} = saved(dir)
    refute_received {:command, _, _, _, _}
  end

  @tag :tmp_dir
  test "an agent's done ends its terminal, including after a restart during cleanup", %{
    tmp_dir: dir
  } do
    {session, peer} = start_runner(dir)
    start_agent(session, peer, dir)

    stage = %{
      "type" => "progress",
      "run" => "run-1",
      "stage" => ["handoff"],
      "note" => "Transferred."
    }

    context = terminal_context(session, "t123")
    assert {:ok, _} = Session.request(session, {:send, :agent, stage}, context)

    frame = %{
      "type" => "finish",
      "run" => "run-1",
      "outcome" => "done",
      "summary" => "Handed off."
    }

    assert {:ok, _} =
             Session.request(
               session,
               {:send, :agent, frame},
               Map.merge(context, %{unmerged_commits?: false, open_pull_request?: false})
             )

    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "done"}}
    assert_receive {:command, worker, "hc", ["kill", "--json", "t123"], ^dir}
    GenServer.stop(session)

    {session, _} = start_runner(dir)
    reply(worker, {:ok, "{}"})
    assert_receive {:command, cleanup, "hc", ["kill", "--json", "t123"], ^dir}, 1_000
    reply(cleanup, {:error, 11, ~s({"error":{"kind":"finished"}})})
    assert {:error, %{code: :unknown_run}} = Session.run_for_terminal(session, "t123")
  end

  @tag :tmp_dir
  test "a permanent refusal of the first progress ends the agent and fails the run", %{
    tmp_dir: dir
  } do
    {session, peer} = start_runner(dir)
    offer(session, peer, dir)
    reach_launch(dir)
    {worker, args} = launch_command()
    reply(worker, live_terminal(args))
    assert_receive {:frame, ^peer, %{"type" => "progress", "id" => id}}

    incoming(session, peer, %{
      "type" => "refusal",
      "id" => id,
      "code" => "out_of_date",
      "message" => "Offer expired."
    })

    kill(dir, "t123")
    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "failed"}}
    assert {:error, %{code: :unknown_run}} = Session.run_for_terminal(session, "t123")
  end

  @tag :tmp_dir
  test "a stopping run in the next hello ends the recorded terminal without a stop frame", %{
    tmp_dir: dir
  } do
    {session, peer} = start_runner(dir)
    start_agent(session, peer, dir)
    GenServer.stop(session)

    peer_runs = [%{"run" => "run-1", "state" => "stopping", "ticket" => "test-1"}]
    {_, peer} = start_runner(dir, peer_runs: peer_runs)
    kill(dir, "t123")
    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "stopped"}}
  end

  @tag :tmp_dir
  test "stop during worktree creation prevents Herdr from starting", %{tmp_dir: dir} do
    {session, peer} = start_runner(dir)
    offer(session, peer, dir)
    {worker, path, branch} = worktree_command(dir)
    stop(session, peer)
    reply(worker, {:ok, ""})
    rollback_tree(dir, path, branch)
    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "stopped"}}
    refute_received {:command, _, "hc", _, _}
  end

  @tag :tmp_dir
  test "stop while Herdr is starting drains the launch and removes its partial workspace", %{
    tmp_dir: dir
  } do
    {session, peer} = start_runner(dir)
    offer(session, peer, dir)
    {path, branch, name} = reach_launch(dir)
    {worker, args} = launch_command()
    stop(session, peer)
    reply(worker, live_terminal(args))
    lookup(dir, name, path, ["t123"])
    kill(dir, "t123")
    rollback_tree(dir, path, branch)
    lookup(dir, name, path, [])
    assert_receive {:frame, ^peer, %{"type" => "finish", "outcome" => "stopped"}}
    refute_received {:frame, ^peer, %{"type" => "progress"}}
  end

  @tag :tmp_dir
  test "a restart while Herdr is starting rolls back the saved attempt without launching twice",
       %{tmp_dir: dir} do
    {session, peer} = start_runner(dir)
    offer(session, peer, dir)
    {path, branch, name} = reach_launch(dir)
    {worker, args} = launch_command()
    ref = Process.monitor(session)
    Process.exit(session, :kill)
    assert_receive {:DOWN, ^ref, :process, ^session, :killed}

    {session, peer} = start_runner(dir)
    offer(session, peer, dir, "d-replay")
    reply(worker, live_terminal(args))
    lookup(dir, name, path, ["t123"])
    kill(dir, "t123")
    rollback_tree(dir, path, branch)
    lookup(dir, name, path, [])
    expect_failed(peer, dir, "interrupted start")
    refute_received {:command, _, _, _, _}
  end

  @tag :tmp_dir
  test "repeated and reissued offers for a working run never start another agent, even after restart",
       %{tmp_dir: dir} do
    {session, peer} = start_runner(dir)
    start_agent(session, peer, dir)
    offer(session, peer, dir)
    offer(session, peer, dir, "d-reissued")
    GenServer.stop(session)

    {session, peer} = start_runner(dir)
    offer(session, peer, dir, "d-reissued-after-restart")
    assert {:ok, %{"run" => "run-1"}} = Session.run_for_terminal(session, "t123")
    assert_receive {:frame, ^peer, %{"type" => "progress"}}
    refute_received {:command, _, _, _, _}
  end

  @tag :tmp_dir
  test "the explicit root Claude harness is used instead of the default or the stage's worker", %{
    tmp_dir: dir
  } do
    {:ok, factory} = FactorySpec.load(@factory)
    factory = put_in(factory.workers["lead"].frontmatter["harness"], %{"type" => "claude-code"})
    {session, peer} = start_runner(dir, factory: factory)
    offer(session, peer, dir)
    reach_launch(dir)
    {worker, args} = launch_command()
    assert ["--", "claude", "--model", "sonnet", _] = Enum.drop_while(args, &(&1 != "--"))
    reply(worker, live_terminal(args))
    assert_receive {:frame, ^peer, %{"type" => "progress"}}
  end

  for {root, child} <- [{"claude", "pi"}, {"pi", "claude"}] do
    @tag :tmp_dir
    test "passes each program's extra arguments before the prompt for #{root} root and #{child} child",
         %{
           tmp_dir: dir
         } do
      root = unquote(root)
      child = unquote(child)

      extras = %{
        "claude" => ["--permission-mode", "auto"],
        "pi" => ["--no-session", "--name", "Pi worker"]
      }

      types = %{"claude" => "claude-code", "pi" => "pi"}
      models = %{"claude" => "opus", "pi" => "openai-codex/gpt-6.2-sol"}
      {:ok, factory} = FactorySpec.load(@factory)

      factory =
        factory
        |> put_in([Access.key(:workers), "lead", :frontmatter, "harness"], %{
          "type" => types[root],
          "model" => models[root]
        })
        |> put_in([Access.key(:workers), "implementer", :frontmatter, "harness"], %{
          "type" => types[child],
          "model" => models[child]
        })

      {session, peer} = start_runner(dir, factory: factory, agent_args: extras)
      offer(session, peer, dir)
      reach_launch(dir)
      {worker, args} = launch_command()
      root_command = Enum.drop_while(args, &(&1 != "--"))
      assert Enum.drop(root_command, -1) == ["--", root, "--model", models[root] | extras[root]]
      assert List.last(root_command) =~ "Coordinate the work."
      reply(worker, live_terminal(args))

      child_command = session |> start_child("t123", "t124") |> Enum.drop_while(&(&1 != "--"))

      assert Enum.drop(child_command, -1) == [
               "--",
               child,
               "--model",
               models[child] | extras[child]
             ]

      assert List.last(child_command) =~ "Write the spec."
    end
  end

  defp enter_merge(dir, opts \\ []) do
    {session, peer} = start_runner(dir, opts)

    {:frame, ^peer, %{"id" => started}} =
      start_agent(session, peer, dir, opts[:origin_ready])

    incoming(session, peer, %{"type" => "ack", "id" => started})
    assert {:ok, _} = agent(session, "t123", ["stage", "handoff"])

    assert_receive {:frame, ^peer,
                    %{"id" => advanced, "type" => "progress", "stage" => ["handoff"]}},
                   1_000

    incoming(session, peer, %{"type" => "ack", "id" => advanced})
    workspace = saved(dir)["workspace"]
    {session, peer, workspace["worktree"], workspace["branch"]}
  end

  defp discover_pull(path, branch) do
    discover_pulls(path, branch, [pull(branch)])
    local_head(path, branch, @pin)
  end

  defp discover_pulls(path, branch, pulls) do
    assert_receive {:command, worker, "git",
                    ["config", "--local", "--get-all", "remote.origin.url"], ^path}

    reply(worker, {:ok, "git@github.com:acme/app.git\n"})
    list_pull(path, branch, pulls)
  end

  defp list_pull(path, branch, pulls) do
    assert_receive {:command, worker, "gh",
                    [
                      "pr",
                      "list",
                      "--repo",
                      "github.com/acme/app",
                      "--state",
                      "open",
                      "--head",
                      ^branch | _
                    ], ^path}

    reply(worker, {:ok, JSON.encode!(pulls)})
  end

  defp restart_after_git(session, dir, opts, expected) do
    assert_receive {:held_git, worker, args, {:ok, _}}, 1_000
    assert expected in args
    crash(session)
    send(worker, :release_git_result)
    start_runner(dir, opts)
  end

  defp put_record(checkout, path, bytes) do
    file = Path.join(checkout, path)
    File.mkdir_p!(Path.dirname(file))
    File.write!(file, bytes)
  end

  defp start_other_build(session, peer, dir) do
    incoming(session, peer, %{
      "type" => "start",
      "id" => "d-other",
      "run" => "run-2",
      "ticket" => "test-busy",
      "title" => "Busy",
      "body" => "",
      "checkout" => dir,
      "project" => "acme/app",
      "base_commit" => @pin
    })

    assert_receive {:frame, ^peer, %{"type" => "ack", "id" => "d-other"}}
    {worker, args} = launch_command()
    reply(worker, live_terminal(args, "t456"))
    assert_receive {:frame, ^peer, %{"type" => "progress", "run" => "run-2"}}, 1_000
  end

  defp open_records(dir) do
    branch = "chore/test-1-records"
    forge = Path.join(dir <> "-worktrees", "forge")
    assert_receive {:command, job, "gh", ["pr", "list" | rest], tree}, 1_000
    assert option(rest, "--head") == branch
    pin = git!(forge, ["rev-parse", branch])
    reply(job, {:ok, "[]"})
    assert_receive {:command, job, "gh", ["pr", "create" | _], ^tree}, 1_000
    reply(job, {:ok, "https://github.com/acme/app/pull/8\n"})
    pull = records_pull(pin)
    records_list(tree, branch, [pull])
    {tree, forge, pull}
  end

  defp records_pull(pin),
    do: %{
      pull("chore/test-1-records", pin)
      | "number" => 8,
        "url" => "https://github.com/acme/app/pull/8"
    }

  defp records_list(path, branch, pulls) do
    assert_receive {:command, worker, "gh",
                    [
                      "pr",
                      "list",
                      "--repo",
                      "github.com/acme/app",
                      "--state",
                      "all",
                      "--head",
                      ^branch | _
                    ], ^path},
                   1_000

    reply(worker, {:ok, JSON.encode!(pulls)})
  end

  defp records_ask(peer, pin) do
    assert_receive {:frame, ^peer,
                    %{
                      "type" => "ask",
                      "kind" => "merge",
                      "ask" => ask,
                      "content" => %{
                        "pull" => "https://github.com/acme/app/pull/8",
                        "commit" => ^pin,
                        "records" => true
                      }
                    }},
                   1_000

    ask
  end

  defp records_view(path, entry) do
    assert_receive {:command, worker, "gh",
                    ["pr", "view", "8", "--repo", "github.com/acme/app", "--json", _], ^path},
                   1_000

    reply(worker, {:ok, JSON.encode!(entry)})
  end

  defp local_head(path, branch, pin) do
    assert_receive {:command, worker, "git", ["symbolic-ref", "--quiet", "HEAD"], ^path}
    reply(worker, {:ok, "refs/heads/#{branch}\n"})
    assert_receive {:command, worker, "git", ["rev-parse", "--verify", "HEAD^{commit}"], ^path}
    reply(worker, {:ok, pin <> "\n"})
  end

  defp waiting_merge(dir, opts \\ []) do
    {session, peer, path, branch} = enter_merge(dir, opts)
    assert {:ok, _} = agent(session, "t123", ["done", "Ready to land"])
    discover_pull(path, branch)
    {session, peer, path, branch, merge_ask(peer, @pin)}
  end

  defp merge_ask(peer, pin, previous \\ nil) do
    assert_receive {:frame, ^peer,
                    %{
                      "type" => "ask",
                      "kind" => "merge",
                      "ask" => ask,
                      "content" => %{
                        "pull" => "https://github.com/acme/app/pull/42",
                        "commit" => ^pin
                      }
                    }}
                   when ask != previous,
                   1_000

    ask
  end

  defp answer_merge(session, peer, ask, outcome, opts \\ []) do
    id = Keyword.get(opts, :id, "d-merge-answer")

    incoming(session, peer, %{
      "type" => "answer",
      "id" => id,
      "run" => "run-1",
      "ask" => ask,
      "outcome" => outcome,
      "commit" => Keyword.get(opts, :commit, @pin)
    })

    assert_receive {:frame, ^peer, %{"type" => "ack", "id" => ^id}}
  end

  defp view_pull(path, entry), do: reply(view_command(path), {:ok, JSON.encode!(entry)})

  defp view_command(path) do
    assert_receive {:command, worker, "gh",
                    ["pr", "view", "42", "--repo", "github.com/acme/app", "--json", _], ^path},
                   1_000

    worker
  end

  defp merge_command(path, result), do: reply(view_merge_command(path), result)

  defp view_merge_command(path) do
    sha = "sha=#{@pin}"

    assert_receive {:command, worker, "gh",
                    [
                      "api",
                      "--hostname",
                      "github.com",
                      "--method",
                      "PUT",
                      "repos/acme/app/pulls/42/merge",
                      "-f",
                      ^sha,
                      "-f",
                      "merge_method=merge"
                    ], ^path}

    worker
  end

  defp merged_finish(peer, dir) do
    if saved(dir)["status"] != "stopping" do
      assert_receive {:command, worker, "git", args, ^dir}
      assert Enum.take(args, -2) == ["rev-parse", "--show-toplevel"]
      reply(worker, {:ok, dir <> "\n"})
      assert_receive {:command, worker, "git", args, ^dir}
      assert "status" in args
      reply(worker, {:ok, ""})
    end

    merged = String.duplicate("c", 40)

    assert_receive {:command, worker, "git",
                    [
                      "--no-replace-objects",
                      "ls-tree",
                      "--full-tree",
                      ^merged,
                      "--",
                      ".agents/closeout.toml"
                    ], ^dir}

    reply(worker, {:ok, ""})

    assert_receive {:frame, ^peer,
                    %{
                      "type" => "finish",
                      "outcome" => "merged",
                      "commit" => @pin,
                      "summary" => "Ready to land"
                    } = finish}

    refute Map.has_key?(finish, "after_merge")

    ack_finish(peer, dir)
    kill(dir, "t123")

    assert_receive {:command, worker, "git",
                    ["for-each-ref", "--format=%(refname) %(objectname)", _], ^dir}

    reply(worker, {:ok, ""})
    assert_receive {:command, worker, "git", ["worktree", "list", "--porcelain", "-z"], ^dir}
    reply(worker, {:ok, ""})
    await(fn -> saved(dir)["workspace"]["terminals"] == [] end)
  end

  defp lagging_pull(branch, :open), do: pull(branch)

  defp lagging_pull(branch, :missing_merge_commit),
    do: %{pull(branch, @pin, "MERGED") | "mergeCommit" => nil}

  defp pull(branch, pin \\ @pin, state \\ "OPEN") do
    %{
      "url" => "https://github.com/acme/app/pull/42",
      "number" => 42,
      "headRefName" => branch,
      "headRefOid" => pin,
      "baseRefName" => "main",
      "isCrossRepository" => false,
      "state" => state,
      "mergeCommit" => if(state == "MERGED", do: %{"oid" => String.duplicate("c", 40)})
    }
  end

  defp real_merge(dir, opts \\ []) do
    {session, peer, path, branch} = enter_merge(dir, [real_git: true] ++ opts)
    on_exit(fn -> File.rm_rf(dir <> "-worktrees") end)
    git!(dir, ["init", "-b", "main"])
    File.write!(Path.join(dir, ".git/info/exclude"), "/runs/\n/checked\n/installed\n")
    git!(dir, ["config", "user.email", "test@example.com"])
    git!(dir, ["config", "user.name", "Foreman test"])
    git!(dir, ["config", "commit.gpgsign", "false"])
    git!(dir, ["remote", "add", "origin", "git@github.com:acme/app.git"])
    File.mkdir_p!(Path.join(dir, "tickets"))
    File.write!(Path.join(dir, "tickets/other.md"), "committed ticket\n")
    git!(dir, ["add", "tickets/other.md"])
    git!(dir, ["commit", "-m", "base"])
    git!(dir, ["worktree", "add", "-b", branch, path])
    File.write!(Path.join(path, "ready"), "ready")
    git!(path, ["add", "ready"])
    git!(path, ["commit", "-m", "work"])
    {session, peer, path, branch, git!(path, ["rev-parse", "HEAD"])}
  end

  defp declared_merge(session, peer, dir, path, branch, pin, command) do
    assert {:ok, _} = agent(session, "t123", ["done", "Ready to land"])
    list_pull(path, branch, [pull(branch, pin)])
    ask = merge_ask(peer, pin)

    # Stand-in for the forge: its merge object does not exist in the project yet.
    integration = Path.join(dir <> "-worktrees", "forge")
    git!(dir, ["clone", "--no-local", dir, integration])
    git!(integration, ["config", "user.name", "Foreman test"])
    git!(integration, ["config", "user.email", "test@example.com"])
    git!(integration, ["config", "commit.gpgsign", "false"])
    git!(integration, ["merge", "--no-ff", "--no-edit", "origin/#{branch}"])

    if command do
      File.mkdir_p!(Path.join(integration, ".agents"))

      File.write!(
        Path.join(integration, ".agents/closeout.toml"),
        "target = 'test'\ninstall = #{JSON.encode!(command)}\n"
      )

      git!(integration, ["add", ".agents/closeout.toml"])
      git!(integration, ["commit", "--amend", "--no-edit"])
    end

    merged = git!(integration, ["rev-parse", "HEAD"])
    git!(dir, ["config", "url.file://#{integration}.insteadOf", "git@github.com:acme/app.git"])
    {ask, merged}
  end

  defp verify_declared_merge(session, peer, dir, path, branch, pin, command) do
    {ask, merged} = declared_merge(session, peer, dir, path, branch, pin, command)
    verified_pull(session, peer, path, branch, pin, ask, merged)
    merged
  end

  defp verified_pull(session, peer, path, branch, pin, ask, merged) do
    answer_merge(session, peer, ask, "merged", commit: pin)
    view_pull(path, %{pull(branch, pin, "MERGED") | "mergeCommit" => %{"oid" => merged}})
  end

  defp failed_install(peer, dir, path, pin, reason) do
    assert_receive {:frame, ^peer,
                    %{"type" => "finish", "commit" => ^pin, "outcome" => "failed"} = finish},
                   1_000

    assert finish["summary"] =~ reason
    refute Map.has_key?(finish, "after_merge")
    ack_finish(peer, dir)
    kill(dir, "t123")
    await(fn -> not File.exists?(path) end)
  end

  defp ack_finish({session, _ref} = peer, dir) do
    assert [%{"type" => "finish", "id" => id}] = saved(dir)["outbox"]
    incoming(session, peer, %{"type" => "ack", "id" => id})
  end

  defp master_origin(dir) do
    trees = dir <> "-worktrees"
    origin = Path.join(trees, "origin.git")
    on_exit(fn -> File.rm_rf(trees) end)
    File.mkdir_p!(trees)
    git!(trees, ["init", "--bare", "-b", "master", origin])
    git!(dir, ["init", "-b", "master"])
    git!(dir, ["config", "user.email", "test@example.com"])
    git!(dir, ["config", "user.name", "Foreman test"])
    git!(dir, ["config", "commit.gpgsign", "false"])
    git!(dir, ["commit", "--allow-empty", "-m", "base"])
    git!(dir, ["remote", "add", "origin", "git@github.com:acme/app.git"])
    git!(dir, ["config", "url.file://#{origin}.insteadOf", "git@github.com:acme/app.git"])
    git!(dir, ["push", "origin", "master"])
    git!(dir, ["rev-parse", "HEAD"])
  end

  defp git!(dir, args) do
    {output, 0} = System.cmd("git", args, cd: dir, stderr_to_stdout: true)
    String.trim(output)
  end

  defp start_runner(dir, opts \\ []) do
    {:ok, default} = FactorySpec.load(@factory)
    default = put_in(default.manifest["blueprint"]["stages"]["spec"]["worker"], "lead")
    factory = Keyword.get(opts, :factory, default)

    {:ok, session} =
      Session.start_link(
        runs_folder: Path.join(dir, "runs"),
        cwd: dir,
        factory: factory,
        transport: Peer,
        command: {"peer", [self()]},
        retry_interval: Keyword.get(opts, :retry_interval, 5_000),
        agent_check_interval: Keyword.get(opts, :agent_check_interval, 5_000),
        agent_quiet_after: Keyword.get(opts, :agent_quiet_after, 30_000),
        handler: Keyword.get(opts, :handler),
        timer: Keyword.get(opts, :timer, &:erlang.start_timer/3),
        runner: [
          commands: {Commands, if(opts[:real_git], do: {self(), dir, opts}, else: self())},
          agent_args: Keyword.get(opts, :agent_args, %{})
        ]
      )

    Process.unlink(session)
    on_exit(fn -> if Process.alive?(session), do: GenServer.stop(session) end)
    assert_receive {:frame, ref, %{"type" => "hello"}}

    incoming(session, ref, %{
      "type" => "hello",
      "version" => 2,
      "runs" => Keyword.get(opts, :peer_runs, [])
    })

    {session, ref}
  end

  defp offer(session, peer, dir, id \\ "d-1", ticket \\ "test-1") do
    incoming(session, peer, %{
      "type" => "start",
      "id" => id,
      "run" => "run-1",
      "ticket" => ticket,
      "checkout" => dir,
      "project" => "acme/app",
      "title" => "A scratch ticket",
      "body" => "Read the test fixture.",
      "base_commit" => @pin
    })

    assert_receive {:frame, ^peer, %{"type" => "ack", "id" => ^id}}
  end

  defp origin_head(dir) do
    assert_receive {:command, worker, "git", ["ls-remote", "--symref", "origin", "HEAD"], ^dir}
    reply(worker, {:ok, "ref: refs/heads/main\tHEAD\n#{@pin}\tHEAD\n"})
  end

  defp worktree_command(dir) do
    origin_head(dir)
    assert_receive {:command, worker, "git", ["fetch", "--no-tags", "origin", _], ^dir}
    reply(worker, {:ok, ""})

    assert_receive {:command, worker, "git",
                    ["rev-parse", "--verify", "refs/remotes/origin/main^{commit}"], ^dir}

    reply(worker, {:ok, @pin <> "\n"})
    assert_receive {:command, worker, "git", ["worktree", "add", "-b", branch, path, @pin], ^dir}
    {worker, path, branch}
  end

  defp reach_launch(dir) do
    {worker, path, branch} = worktree_command(dir)
    reply(worker, {:ok, ""})
    {path, branch, Path.basename(path)}
  end

  defp launch_command do
    assert_receive {:command, worker, "hc", ["run" | _] = args, _}, 1_000
    {worker, args}
  end

  defp start_agent(session, peer, dir, real_git \\ false) do
    offer(session, peer, dir)
    unless real_git, do: reach_launch(dir)
    {worker, args} = launch_command()
    reply(worker, live_terminal(args))
    assert_receive {:frame, ^peer, %{"type" => "progress"}}, 1_000
  end

  defp nested_factory do
    {:ok, factory} = FactorySpec.load(@factory)

    blueprint = %{
      "worker" => "lead",
      "start" => %{"to" => "plan"},
      "stages" => %{
        "plan" => %{"worker" => "lead", "to" => "build"},
        "build" => %{
          "worker" => "implementer",
          "to" => "handoff",
          "start" => %{"to" => "work"},
          "stages" => %{
            "work" => %{"worker" => "implementer", "to" => "review"},
            "review" => %{"worker" => "reviewer", "to" => "end"}
          }
        },
        "handoff" => %{"worker" => "lead", "to" => "end"}
      }
    }

    factory = put_in(factory.manifest["blueprint"], blueprint)
    put_in(factory.workers["reviewer"], %{frontmatter: %{}, prompt: "Review the work."})
  end

  defp retry_factory(worker) do
    {:ok, factory} = FactorySpec.load(@factory)

    put_in(factory.manifest["blueprint"], %{
      "worker" => "lead",
      "start" => %{"to" => "repair"},
      "stages" => %{
        "repair" => %{"worker" => worker, "to" => "handoff"},
        "handoff" => %{
          "worker" => "lead",
          "to" => [%{"stage" => "end"}, %{"stage" => "handoff"}, %{"stage" => "repair"}]
        }
      }
    })
  end

  defp finish_build(session, peer, dir, terminal) do
    assert {:ok, _} = agent(session, terminal, ["done", "Built"])
    kill(dir, terminal)
    deliver(dir, "t123", "Built")
    await(fn -> saved(dir)["execution"]["notices"] == [] end)
    assert {:ok, _} = agent(session, "t123", ["stage", "handoff"])
    assert_receive {:frame, ^peer, %{"type" => "progress", "stage" => ["handoff"]}}
    assert {:ok, _} = agent(session, "t123", ["done", "Ready to land"])
  end

  defp ask_question(session, peer, terminal, opts \\ []) do
    assert {:ok, _} =
             agent(session, terminal, [
               "ask",
               "question",
               %{"title" => "Wording", "text" => "What should the button say?"}
             ])

    assert_receive {:frame, ^peer, %{"type" => "ask", "id" => id, "ask" => ask}}
    if Keyword.get(opts, :ack?, true), do: incoming(session, peer, %{"type" => "ack", "id" => id})
    ask
  end

  defp unanswered(ask, text, commit) do
    %{
      "type" => "answer",
      "id" => "d-checkpoint",
      "run" => "run-1",
      "ask" => ask,
      "outcome" => "unanswered",
      "text" => text,
      "option" => nil,
      "commit" => commit
    }
  end

  defp checkpoint(session, peer, answer) do
    incoming(session, peer, answer)
    assert_receive {:frame, ^peer, %{"type" => "ack", "id" => "d-checkpoint"}}
    crash(session)
  end

  defp replay_answer(session, peer, answer) do
    incoming(session, peer, answer)
    assert_receive {:frame, ^peer, %{"type" => "ack", "id" => "d-checkpoint"}}
    send(session, :resume_write)
    assert {:ok, _} = Session.run_for_terminal(session, "t123")
  end

  defp start_child(session, parent, address) do
    {worker, args} = launch_command()
    assert option(args, "--parent") == parent
    reply(worker, live_terminal(args, address))
    assert {:ok, %{"child" => true}} = await_terminal(session, address)
    args
  end

  defp lead_cli(session, terminal, argv) do
    namespace = Base.encode16(:crypto.strong_rand_bytes(8), case: :lower)
    {uid, 0} = System.cmd("id", ["-u"])
    on_exit(fn -> File.rmdir("/tmp/foreman-agent-#{String.trim(uid)}-#{namespace}") end)

    server =
      start_supervised!(%{
        id: namespace,
        start: {Foreman.Agent.Local, :start_link, [[session: session, namespace: namespace]]}
      })

    {status, sentence} = Foreman.Agent.CLI.run(argv, terminal, namespace)
    :ok = stop_supervised(namespace)
    refute Process.alive?(server)
    {if(status == 0, do: :ok, else: :error), sentence}
  end

  defp lead_question_id(dir, terminal, prompt) do
    text = deliver(dir, terminal, prompt)
    [_, id] = Regex.run(~r/answer-child ([a-z0-9-]+)/, text)
    id
  end

  defp assert_same_reminder(dir, terminal, original) do
    assert deliver(dir, terminal, "Reminder of the same notice") ==
             String.replace_prefix(original, "Foreman notice", "Reminder of the same notice")
  end

  defp agent(session, terminal, action),
    do: Foreman.Agent.Commands.run(session, terminal, action, OpenPull)

  defp deliver(dir, terminal, fragment) do
    assert_receive {:command, worker, "hc", ["send", "--json", ^terminal, text], ^dir}, 1_000
    assert text =~ fragment
    reply(worker, {:ok, "{}"})
    text
  end

  defp crash(session) do
    ref = Process.monitor(session)
    Process.exit(session, :kill)
    assert_receive {:DOWN, ^ref, :process, ^session, :killed}
  end

  defp await(predicate, retries \\ 100)
  defp await(predicate, 0), do: assert(predicate.())

  defp await(predicate, retries) do
    if not predicate.() do
      receive do
      after
        10 -> await(predicate, retries - 1)
      end
    end
  end

  defp terminal_context(session, terminal) do
    assert {:ok, %{"workspace" => workspace}} = Session.run_for_terminal(session, terminal)
    %{terminal_workspace: {terminal, workspace}}
  end

  defp await_terminal(session, terminal, retries \\ 100)
  defp await_terminal(session, terminal, 0), do: Session.run_for_terminal(session, terminal)

  defp await_terminal(session, terminal, retries) do
    case Session.run_for_terminal(session, terminal) do
      {:ok, _} = result ->
        result

      _ ->
        receive do
        after
          10 -> await_terminal(session, terminal, retries - 1)
        end
    end
  end

  defp live_terminal(args, address \\ "t123"),
    do:
      {:ok,
       JSON.encode!(%{
         address: address,
         state: "live",
         name: option(args, "--name"),
         cwd: option(args, "--cwd")
       })}

  defp stop(session, peer) do
    incoming(session, peer, %{
      "type" => "stop",
      "id" => "d-stop",
      "run" => "run-1",
      "reason" => "Owner stopped it."
    })

    assert_receive {:frame, ^peer, %{"type" => "ack", "id" => "d-stop"}}
  end

  defp terminal_probe(dir, terminal) do
    assert_receive {:command, worker, "hc", ["get", "--json", ^terminal], ^dir}, 1_000
    worker
  end

  defp quiet_phase(dir),
    do: get_in(saved(dir), ["execution", "stack", Access.at(0), "quiet", "phase"])

  defp done_sweep(dir, addresses) do
    for {terminal, turn} <- addresses,
        do: reply(terminal_probe(dir, terminal), done_status(terminal, turn))
  end

  defp working_status(terminal, turn) do
    {:ok,
     JSON.encode!(%{address: terminal, state: "live", status: %{state: "working"}, turn: turn})}
  end

  defp done_status(terminal, turn) do
    {:ok,
     JSON.encode!(%{
       address: terminal,
       state: "live",
       status: %{state: "done", app: "pi"},
       status_ms: turn,
       turn: turn
     })}
  end

  defp finish_probe(dir, terminal, state) do
    reply(
      terminal_probe(dir, terminal),
      {:ok, JSON.encode!(%{"address" => terminal, "state" => state})}
    )
  end

  defp kill(dir, terminal) do
    assert_receive {:command, worker, "hc", ["kill", "--json", ^terminal], ^dir}, 1_000
    reply(worker, {:ok, "{}"})
  end

  defp lookup(dir, name, path, addresses) do
    label = "foreman.launch=#{name}"
    assert_receive {:command, worker, "hc", ["ls", "--json", "--label", ^label], ^dir}, 1_000

    terminals = [
      %{address: "t999", name: name, cwd: dir}
      | Enum.map(addresses, &%{address: &1, name: name, cwd: path})
    ]

    reply(worker, {:ok, JSON.encode!(%{terminals: terminals})})
  end

  defp rollback_tree(dir, path, branch, opts \\ []) do
    ref = "refs/heads/#{branch}"

    assert_receive {:command, worker, "git", ["worktree", "list", "--porcelain", "-z"], ^dir},
                   1_000

    if Keyword.get(opts, :registered?, true) do
      reply(
        worker,
        {:ok,
         "worktree #{dir}\0HEAD #{@pin}\0branch refs/heads/main\0\0worktree #{path}\0HEAD #{@pin}\0branch #{ref}\0\0"}
      )

      assert_receive {:command, worker, "git", ["worktree", "remove", "--force", ^path], ^dir}
      reply(worker, {:ok, ""})
    else
      reply(worker, {:ok, "worktree #{dir}\0HEAD #{@pin}\0branch refs/heads/main\0\0"})
    end

    assert_receive {:command, worker, "git", ["for-each-ref", _, ^ref], ^dir}
    reply(worker, {:ok, ref <> "\n"})
    assert_receive {:command, worker, "git", ["update-ref", "-d", ^ref, @pin], ^dir}
    reply(worker, {:ok, ""})
  end

  defp expect_failed(peer, dir, summary) do
    assert_receive {:frame, ^peer,
                    %{"type" => "finish", "outcome" => "failed", "summary" => message}},
                   1_000

    assert message =~ summary
    record = saved(dir)
    assert record["status"] == "finished"
    refute Map.has_key?(record, "launch")
    refute Map.has_key?(record, "workspace")
  end

  defp saved(dir) do
    assert {:ok, %{"run-1" => record}, []} = Runs.open(Path.join(dir, "runs"))
    record
  end

  defp incoming(session, peer, frame),
    do: send(session, {{self(), peer}, {:data, JSON.encode!(frame) <> "\n"}})

  defp reply(worker, result), do: send(worker, {:reply, result})
  defp option(args, key), do: args |> Enum.drop_while(&(&1 != key)) |> Enum.at(1)
end
