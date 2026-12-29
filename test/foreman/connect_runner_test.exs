defmodule Foreman.ConnectRunnerTest do
  use ExUnit.Case, async: true

  alias Foreman.{FactorySpec, Runs}
  alias Foreman.Connect.Session

  @factory Path.expand("../fixtures/ofs/gated", __DIR__)
  @pin String.duplicate("a", 40)

  defmodule Peer do
    @behaviour Foreman.Connect.Transport
    def open({_, [test]}, _cwd), do: {:ok, {test, make_ref()}}

    def write({test, ref}, bytes) do
      send(test, {:frame, ref, bytes |> IO.iodata_to_binary() |> JSON.decode!()})
      :ok
    end

    def close(_), do: :ok
  end

  defmodule Commands do
    @behaviour Foreman.Connect.RunnerCommands

    def run(test, program, args, cwd) do
      send(test, {:command, self(), program, args, cwd})

      receive do
        {:reply, result} -> result
      end
    end
  end

  @tag :tmp_dir
  test "an offer launches the blueprint worker and records its terminal before progress", %{
    tmp_dir: dir
  } do
    {session, peer} = start_runner(dir)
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
    assert prompt =~ "foreman done"
    reply(worker, live_terminal(args))

    assert_receive {:frame, ^peer, %{"type" => "progress", "stage" => ["spec"]}}

    assert {:ok, %{"run" => "run-1", "workspace" => workspace}} =
             Session.run_for_terminal(session, "t123")

    assert workspace == %{
             "worktree" => path,
             "base_commit" => @pin,
             "branch" => branch,
             "terminals" => ["t123"]
           }

    assert {:ok, %{"run-1" => %{"status" => "working", "workspace" => ^workspace}}, []} =
             Runs.open(Path.join(dir, "runs"))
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

    assert {:ok, _} = Session.request(session, {:send, :agent, stage})

    frame = %{
      "type" => "finish",
      "run" => "run-1",
      "outcome" => "done",
      "summary" => "Handed off."
    }

    assert {:ok, _} =
             Session.request(session, {:send, :agent, frame}, %{
               unmerged_commits?: false,
               open_pull_request?: false
             })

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

  defp start_runner(dir, opts \\ []) do
    {:ok, default} = FactorySpec.load(@factory)
    factory = Keyword.get(opts, :factory, default)

    {:ok, session} =
      Session.start_link(
        runs_folder: Path.join(dir, "runs"),
        cwd: dir,
        factory: factory,
        transport: Peer,
        command: {"peer", [self()]},
        runner: [commands: {Commands, self()}]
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

  defp offer(session, peer, dir, id \\ "d-1") do
    incoming(session, peer, %{
      "type" => "start",
      "id" => id,
      "run" => "run-1",
      "ticket" => "test-1",
      "checkout" => dir,
      "project" => "acme/app",
      "title" => "A scratch ticket",
      "body" => "Read the test fixture.",
      "base_commit" => @pin
    })

    assert_receive {:frame, ^peer, %{"type" => "ack", "id" => ^id}}
  end

  defp worktree_command(dir) do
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

  defp start_agent(session, peer, dir) do
    offer(session, peer, dir)
    reach_launch(dir)
    {worker, args} = launch_command()
    reply(worker, live_terminal(args))
    assert_receive {:frame, ^peer, %{"type" => "progress"}}
  end

  defp live_terminal(args),
    do:
      {:ok,
       JSON.encode!(%{
         address: "t123",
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
