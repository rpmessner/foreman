defmodule Foreman.RunCommandTest do
  use ExUnit.Case, async: false

  alias Foreman.Agent.CLI
  alias Foreman.RunCommand

  setup do
    nonce = Base.encode16(:crypto.strong_rand_bytes(6), case: :lower)
    home = Path.join(System.tmp_dir!(), "r10-test-#{nonce}")
    program(home, "docket", "exit 2\n")
    {uid, 0} = System.cmd("id", ["-u"])
    socket_dir = "/tmp/foreman-agent-#{String.trim(uid)}-#{Path.basename(home)}"

    on_exit(fn ->
      File.rm_rf!(home)
      File.rm_rf!(socket_dir)
    end)

    %{home: home}
  end

  test "defaults to the shared factory and the user's state folder", %{home: home} do
    assert RunCommand.settings(home, %{}) ==
             {:ok,
              %{
                factory: Path.join(home, "dev/utils/skills/factory"),
                runs: Path.join(home, ".local/state/foreman-run/runs")
              }}
  end

  test "uses XDG config and state and lets an individual setting override its default", %{
    home: home
  } do
    config = Path.join(home, "config")
    state = Path.join(home, "state")
    env = %{"XDG_CONFIG_HOME" => config, "XDG_STATE_HOME" => state}
    file = Path.join(config, "foreman-run/settings.json")
    File.mkdir_p!(Path.dirname(file))
    File.write!(file, JSON.encode!(%{"factory" => "/chosen/factory"}))

    assert RunCommand.settings(home, env) ==
             {:ok, %{factory: "/chosen/factory", runs: Path.join(state, "foreman-run/runs")}}

    File.write!(file, JSON.encode!(%{"runs" => "/chosen/runs"}))

    assert RunCommand.settings(home, env) ==
             {:ok, %{factory: Path.join(home, "dev/utils/skills/factory"), runs: "/chosen/runs"}}

    File.write!(file, ~s({"runs":"relative"}))

    assert {:error, "#{file}: use a JSON object with absolute paths for factory and runs."} ==
             RunCommand.settings(home, env)
  end

  test "a factory that cannot load is reported exactly like check", %{home: home} do
    factory = Path.join(home, "missing-factory")
    configure(home, factory)
    {elixir, args, env} = command(home)
    {output, 1} = System.cmd(elixir, args, env: env, stderr_to_stdout: true)

    {^output, 1} =
      System.cmd(
        elixir,
        code_paths() ++ ["-e", "Foreman.FactorySpec.Check.main(System.argv())", "--", factory],
        env: env,
        stderr_to_stdout: true
      )

    assert output =~ "factory.yaml:"
  end

  test "missing programs are named before connecting", %{home: home} do
    configure(home, Path.expand("../fixtures/ofs/minimal", __DIR__))
    {elixir, args, env} = command(home, ~s|System.put_env("PATH", "/no/such/bin"); |)

    assert System.cmd(elixir, args, env: env, stderr_to_stdout: true) ==
             {"Required programs not found on PATH: docket, hc, git, gh, timeout.\n", 1}
  end

  test "one foreman accepts an offer, serves agents and resumes their run after a stop", %{
    home: home
  } do
    checkout = fixture(home)
    {elixir, args, env} = command(home)
    {_, namespace} = List.keyfind(env, "FOREMAN_AGENT_NAMESPACE", 0)
    runs = Path.join(home, "state/foreman-run/runs")

    with_command(elixir, args, env, fn port ->
      expect(port, "Connected to docket.")
      expect(port, "test-1: Run offered.")
      expect(port, "test-1: Agent started in ttest.")
      assert File.read!(Path.join(home, "terminal")) == "live"

      prompt = File.read!(Path.join(home, "prompt"))
      launcher = Path.join(home, "release with spaces/bin/foreman")
      assert prompt =~ "`'#{launcher}' stage <stage/path>`"
      assert prompt =~ "`'#{launcher}' ask question '<question>'`"
      assert prompt =~ "`'#{launcher}' done '<summary>'`"

      other_env =
        List.keystore(
          env,
          "XDG_STATE_HOME",
          0,
          {"XDG_STATE_HOME", Path.join(home, "other-state")}
        )

      assert System.cmd(elixir, args, env: other_env, stderr_to_stdout: true) ==
               {"Foreman is already running.\n", 1}

      assert CLI.run(["done", "Report"], "ttest", namespace) ==
               {1, "Done requires a factory exit."}

      assert CLI.run(["ask", "question", "Proceed?"], "ttest", namespace) ==
               {0, "You will be told when your question is answered."}

      expect(port, "test-1: Question sent.")
      expect(port, "test-1: Answer received.")
      assert {:ok, %{"test-run" => %{"workspace" => workspace}}, []} = Foreman.Runs.open(runs)
      assert workspace["terminals"] == ["ttest"]
      assert String.starts_with?(workspace["worktree"], checkout <> "-worktrees/")

      stop(port, "-INT", 130)
    end)

    assert File.read!(Path.join(home, "terminal")) == "live"
    assert CLI.run(["stage", "handoff"], "ttest", namespace) == {1, "Foreman is not running."}

    with_command(elixir, args, env, fn port ->
      expect(port, "Connected to docket.")
      assert CLI.run(["stage", "handoff"], "ttest", namespace) == {0, "Stage handoff set."}
      expect(port, "test-1: Run finished (stopped).")
      assert File.read!(Path.join(home, "terminal")) == "finished"
      assert File.read!(Path.join(home, "launches")) == "launch\n"

      assert {:ok,
              %{
                "test-run" => %{
                  "stage" => ["handoff"],
                  "status" => "finished",
                  "workspace" => %{"terminals" => []}
                }
              }, []} = Foreman.Runs.open(runs)

      assert {:ok, %{"test-run" => %{"workspace" => workspace}}, []} = Foreman.Runs.open(runs)
      assert File.dir?(workspace["worktree"])
      assert git!(checkout, ["rev-parse", "refs/heads/#{workspace["branch"]}"]) != ""
      stop(port)
    end)
  end

  for change <- [:clean, :dirty, :new_commit] do
    test "merged workspace cleanup with a #{change} worktree", %{home: home} do
      check_merged_workspace(home, unquote(change))
    end
  end

  defp check_merged_workspace(home, change) do
    checkout = fixture(home)
    File.touch!(Path.join(home, "merge-case"))
    {elixir, args, env} = command(home)
    {_, namespace} = List.keyfind(env, "FOREMAN_AGENT_NAMESPACE", 0)
    runs = Path.join(home, "state/foreman-run/runs")

    with_command(elixir, args, env, fn port ->
      expect(port, "test-1: Agent started in ttest.")
      assert {:ok, %{"test-run" => %{"workspace" => workspace}}, []} = Foreman.Runs.open(runs)
      %{"branch" => branch, "worktree" => tree} = workspace
      git!(checkout, ["config", "remote.origin.url", "https://github.com/acme/project.git"])
      pin = commit!(tree)
      prepare_merge(home, branch, pin)
      assert CLI.run(["stage", "handoff"], "ttest", namespace) == {0, "Stage handoff set."}
      assert {0, _} = CLI.run(["done", "Release"], "ttest", namespace)
      expect(port, "test-1: Merge approval asked for https://github.com/acme/project/pull/1.")
      File.touch!(Path.join(home, "approve"))
      expect(port, "test-1: Merged #{String.slice(pin, 0, 7)}.")

      case change do
        :clean -> :ok
        :dirty -> File.write!(Path.join(tree, "untracked.txt"), "Keep me")
        :new_commit -> commit!(tree)
      end

      # The kill stand-in lets us change Git after the finish is saved but before cleanup.
      File.touch!(Path.join(home, "end-agent"))

      case change do
        :clean ->
          expect(port, "test-1: Removed the merged worktree and local branch.")
          refute File.exists?(tree)
          assert git!(checkout, ["branch", "--list", branch]) == ""

        :dirty ->
          expect(port, "test-1: Workspace cleanup stopped: The worktree has uncommitted changes.")
          assert File.read!(Path.join(tree, "untracked.txt")) == "Keep me"
          assert String.trim(git!(checkout, ["rev-parse", "refs/heads/#{branch}"])) == pin

        :new_commit ->
          expect(
            port,
            "test-1: Workspace cleanup stopped: The local branch has commits outside the merged head."
          )

          assert File.dir?(tree)
          refute String.trim(git!(checkout, ["rev-parse", "refs/heads/#{branch}"])) == pin
      end

      assert {:ok, %{"test-run" => %{"last_outcome" => %{"outcome" => "merged"}}}, []} =
               Foreman.Runs.open(runs)
    end)
  end

  defp commit!(tree) do
    git!(tree, [
      "-c",
      "user.email=test@example.org",
      "-c",
      "user.name=Test",
      "commit",
      "--allow-empty",
      "-m",
      "Scratch"
    ])

    String.trim(git!(tree, ["rev-parse", "HEAD"]))
  end

  defp prepare_merge(home, branch, pin) do
    open = %{
      "number" => 1,
      "url" => "https://github.com/acme/project/pull/1",
      "state" => "OPEN",
      "baseRefName" => "main",
      "headRefName" => branch,
      "headRefOid" => pin,
      "isCrossRepository" => false,
      "mergeCommit" => nil
    }

    File.write!(Path.join(home, "pin"), pin)
    File.write!(Path.join(home, "open"), JSON.encode!(open))
    File.write!(Path.join(home, "listing"), JSON.encode!([open]))

    File.write!(
      Path.join(home, "merged"),
      JSON.encode!(%{open | "state" => "MERGED", "mergeCommit" => %{"oid" => pin}})
    )
  end

  defp fixture(home) do
    factory = Path.join(home, "factory")
    configure(home, factory)
    File.mkdir_p!(Path.join(factory, "workers/root"))

    File.write!(
      Path.join(factory, "workers/root/worker.md"),
      "---\nworkerRole: foreman\n---\nTest worker.\n"
    )

    File.write!(Path.join(factory, "factory.yaml"), """
    schemaVersion: "0.2.0"
    name: test
    repositories: []
    workerDefaults: {}
    blueprint:
      worker: root
      start: {to: work}
      stages:
        work: {worker: root, prompt: Work., to: handoff}
        handoff: {worker: root, prompt: Report., to: end}
    """)

    origin = Path.join(home, "origin")
    checkout = Path.join(home, "checkout")
    git!(home, ["init", "-b", "main", origin])

    git!(origin, [
      "-c",
      "user.email=test@example.org",
      "-c",
      "user.name=Test",
      "commit",
      "--allow-empty",
      "-m",
      "Base"
    ])

    git!(home, ["clone", origin, checkout])
    base = git!(checkout, ["rev-parse", "HEAD"]) |> String.trim()

    offer =
      JSON.encode!(%{
        "type" => "start",
        "id" => "d-1",
        "run" => "test-run",
        "ticket" => "test-1",
        "title" => "Test",
        "body" => "Test the command.",
        "project" => "test",
        "checkout" => checkout,
        "base_commit" => base
      })

    stop =
      JSON.encode!(%{
        "type" => "stop",
        "run" => "test-run",
        "id" => "d-3",
        "reason" => "Test complete"
      })

    File.write!(Path.join(home, "offer"), offer <> "\n")
    File.write!(Path.join(home, "stop"), stop <> "\n")

    program(home, "docket", ~S'''
    [ "$1" = connect ] || exit 2
    IFS= read -r hello || exit 2
    if [ -f "$SCRATCH/offered" ]; then
      printf '%s\n' '{"type":"hello","version":2,"runs":[{"run":"test-run","ticket":"test-1","state":"working"}]}'
    else
      printf '%s\n' '{"type":"hello","version":2,"runs":[]}'
      touch "$SCRATCH/offered"
      cat "$SCRATCH/offer"
    fi
    while IFS= read -r frame; do
      case "$frame" in
        *'"type":"ack"'*) continue ;;
      esac
      id=${frame#*'"id":"'}; id=${id%%'"'*}
      printf '{"type":"ack","id":"%s"}\n' "$id"
      case "$frame" in
        *'"type":"ask"'*)
          ask=${frame#*'"ask":"'}; ask=${ask%%'"'*}
          if [ -f "$SCRATCH/merge-case" ]; then
            while [ ! -f "$SCRATCH/approve" ]; do sleep 0.02; done
            printf '{"type":"answer","id":"d-2","run":"test-run","ask":"%s","outcome":"approved","commit":"%s"}\n' "$ask" "$(cat "$SCRATCH/pin")"
          else
            printf '{"type":"answer","id":"d-2","run":"test-run","ask":"%s","outcome":"answered","text":"Yes"}\n' "$ask"
          fi ;;
        *'"stage":["handoff"]'*) if [ ! -f "$SCRATCH/merge-case" ]; then cat "$SCRATCH/stop"; fi ;;
      esac
    done
    ''')

    program(home, "hc", ~S'''
    case "$1" in
      run)
        while [ "$#" -gt 0 ]; do
          case "$1" in
            --name) name=$2; shift ;;
            --cwd) dir=$2; shift ;;
            --) break ;;
          esac
          shift
        done
        for arg; do prompt=$arg; done
        printf '%s\n' "$prompt" > "$SCRATCH/prompt"
        printf 'launch\n' >> "$SCRATCH/launches"
        printf live > "$SCRATCH/terminal"
        printf '{"address":"ttest","state":"live","name":"%s","cwd":"%s"}\n' "$name" "$dir"
        ;;
      send) printf '{}\n' ;;
      kill)
        if [ -f "$SCRATCH/merge-case" ]; then
          while [ ! -f "$SCRATCH/end-agent" ]; do sleep 0.02; done
        fi
        printf finished > "$SCRATCH/terminal" ;;
      *) exit 2 ;;
    esac
    ''')

    program(home, "gh", ~S'''
    case "$1 $2" in
      'pr list') cat "$SCRATCH/listing" ;;
      'pr view') if [ -f "$SCRATCH/put" ]; then cat "$SCRATCH/merged"; else cat "$SCRATCH/open"; fi ;;
      'api --hostname') touch "$SCRATCH/put" ;;
      *) exit 2 ;;
    esac
    ''')

    checkout
  end

  defp configure(home, factory) do
    dir = Path.join(home, "config/foreman-run")
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, "settings.json"), JSON.encode!(%{"factory" => factory}))
  end

  defp program(home, name, text) do
    dir = Path.join(home, "bin")
    File.mkdir_p!(dir)
    path = Path.join(dir, name)
    File.write!(path, "#!/bin/sh\n" <> text)
    File.chmod!(path, 0o700)
  end

  defp git!(dir, args) do
    {out, 0} = System.cmd("git", args, cd: dir, stderr_to_stdout: true)
    out
  end

  defp code_paths do
    for path <- Path.wildcard(Path.join(Mix.Project.build_path(), "lib/*/ebin")),
        flag <- ["-pa", path],
        do: flag
  end

  defp command(home, prefix \\ "") do
    lock = %{family: :local, path: <<0, Path.basename(home)::binary>>}
    code = prefix <> "Foreman.RunCommand.main([], #{inspect(lock)})"

    {System.find_executable("elixir"), ["--erl", "+S 2:2 +Bd"] ++ code_paths() ++ ["-e", code],
     [
       {"XDG_CONFIG_HOME", Path.join(home, "config")},
       {"XDG_STATE_HOME", Path.join(home, "state")},
       {"PATH", Path.join(home, "bin") <> ":" <> System.fetch_env!("PATH")},
       {"FOREMAN_AGENT_NAMESPACE", Path.basename(home)},
       {"SCRATCH", home},
       {"RELEASE_ROOT", Path.join(home, "release with spaces")}
     ]}
  end

  defp with_command(executable, args, env, test) do
    port =
      Port.open({:spawn_executable, executable}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        {:line, 4096},
        {:args, args},
        {:env,
         Enum.map(env, fn {k, v} -> {String.to_charlist(to_string(k)), String.to_charlist(v)} end)}
      ])

    try do
      test.(port)
    after
      if Port.info(port), do: stop(port)
    end
  end

  defp expect(port, message) do
    receive do
      {^port, {:data, {:eol, <<stamp::binary-size(8), " ", ^message::binary>>}}} ->
        assert {:ok, _} = Time.from_iso8601(stamp)

      {^port, {:data, {:eol, _line}}} ->
        expect(port, message)

      {^port, {:exit_status, status}} ->
        flunk("Foreman exited with #{status} before: #{message}")
    after
      5_000 -> flunk("Foreman did not report: #{message}")
    end
  end

  defp stop(port, signal \\ "-TERM", status \\ 0) do
    {:os_pid, pid} = Port.info(port, :os_pid)
    {_, 0} = System.cmd("kill", [signal, to_string(pid)])
    assert_receive {^port, {:exit_status, ^status}}, 5_000
  end
end
