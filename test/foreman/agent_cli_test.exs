defmodule Foreman.AgentCLITest do
  use ExUnit.Case, async: true

  alias Foreman.Agent.{CLI, Local}
  alias Foreman.Connect.Session

  defmodule Peer do
    @behaviour Foreman.Connect.Transport

    @impl true
    def open({_, [observer]}, _) do
      send(observer, {:peer, self()})
      {:ok, observer}
    end

    @impl true
    def write(observer, line) do
      send(observer, {:frame, JSON.decode!(IO.iodata_to_binary(line))})
      :ok
    end

    @impl true
    def close(_), do: :ok
  end

  defmodule Clear do
    @behaviour Foreman.Agent.BranchFacts
    @impl true
    def check(_workspace), do: {:ok, %{unmerged_commits?: false, open_pull_request?: false}}
  end

  defmodule Unmerged do
    @behaviour Foreman.Agent.BranchFacts
    @impl true
    def check(_workspace), do: {:ok, %{unmerged_commits?: true, open_pull_request?: false}}
  end

  defmodule OpenPR do
    @behaviour Foreman.Agent.BranchFacts
    @impl true
    def check(_workspace), do: {:ok, %{unmerged_commits?: false, open_pull_request?: true}}
  end

  defmodule Accept do
    @behaviour Foreman.Connect.Handler
    @impl true
    def handle({:offer, _}, _), do: :accept
    def handle(_, _), do: :ok
  end

  setup do
    namespace = Base.encode16(:crypto.strong_rand_bytes(8), case: :lower)
    {uid, 0} = System.cmd("id", ["-u"])
    folder = "/tmp/foreman-agent-#{String.trim(uid)}-#{namespace}"
    on_exit(fn -> File.rm_rf!(folder) end)
    %{namespace: namespace, socket_folder: folder}
  end

  @tag :tmp_dir
  test "stage reports a nested stage through the local connection", context do
    start_foreman(context)
    assert {0, "Stage build/research set."} = cli(context, ["stage", "build/research"])

    assert_receive {:frame,
                    %{"type" => "progress", "run" => "r1", "stage" => ["build", "research"]}}
  end

  @tag :tmp_dir
  test "a question carries the agent's prompt and choices with foreman-assigned IDs", context do
    start_foreman(context)
    enter_stage(context)

    assert {0, "You will be told when your question is answered."} =
             cli(context, [
               "ask",
               "question",
               "Which source?",
               "--title",
               "Sources",
               "--option",
               "A",
               "--option",
               "B",
               "--recommendation",
               "A",
               "--evidence",
               "note.md"
             ])

    assert_receive {:frame,
                    %{
                      "type" => "ask",
                      "kind" => "question",
                      "run" => "r1",
                      "ask" => ask,
                      "id" => id,
                      "content" => %{
                        "title" => "Sources",
                        "text" => "Which source?",
                        "options" => ["A", "B"],
                        "recommendation" => "A",
                        "evidence" => ["note.md"]
                      }
                    }}

    assert is_binary(ask) and byte_size(ask) > 0
    assert is_binary(id) and byte_size(id) > 0
  end

  @tag :tmp_dir
  test "pictures pass the board's content without exposing the connection protocol", context do
    start_foreman(context)
    enter_stage(context)
    path = Path.join(context.tmp_dir, "picture choices.json")

    content = %{
      "title" => "Layout",
      "text" => "Which layout?",
      "options" => ["A"],
      "design_options" => %{"A" => %{"Overview" => %{"after" => "after.png"}}}
    }

    File.write!(path, JSON.encode!(content))

    assert {0, "You will be told when your pictures are reviewed."} =
             cli(context, ["ask", "pictures", path])

    assert_receive {:frame, %{"type" => "ask", "kind" => "pictures", "content" => ^content}}
  end

  @tag :tmp_dir
  test "done sends a done finish with the summary when the branch is clear", context do
    start_foreman(context, Clear)
    enter_stage(context)
    assert {0, "Run finished."} = cli(context, ["done", "Research complete."])

    assert_receive {:frame,
                    %{"type" => "finish", "outcome" => "done", "summary" => "Research complete."}}
  end

  @tag :tmp_dir
  test "abort requires a reason and does not require a clear branch", context do
    start_foreman(context, Unmerged)
    enter_stage(context)

    assert {1, "Use foreman abort followed by one reason."} = cli(context, ["abort", " "])
    refute_received {:frame, _}

    assert {0, "Run stopped."} = cli(context, ["abort", "Cannot choose the wording."])

    assert_receive {:frame,
                    %{
                      "type" => "finish",
                      "outcome" => "stopped",
                      "summary" => "Cannot choose the wording."
                    }}
  end

  @tag :tmp_dir
  test "done refuses a branch with unmerged commits", context do
    start_foreman(context, Unmerged)
    enter_stage(context)

    assert {1, "You cannot finish while this branch has unmerged commits."} =
             cli(context, ["done", "Skip the merge."])

    refute_received {:frame, _}
  end

  @tag :tmp_dir
  test "done refuses a branch with an open pull request", context do
    start_foreman(context, OpenPR)
    enter_stage(context)

    assert {1, "You cannot finish while this branch has an open pull request."} =
             cli(context, ["done", "Skip the merge."])

    refute_received {:frame, _}
  end

  @tag :tmp_dir
  test "refused stages name the paths the factory allows next", context do
    start_foreman(context)

    assert {1,
            "Stage review is not allowed next. You can enter these stages next: build, build/research, test."} =
             cli(context, ["stage", "review"])

    refute_received {:frame, _}
    enter_stage(context)
    assert {1, "No stage is allowed next."} = cli(context, ["stage", "review"])
    refute_received {:frame, _}
  end

  @tag :tmp_dir
  test "a session refusal without allowed paths keeps its sentence", context do
    start_foreman(context)
    enter_stage(context)
    assert {0, _} = cli(context, ["ask", "question", "Continue?"])
    assert_receive {:frame, %{"type" => "ask", "content" => %{"text" => "Continue?"}}}

    assert {1, "This event is not available in the run's current state."} =
             cli(context, ["stage", "build"])

    refute_received {:frame, _}
  end

  @tag :tmp_dir
  test "agents cannot request merge approval or choose a finish outcome", context do
    start_foreman(context, Clear)
    enter_stage(context)
    assert {1, "Only foreman can ask for merge approval."} = cli(context, ["ask", "merge"])

    assert {1, "Only the lead worker can name merge checks."} =
             cli(context, ["done", "--outcome=merged", "Summary"])

    assert {:error, _} = Local.call(context.namespace, "t1", ["ask", "merge", %{}])
    assert {:error, _} = Local.call(context.namespace, "t1", ["done", "merged", "Summary"])
    refute_received {:frame, _}
  end

  @tag :tmp_dir
  test "an unrecorded terminal cannot address a run", context do
    start_foreman(context)

    assert {1, "This terminal does not belong to a run."} =
             CLI.run(["stage", "build"], "t-unrecorded", context.namespace)

    assert {1, "This terminal does not belong to a run."} =
             CLI.run(["stage", "build"], nil, context.namespace)

    assert {0, _} = CLI.run(["stage", "build"], "t2", context.namespace)
    assert_receive {:frame, %{"type" => "progress", "run" => "r1"}}
  end

  test "a command can tell when foreman is not running", context do
    assert {1, "Foreman is not running."} = cli(context, ["stage", "build"])
  end

  @tag :tmp_dir
  test "agent commands will not use a socket directory other users can access", context do
    start_foreman(context)
    assert Bitwise.band(File.stat!(context.socket_folder).mode, 0o777) == 0o700
    File.chmod!(context.socket_folder, 0o750)
    assert {1, "Foreman is not running."} = cli(context, ["stage", "build"])
    refute_received {:frame, _}
  end

  defp enter_stage(context) do
    assert {0, _} = cli(context, ["stage", "build/research"])
    assert_receive {:frame, %{"type" => "progress"}}
  end

  defp cli(context, argv), do: CLI.run(argv, "t1", context.namespace)

  defp start_foreman(context, facts \\ nil) do
    factory = %{
      manifest: %{
        "blueprint" => %{
          "start" => %{"to" => [%{"stage" => "build"}, %{"stage" => "test"}]},
          "stages" => %{
            "build" => %{
              "start" => %{"to" => "research"},
              "stages" => %{"research" => %{"to" => "end"}},
              "to" => "end"
            },
            "test" => %{"to" => "end"}
          }
        }
      }
    }

    session =
      start_supervised!(
        {Session,
         factory: factory,
         cwd: context.tmp_dir,
         runs_folder: context.tmp_dir,
         handler: {Accept, nil},
         transport: Peer,
         command: {"peer", [self()]}}
      )

    assert_receive {:peer, ^session}
    assert_receive {:frame, %{"type" => "hello"}}
    receive_frame(session, %{"type" => "hello", "version" => 2, "runs" => []})

    receive_frame(session, %{
      "type" => "start",
      "run" => "r1",
      "id" => "d1",
      "ticket" => "demo-1",
      "title" => "Demo",
      "body" => "",
      "project" => "demo",
      "checkout" => context.tmp_dir,
      "base_commit" => String.duplicate("a", 40)
    })

    assert_receive {:frame, %{"type" => "ack", "id" => "d1"}}

    assert :ok =
             Session.record_workspace(session, "r1", %{
               "terminals" => ["t1", "t2"],
               "worktree" => context.tmp_dir,
               "base_commit" => String.duplicate("a", 40),
               "branch" => "feature"
             })

    opts =
      [session: session, namespace: context.namespace] ++
        if(facts, do: [branch_facts: facts], else: [])

    start_supervised!({Local, opts})
    session
  end

  defp receive_frame(session, frame),
    do: send(session, {self(), {:data, JSON.encode!(frame) <> "\n"}})
end
