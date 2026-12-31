defmodule Foreman.ConnectParallelRunsTest do
  use ExUnit.Case, async: true

  alias Foreman.{FactorySpec, Runs}
  alias Foreman.Agent.Commands, as: AgentCommands
  alias Foreman.Connect.{RunnerCommands, Session, Transport}

  @timeout 5_000
  @remote "git@github.com:acme/"

  defmodule Docket do
    @behaviour Transport
    def open({_, [test]}, _), do: {:ok, {test, make_ref()}}

    def write({test, ref}, line) do
      send(test, {:docket, ref, JSON.decode!(IO.iodata_to_binary(line))})
      :ok
    end

    def close(_), do: :ok
  end

  defmodule Commands do
    @behaviour RunnerCommands

    def run({test, _forge}, "hc", ["run" | args], _) do
      path = option(args, "--cwd")
      name = option(args, "--name")
      terminal = "t" <> Integer.to_string(System.unique_integer([:positive]))
      send(test, {:started, path, terminal})
      {:ok, JSON.encode!(%{state: "live", address: terminal, cwd: path, name: name})}
    end

    def run({test, _forge}, "hc", ["send", "--json", terminal, text], _) do
      send(test, {:notice, terminal, text})
      {:ok, ""}
    end

    def run({test, _forge}, "hc", ["kill", "--json", terminal], _) do
      send(test, {:ended, terminal})
      {:ok, ""}
    end

    def run({_, forge}, "gh", ["pr", "list" | _], cwd),
      do: {:ok, JSON.encode!([pull(forge, cwd)])}

    def run({_, forge}, "gh", ["pr", "view" | _], cwd), do: {:ok, JSON.encode!(pull(forge, cwd))}

    def run({test, forge}, "gh", ["api" | args], cwd) do
      state = pull(forge, cwd)
      pin = state.headRefOid
      true = "sha=#{pin}" in args
      send(test, {:merge, state.number, pin, self()})

      receive do
        :merge ->
          repo = Agent.get(forge, & &1[cwd].origin)
          base = git!(repo, ["rev-parse", "refs/heads/main"])

          case git(repo, ["merge-tree", "--write-tree", base, pin]) do
            {tree, 0} ->
              oid =
                git!(repo, [
                  "commit-tree",
                  String.trim(tree),
                  "-p",
                  base,
                  "-p",
                  pin,
                  "-m",
                  "Merge PR"
                ])

              git!(repo, ["update-ref", "refs/heads/main", oid, base])
              Agent.update(forge, &update_in(&1[cwd], fn entry -> %{entry | merged: oid} end))
              {:ok, ""}

            {_, 1} ->
              {:error, 1, "gh: Pull Request is not mergeable (HTTP 405)"}
          end
      after
        5_000 -> {:error, :timeout, "Test did not release merge"}
      end
    end

    def run(_, "git", args, cwd), do: RunnerCommands.System.run([], "git", args, cwd)

    defp option(args, key), do: args |> Enum.drop_while(&(&1 != key)) |> Enum.at(1)

    defp pull(forge, cwd) do
      entry = Agent.get(forge, &Map.fetch!(&1, cwd))
      branch = git!(cwd, ["branch", "--show-current"])

      %{
        number: entry.number,
        url: "https://github.com/acme/#{entry.project}/pull/#{entry.number}",
        state: if(entry.merged, do: "MERGED", else: "OPEN"),
        baseRefName: "main",
        headRefName: branch,
        headRefOid: git!(entry.origin, ["rev-parse", "refs/heads/#{branch}"]),
        isCrossRepository: false,
        mergeCommit: if(entry.merged, do: %{oid: entry.merged})
      }
    end

    def git!(cwd, args) do
      {output, 0} = git(cwd, args)
      String.trim(output)
    end

    defp git(cwd, args), do: System.cmd("git", args, cd: cwd, stderr_to_stdout: true)
  end

  defp git!(cwd, args), do: Commands.git!(cwd, args)

  @tag :tmp_dir
  test "ten offers across two projects survive a restart, serialize their merges and isolate a clash",
       %{tmp_dir: dir} do
    projects = for name <- ~w(alpha beta), into: %{}, do: {name, repo(dir, name)}
    forge = start_supervised!({Agent, fn -> %{} end})
    {session, peer} = start_session(dir, forge, [])

    offers =
      for n <- 1..10 do
        project = if n <= 5, do: "alpha", else: "beta"
        {checkout, _, base} = projects[project]

        %{
          "type" => "start",
          "id" => "offer-#{n}",
          "run" => "run-#{n}",
          "ticket" => "#{project}-#{n}",
          "checkout" => checkout,
          "project" => "acme/#{project}",
          "title" => "Build #{n}",
          "body" => "Build the fixture.",
          "base_commit" => base
        }
      end

    batch(session, peer, offers)

    for offer <- offers do
      id = offer["id"]
      assert_receive {:docket, ^peer, %{"type" => "ack", "id" => ^id}}, @timeout
    end

    work =
      for {offer, n} <- Enum.with_index(offers, 1), into: %{} do
        run = offer["run"]
        progress = frame(peer, "progress", run)
        assert progress["stage"] == ["build"]
        ack(session, peer, progress)
        assert {:ok, records, []} = Runs.open(Path.join(dir, "runs"))

        %{"worktree" => path, "branch" => branch, "terminals" => [terminal]} =
          records[run]["workspace"]

        assert_receive {:started, ^path, ^terminal}, @timeout
        assert Path.dirname(path) == offer["checkout"] <> "-worktrees"
        assert branch =~ "feat/#{offer["ticket"]}-"
        assert git!(path, ["branch", "--show-current"]) == branch
        filename = if n <= 2, do: "shared", else: "change-#{n}"
        File.write!(Path.join(path, filename), "work #{n}\n")
        git!(path, ["add", filename])
        git!(path, ["commit", "-m", "Work #{n}"])
        project = Path.basename(offer["checkout"])
        {_, origin, _} = projects[project]
        git!(path, ["push", "origin", branch])

        Agent.update(
          forge,
          &Map.put(&1, path, %{number: n, project: project, origin: origin, merged: nil})
        )

        assert {:ok, _} =
                 cli(session, terminal, [
                   "ask",
                   "question",
                   %{"title" => "Choice #{n}", "text" => "Proceed?"}
                 ])

        ask = frame(peer, "ask", run)
        ack(session, peer, ask)

        {n,
         %{
           path: path,
           branch: branch,
           terminal: terminal,
           ask: ask,
           run: run,
           ticket: offer["ticket"]
         }}
      end

    for field <- [:path, :branch, :terminal],
        do: assert(Enum.uniq_by(Map.values(work), & &1[field]) |> length() == 10)

    # Drain the stand-in's acknowledgements before cutting the connection.
    assert {:ok, _} = Session.run_for_terminal(session, work[10].terminal)
    monitor = Process.monitor(session)
    Process.exit(session, :kill)
    assert_receive {:DOWN, ^monitor, :process, ^session, :killed}, @timeout

    {session, peer} =
      start_session(
        dir,
        forge,
        Enum.map(work, fn {_, job} ->
          %{"run" => job.run, "state" => "waiting", "ticket" => job.ticket}
        end)
      )

    batch(
      session,
      peer,
      Enum.map(work, fn {n, job} ->
        answer(job.ask, "answered", "answer-#{n}", "Proceed on #{n}")
      end)
    )

    asks =
      for {n, job} <- work, into: %{} do
        notice(job.terminal, "Proceed on #{n}\"")
        send_to_merge(session, peer, job)
        assert %{"kind" => "merge"} = ask = frame(peer, "ask", job.run)
        ack(session, peer, ask)
        {n, ask}
      end

    batch(session, peer, [answer(asks[1], "approved", "approve-1")])
    assert_receive {:merge, 1, _, first}, @timeout
    batch(session, peer, for(n <- 2..10, do: answer(asks[n], "approved", "approve-#{n}")))
    assert_receive {:merge, beta_number, _, beta} when beta_number in 6..10, @timeout
    for n <- 2..5, do: refute_received({:merge, ^n, _, _})
    refute_receive {:merge, _, _, _}, 250
    send(first, :merge)
    send(beta, :merge)

    for _ <- 1..8 do
      assert_receive {:merge, n, _, worker} when n in 2..10 and n != beta_number, 12_000
      send(worker, :merge)
    end

    for {n, job} <- work, n != 2 do
      finish(session, peer, job, asks[n])
    end

    conflict = work[2]
    notice(conflict.terminal, "not mergeable")
    assert {:ok, records, []} = Runs.open(Path.join(dir, "runs"))
    assert records[conflict.run]["stage"] == ["build"]
    terminal = conflict.terminal
    refute_received {:ended, ^terminal}
    {_, origin, _} = projects["alpha"]
    git!(conflict.path, ["fetch", origin, "main"])

    assert {_, 1} =
             System.cmd("git", ["merge", "FETCH_HEAD"], cd: conflict.path, stderr_to_stdout: true)

    File.write!(Path.join(conflict.path, "shared"), "resolved\n")
    git!(conflict.path, ["add", "shared"])
    git!(conflict.path, ["commit", "-m", "Resolve clash"])
    git!(conflict.path, ["push", "origin", conflict.branch])
    send_to_merge(session, peer, conflict)
    repaired = frame(peer, "ask", conflict.run)
    refute repaired["ask"] == asks[2]["ask"]
    refute repaired["content"]["commit"] == asks[2]["content"]["commit"]
    batch(session, peer, [answer(repaired, "approved", "approve-repaired")])
    assert_receive {:merge, 2, _, worker}, @timeout
    send(worker, :merge)
    finish(session, peer, conflict, repaired)
    assert {:ok, records, []} = Runs.open(Path.join(dir, "runs"))
    assert map_size(records) == 10
    assert Enum.all?(records, fn {_, record} -> record["status"] == "finished" end)
    refute_received {:started, _, _}
    refute_received {:ended, _}
    refute_received {:notice, _, _}
    refute_received {:merge, _, _, _}
  end

  @tag :tmp_dir
  test "two run IDs offered for one live ticket start only one agent", %{tmp_dir: dir} do
    {checkout, _, base} = repo(dir, "alpha")
    forge = start_supervised!({Agent, fn -> %{} end})
    {session, peer} = start_session(dir, forge, [])

    offer = %{
      "type" => "start",
      "id" => "offer-1",
      "run" => "run-1",
      "ticket" => "alpha-1",
      "checkout" => checkout,
      "project" => "acme/alpha",
      "base_commit" => base,
      "title" => "Build once",
      "body" => "Only one worker."
    }

    batch(session, peer, [offer, %{offer | "id" => "duplicate-offer", "run" => "duplicate-run"}])

    assert %{"outcome" => "stopped", "summary" => "Foreman already has a live run for alpha-1."} =
             frame(peer, "finish", "duplicate-run")

    assert frame(peer, "progress", "run-1")["stage"] == ["build"]
    assert_receive {:started, path, terminal}, @timeout
    assert {:ok, _} = cli(session, terminal, ["abort", "Finished exercising the first run"])
    assert %{"outcome" => "stopped"} = frame(peer, "finish", "run-1")
    assert_receive {:ended, ^terminal}, @timeout
    refute_received {:started, _, _}

    batch(session, peer, [%{offer | "id" => "next-offer", "run" => "next-run"}])
    assert frame(peer, "progress", "next-run")["stage"] == ["build"]
    assert_receive {:started, new_path, _}, @timeout
    refute new_path == path
  end

  defp repo(dir, project) do
    checkout = Path.join(dir, project)
    origin = Path.join(dir, "#{project}.git")
    git!(dir, ["init", "--bare", "-b", "main", origin])
    git!(dir, ["init", "-b", "main", checkout])

    for cwd <- [checkout, origin] do
      git!(cwd, ["config", "user.name", "Foreman test"])
      git!(cwd, ["config", "user.email", "test@example.com"])
      git!(cwd, ["config", "commit.gpgsign", "false"])
    end

    File.write!(Path.join(checkout, "shared"), "base\n")
    git!(checkout, ["add", "shared"])
    git!(checkout, ["commit", "-m", "Base"])
    remote = @remote <> project <> ".git"
    git!(checkout, ["remote", "add", "origin", origin])
    git!(checkout, ["push", "origin", "main"])
    git!(checkout, ["update-ref", "-d", "refs/remotes/origin/main"])
    git!(checkout, ["remote", "set-url", "origin", remote])
    git!(checkout, ["config", "url.file://#{origin}.insteadOf", remote])
    {checkout, origin, git!(checkout, ["rev-parse", "HEAD"])}
  end

  defp start_session(dir, forge, runs) do
    {:ok, factory} = FactorySpec.load(Path.expand("../fixtures/ofs/gated", __DIR__))

    factory =
      put_in(factory.manifest["blueprint"], %{
        "worker" => "lead",
        "start" => %{"to" => "build"},
        "stages" => %{
          "build" => %{"worker" => "lead", "to" => "merge"},
          "merge" => %{"worker" => "lead", "to" => [%{"stage" => "end"}, %{"stage" => "build"}]}
        }
      })

    {:ok, session} =
      Session.start_link(
        runs_folder: Path.join(dir, "runs"),
        cwd: dir,
        factory: factory,
        command: {"docket", [self()]},
        transport: Docket,
        runner: [commands: {Commands, {self(), forge}}],
        agent_check_interval: 60_000,
        retry_interval: 60_000
      )

    Process.unlink(session)
    on_exit(fn -> if Process.alive?(session), do: GenServer.stop(session) end)
    assert_receive {:docket, ref, %{"type" => "hello", "runs" => held}}, @timeout
    assert held == Enum.sort(Enum.map(runs, & &1["run"]))
    batch(session, ref, [%{"type" => "hello", "version" => 2, "runs" => runs}])
    {session, ref}
  end

  defp batch(session, peer, frames) do
    bytes = Enum.map_join(frames, "\n", &JSON.encode!/1) <> "\n"
    send(session, {{self(), peer}, {:data, bytes}})
  end

  defp frame(peer, type, run) do
    assert_receive {:docket, ^peer, %{"type" => ^type, "run" => ^run} = frame}, @timeout
    frame
  end

  defp ack(session, peer, frame),
    do: batch(session, peer, [%{"type" => "ack", "id" => frame["id"]}])

  defp answer(ask, outcome, id, text \\ nil) do
    %{
      "type" => "answer",
      "id" => id,
      "run" => ask["run"],
      "ask" => ask["ask"],
      "outcome" => outcome,
      "commit" => ask["content"]["commit"],
      "text" => text
    }
  end

  defp cli(session, terminal, args), do: AgentCommands.run(session, terminal, args, nil)

  defp notice(terminal, content) do
    assert_receive {:notice, ^terminal, text}, @timeout
    assert text =~ content
  end

  defp send_to_merge(session, peer, job) do
    assert {:ok, _} = enter_merge(session, job.terminal, 100)
    progress = frame(peer, "progress", job.run)
    assert progress["stage"] == ["merge"]
    ack(session, peer, progress)
    assert {:ok, _} = cli(session, job.terminal, ["done", "Ready"])
  end

  defp enter_merge(session, terminal, retries) do
    case cli(session, terminal, ["stage", "merge"]) do
      {:error, "Wait for Foreman to deliver your pending notice."} when retries > 0 ->
        receive do
        after
          5 -> enter_merge(session, terminal, retries - 1)
        end

      result ->
        result
    end
  end

  defp finish(session, peer, job, ask) do
    pin = ask["content"]["commit"]
    finish = frame(peer, "finish", job.run)
    assert %{"outcome" => "merged", "commit" => ^pin} = finish
    ack(session, peer, finish)
    terminal = job.terminal
    assert_receive {:ended, ^terminal}, @timeout
  end
end
