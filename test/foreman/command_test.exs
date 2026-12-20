defmodule Foreman.CommandTest do
  use ExUnit.Case, async: false

  alias Foreman.Command

  @shell_hook "block-dangerous-shell.sh"
  @commit_hook "block-sensitive-commit.sh"
  @checker_env "HOUSE_GUARD_CHECK_FILE"

  setup do
    id = :crypto.strong_rand_bytes(12) |> Base.url_encode64(padding: false)
    cwd = Path.join(System.tmp_dir!(), "foreman-command-#{id}")
    hooks = Path.join(cwd, "hooks")
    File.mkdir_p!(hooks)
    on_exit(fn -> File.rm_rf!(cwd) end)

    script!(hooks, @shell_hook, "exit 0")
    script!(hooks, @commit_hook, "exit 0")
    checker = Path.join(hooks, "check-file.py")
    File.write!(checker, "print('allow')\n")

    opts = [
      cwd: cwd,
      hooks_dir: hooks,
      destination_checker: checker,
      timeout: 1_000,
      effect: :read_only
    ]

    %{cwd: cwd, hooks: hooks, checker: checker, opts: opts}
  end

  describe "destination checker configuration" do
    setup %{opts: opts} do
      previous_env = System.get_env(@checker_env)
      previous_app = Application.fetch_env(:foreman, :destination_checker)

      on_exit(fn ->
        if previous_env,
          do: System.put_env(@checker_env, previous_env),
          else: System.delete_env(@checker_env)

        case previous_app do
          {:ok, path} -> Application.put_env(:foreman, :destination_checker, path)
          :error -> Application.delete_env(:foreman, :destination_checker)
        end
      end)

      System.delete_env(@checker_env)
      Application.delete_env(:foreman, :destination_checker)
      %{opts: Keyword.delete(opts, :destination_checker)}
    end

    test "an unconfigured checker fails closed before starting the command", ctx do
      script!(ctx.cwd, "mark", "touch marker")

      assert {:hook_unavailable, "check-file.py", reason} = Command.run("./mark", ctx.opts)
      assert reason =~ @checker_env
      refute File.exists?(Path.join(ctx.cwd, "marker"))
    end

    test "the checker configured by HOUSE_GUARD_CHECK_FILE runs", ctx do
      File.write!(ctx.checker, "open('checker-ran', 'w').close()\nprint('allow')\n")
      System.put_env(@checker_env, ctx.checker)

      assert {:ok, %{stdout: "ran"}} = Command.run("printf ran", ctx.opts)
      assert File.regular?(Path.join(ctx.cwd, "checker-ran"))
    end
  end

  test "a hook refusal keeps the command from writing its marker", ctx do
    script!(ctx.hooks, @commit_hook, "echo 'refused by policy' >&2; exit 2")
    script!(ctx.cwd, "mark", "touch marker")

    assert {:refused, @commit_hook, "refused by policy"} = Command.run("./mark", ctx.opts)
    refute File.exists?(Path.join(ctx.cwd, "marker"))
  end

  test "a missing hook fails closed", ctx do
    File.rm!(Path.join(ctx.hooks, @shell_hook))
    script!(ctx.cwd, "mark", "touch marker")

    assert {:hook_unavailable, @shell_hook, reason} = Command.run("./mark", ctx.opts)
    assert reason =~ "No such file"
    refute File.exists?(Path.join(ctx.cwd, "marker"))
  end

  test "a crashing hook fails closed", ctx do
    script!(ctx.hooks, @commit_hook, "kill -KILL $$")
    script!(ctx.cwd, "mark", "touch marker")

    assert {:hook_unavailable, @commit_hook, _reason} = Command.run("./mark", ctx.opts)
    refute File.exists?(Path.join(ctx.cwd, "marker"))
  end

  test "a timed-out command kills both recorded PIDs without blocking a concurrent command",
       ctx do
    script!(ctx.cwd, "hang", """
    trap '' TERM
    sleep 3 &
    printf '%s %s\\n' "$$" "$!" > pids.tmp
    mv pids.tmp pids
    wait
    """)

    slow = Task.async(fn -> Command.run("exec ./hang", ctx.opts) end)
    pids = recorded_pids!(ctx.cwd)
    assert {:ok, %{stdout: "moving"}} = Command.run("printf moving", ctx.opts)
    assert Task.yield(slow, 0) == nil
    assert Task.await(slow, 5_000) == :timeout
    assert_gone(pids)
  end

  test "a publish that acts then hangs returns result unknown and acts once", ctx do
    script!(ctx.cwd, "publish", """
    echo published >> actions
    sleep 3 &
    printf '%s %s\\n' "$$" "$!" > pids.tmp
    mv pids.tmp pids
    wait
    """)

    opts = Keyword.put(ctx.opts, :effect, {:may_act, "PR 42"})
    assert Command.run("exec ./publish", opts) == {:result_unknown, "result unknown: check PR 42"}
    assert File.read!(Path.join(ctx.cwd, "actions")) == "published\n"
    assert_gone(recorded_pids!(ctx.cwd))
  end

  test "an acting command killed by a signal has an unknown result", ctx do
    script!(ctx.cwd, "publish", "echo published >> actions; kill -KILL $$")

    opts = Keyword.put(ctx.opts, :effect, {:may_act, "PR 42"})
    assert Command.run("./publish", opts) == {:result_unknown, "result unknown: check PR 42"}
    assert File.read!(Path.join(ctx.cwd, "actions")) == "published\n"
  end

  test "a transient lookup retries through the hooks before returning a settled answer", ctx do
    script!(ctx.hooks, @shell_hook, "echo checked >> checks")

    script!(ctx.cwd, "lookup", """
    if [ ! -f attempts ]; then
      echo attempted >> attempts
      echo '{"mergeable":"UNKNOWN"}'
    else
      echo attempted >> attempts
      echo '{"mergeable":"MERGEABLE"}'
    fi
    """)

    assert Command.run("./lookup", ctx.opts) ==
             {:ok, %{stdout: ~s({"mergeable":"MERGEABLE"}\n), stderr: ""}}

    assert File.read!(Path.join(ctx.cwd, "attempts")) == "attempted\nattempted\n"
    assert File.read!(Path.join(ctx.cwd, "checks")) == "checked\nchecked\n"
  end

  test "a real failure is not transient even if it prints UNKNOWN", ctx do
    script!(ctx.cwd, "lookup", """
    echo attempted >> attempts
    echo '{"mergeable":"UNKNOWN"}'
    echo failed >&2
    exit 1
    """)

    assert Command.run("./lookup", ctx.opts) ==
             {:failed, %{status: 1, stdout: ~s({"mergeable":"UNKNOWN"}\n), stderr: "failed\n"}}

    assert File.read!(Path.join(ctx.cwd, "attempts")) == "attempted\n"
  end

  test "a lookup that stays transient exhausts a bounded set of attempts", ctx do
    script!(ctx.cwd, "lookup", "echo attempted >> attempts; echo '{\"mergeable\":\"UNKNOWN\"}'")

    assert Command.run("./lookup", ctx.opts) ==
             {:transient_exhausted, %{stdout: ~s({"mergeable":"UNKNOWN"}\n), stderr: ""}}

    assert File.read!(Path.join(ctx.cwd, "attempts")) == "attempted\nattempted\nattempted\n"
  end

  test "the destination checker must explicitly allow the same command and directory", ctx do
    script!(ctx.cwd, "mark", "touch marker")

    File.write!(ctx.checker, """
    import json
    import os
    import sys

    assert json.load(sys.stdin) == {'command': './mark', 'cwd': os.getcwd()}
    print('unexpected response')
    """)

    assert {:hook_unavailable, "check-file.py", reason} = Command.run("./mark", ctx.opts)
    assert reason =~ "unexpected response"
    refute File.exists?(Path.join(ctx.cwd, "marker"))
  end

  @tag :live_checker
  test "the live merge guard refuses a pinned PR with no Approve in a scratch project", ctx do
    hooks = Path.join(System.user_home!(), ".claude/hooks")
    checker = Foreman.LiveCheckerTestConfig.path()
    bin = Path.join(ctx.cwd, "bin")
    home = Path.join(ctx.cwd, "home")
    config = Path.join(home, ".config")
    data = Path.join(home, ".local/share")
    File.mkdir_p!(bin)
    File.mkdir_p!(Path.join(config, "docket"))
    File.touch!(Path.join(config, "docket/require-merge-approval"))
    File.ln_s!(shfmt!(hooks), Path.join(bin, "shfmt"))

    env = [
      {"HOME", home},
      {"XDG_CONFIG_HOME", config},
      {"XDG_DATA_HOME", data},
      {"HC_TERMINAL_ID", nil},
      {"GH_HOST", "github.com"},
      {"GH_REPO", nil}
    ]

    env =
      env ++ for({key, _} <- System.get_env(), String.starts_with?(key, "GIT_"), do: {key, nil})

    scratch = [cd: ctx.cwd, env: env, stderr_to_stdout: true]
    assert {_, 0} = System.cmd("git", ["init", "-q"], scratch)
    assert {_, 0} = System.cmd("docket", ["init", "--prefix", "demo"], scratch)
    assert File.regular?(Path.join(ctx.cwd, "docket.toml"))

    head = String.duplicate("a", 40)
    url = "https://github.com/example/foreman-command-fixture/pull/42"
    checkout = JSON.encode!(%{checkout: ctx.cwd, reason: "tracked"})

    missing =
      JSON.encode!(%{
        version: 1,
        pull: url,
        head: head,
        approved: false,
        approved_at: nil,
        reason: "missing"
      })

    script!(bin, "docket", """
    case "$*" in
      'pull checkout #{url} --json') echo checkout >> lookups; printf '%s\\n' '#{checkout}' ;;
      'pull show #{url} --json') echo show >> lookups; printf '%s\\n' '#{missing}' ;;
      *) exit 1 ;;
    esac
    """)

    script!(bin, "gh", "touch gh-ran; exit 1")
    env = [{"PATH", bin <> ":" <> System.fetch_env!("PATH")} | env]
    opts = Keyword.merge(ctx.opts, hooks_dir: hooks, destination_checker: checker, env: env)
    assert {:ok, %{stdout: "allowed"}} = Command.run("printf allowed", opts)

    command =
      "gh pr merge 42 --merge --repo example/foreman-command-fixture --match-head-commit #{head}"

    opts = Keyword.put(opts, :effect, {:may_act, "PR 42"})
    assert {:refused, @shell_hook, reason} = Command.run(command, opts)

    assert reason =~
             "No approval on record for #{url}. Wait for owner approval of the current head."

    assert File.read!(Path.join(ctx.cwd, "lookups")) == "checkout\nshow\n"
    refute File.exists?(Path.join(ctx.cwd, "gh-ran"))
  end

  test "killing the BEAM also cleans up the in-flight command group", ctx do
    script!(ctx.cwd, "hang", """
    sleep 8 &
    printf '%s %s\\n' "$$" "$!" > pids.tmp
    mv pids.tmp pids
    wait
    """)

    opts = Keyword.put(ctx.opts, :timeout, 8_000)

    expression = """
    File.write!(#{inspect(Path.join(ctx.cwd, "beam.pid"))}, System.pid())
    Foreman.Command.run("exec ./hang", #{inspect(opts)})
    """

    elixir = System.find_executable("elixir")
    ebin = Command |> :code.which() |> Path.dirname() |> Path.expand()

    beam =
      Port.open({:spawn_executable, elixir}, [
        {:args, ["--erl", "+S 2:2", "-pa", ebin, "-e", expression]},
        {:cd, ctx.cwd},
        :binary,
        :exit_status
      ])

    pids = recorded_pids!(ctx.cwd)
    assert {:os_pid, pid} = Port.info(beam, :os_pid)
    assert File.read!(Path.join(ctx.cwd, "beam.pid")) == Integer.to_string(pid)
    assert {_, 0} = System.cmd("kill", ["-KILL", Integer.to_string(pid)])
    assert_receive {^beam, {:exit_status, _}}, 2_000
    assert_gone(pids)
  end

  test "oversized output is not returned as a successful acting result", ctx do
    opts = Keyword.put(ctx.opts, :effect, {:may_act, "scratch artifact"})

    assert Command.run("head -c 9000000 /dev/zero", opts) ==
             {:result_unknown, "result unknown: check scratch artifact"}
  end

  defp shfmt!(hooks) do
    path = System.find_executable("shfmt") || flunk("the house hooks require shfmt")

    if String.contains?(path, "/mise/shims/") do
      assert {resolved, 0} = System.cmd("mise", ["which", "shfmt"], cd: hooks)
      String.trim(resolved)
    else
      path
    end
  end

  defp recorded_pids!(cwd) do
    path = Path.join(cwd, "pids")
    eventually(fn -> File.exists?(path) end)
    path |> File.read!() |> String.split()
  end

  defp assert_gone(pids) do
    assert length(pids) == 2

    for pid <- pids,
        do:
          eventually(fn ->
            match?({_, 1}, System.cmd("kill", ["-0", pid], stderr_to_stdout: true))
          end)
  end

  defp eventually(check, deadline \\ System.monotonic_time(:millisecond) + 2_000) do
    unless check.() do
      assert System.monotonic_time(:millisecond) < deadline, "condition not met before deadline"

      receive do
      after
        10 -> eventually(check, deadline)
      end
    end
  end

  defp script!(dir, name, body) do
    path = Path.join(dir, name)
    File.write!(path, "#!/bin/sh\n" <> body <> "\n")
    File.chmod!(path, 0o700)
    path
  end
end
