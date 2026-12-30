defmodule Foreman.ConnectSessionTest do
  use ExUnit.Case, async: true

  alias Foreman.{FactorySpec, Runs}
  alias Foreman.Connect.Session
  import ExUnit.CaptureLog

  @fixture Path.expand("../../priv/docket_connect/connect.conversations", __DIR__)
  @ofs Path.expand("../fixtures/ofs", __DIR__)

  defmodule Peer do
    @behaviour Foreman.Connect.Transport

    @impl true
    def open({_program, [observer]}, _cwd) do
      connection = make_ref()
      send(observer, {:opened, connection})
      {:ok, {observer, connection}}
    end

    @impl true
    def write({observer, connection}, bytes) do
      send(observer, {:written, connection, IO.iodata_to_binary(bytes)})
      :ok
    end

    @impl true
    def close({observer, connection}) do
      send(observer, {:closed, connection})
      :ok
    end
  end

  @tag :tmp_dir
  test "hello is the first line on a new connection", %{tmp_dir: folder} do
    {_, connection} = start_session(folder)
    expect_frame(connection, %{"type" => "hello", "version" => 2, "runs" => []})
  end

  @tag :tmp_dir
  test "ending a saved run omits it from the next hello and prevents it from being offered again",
       %{tmp_dir: folder} do
    seed_run(folder, "run-ended")
    seed_run(folder, "run-kept")
    {_, child} = start_session(folder)
    expect_frame(child, hello(["run-ended", "run-kept"]))
    assert :ok = stop_supervised(Session)

    assert {:ok, _} =
             Foreman.SavedRunsCommand.run(["end-run", "run-ended", "trial stopped"], folder,
               lock_address: %{family: :local, path: <<0, "foreman.test.ended">>}
             )

    {session, child} = start_session(folder, handler: {Handler, {self(), :accept}})
    expect_frame(child, hello(["run-kept"]))
    receive_frame(session, child, hello([]))
    receive_frame(session, child, Map.put(offer("run-ended"), "id", "d-reoffer"))
    expect_frame(child, %{"type" => "ack", "id" => "d-reoffer"})
    refute_received {:effect, {:start, _}}
  end

  defmodule Handler do
    @behaviour Foreman.Connect.Handler

    @impl true
    def handle({:offer, _}, {_, :raise_on_start}), do: :accept
    def handle({:offer, _}, {_, decision}), do: decision
    def handle({:start, _}, {_, :raise_on_start}), do: raise("handler failed")
    def handle(effect, {observer, _}), do: send(observer, {:effect, effect})
  end

  @tag :tmp_dir
  test "a failed run write sends nothing and the offer can be applied after the store is restored",
       %{tmp_dir: dir} do
    folder = Path.join(dir, "runs")
    {session, child} = start_session_with_hello(folder, handler: {Handler, {self(), :accept}})
    original = Path.join(dir, "original")
    File.rename!(folder, original)
    File.write!(folder, "not a directory")
    offer = offer("run-1")

    receive_frame(session, child, offer)

    assert_received {:effect,
                     {:problem, %{code: :unavailable, operation: :persist, run: "run-1"}}}

    refute_received {:written, _, _}
    refute_received {:effect, {:start, _}}

    File.rm!(folder)
    File.rename!(original, folder)
    assert {:ok, %{}, []} = Foreman.Runs.open(folder)
    receive_frame(session, child, offer)
    expect_frame(child, %{"type" => "ack", "id" => "d-1"})
    assert_received {:effect, {:start, ^offer}}
    assert {:ok, %{"run-1" => %{"status" => "offered"}}, []} = Foreman.Runs.open(folder)
  end

  @tag :tmp_dir
  test "a start with no handler decision is declined with a saved failed finish", %{
    tmp_dir: folder
  } do
    {session, child} = start_session_with_hello(folder, handler: {Handler, {self(), nil}})
    receive_frame(session, child, offer("run-1"))
    expect_frame(child, %{"type" => "ack", "id" => "d-1"})
    assert %{"type" => "finish", "outcome" => "failed", "summary" => sentence} = take_frame(child)
    assert sentence == "No Foreman handler accepted the run."

    assert {:ok, %{"run-1" => %{"status" => "finished", "outbox" => [%{"outcome" => "failed"}]}},
            []} =
             Foreman.Runs.open(folder)

    refute_received {:effect, {:start, _}}
  end

  @tag :tmp_dir
  test "local requests get distinct ids after an acknowledged request and a session restart",
       %{tmp_dir: folder} do
    {session, child} = start_session_with_hello(folder, handler: {Handler, {self(), :accept}})
    receive_frame(session, child, offer("run-1"))
    expect_frame(child, %{"type" => "ack", "id" => "d-1"})

    frame = %{"type" => "progress", "run" => "run-1", "stage" => [], "note" => "Starting"}
    assert {:ok, id} = Session.request(session, {:send, :agent, frame})
    expect_frame(child, Map.put(frame, "id", id))
    receive_frame(session, child, %{"type" => "ack", "id" => id})
    assert {:ok, %{"run-1" => %{"outbox" => []}}, []} = Foreman.Runs.open(folder)

    assert :ok = stop_supervised(Session)
    {session, child} = start_session(folder)
    expect_frame(child, hello(["run-1"]))
    receive_frame(session, child, hello([]))

    ask = %{
      "type" => "ask",
      "kind" => "question",
      "ask" => "next",
      "run" => "run-1",
      "content" => %{"title" => "Next", "text" => "Which?"}
    }

    assert {:ok, new_id} = Session.request(session, {:send, :agent, ask})
    refute new_id == id
    expect_frame(child, Map.put(ask, "id", new_id))
  end

  @tag :tmp_dir
  test "recorded terminals still identify their run after a restart", %{tmp_dir: folder} do
    {session, child} = start_session_with_hello(folder, handler: {Handler, {self(), :accept}})
    receive_frame(session, child, offer("run-1"))
    expect_frame(child, %{"type" => "ack", "id" => "d-1"})

    workspace = %{
      "terminals" => ["t1", "machine/t2"],
      "worktree" => folder,
      "base_commit" => String.duplicate("1", 40),
      "branch" => "feature"
    }

    assert :ok = Session.record_workspace(session, "run-1", workspace)
    assert :ok = stop_supervised(Session)
    {session, child} = start_session(folder)
    expect_frame(child, hello(["run-1"]))
    receive_frame(session, child, hello([]))

    assert {:ok, %{"run" => "run-1", "workspace" => ^workspace}} =
             Session.run_for_terminal(session, "machine/t2")

    assert {:ok, %{"run" => "run-1"}} = Session.run_for_terminal(session, "t1")
    assert {:error, %{code: :unknown_run}} = Session.run_for_terminal(session, "machine/t3")
  end

  @tag :tmp_dir
  test "pending frames retry on a timer until acknowledged or permanently refused", %{
    tmp_dir: folder
  } do
    {session, child} =
      start_session_with_hello(folder, handler: {Handler, {self(), :accept}}, retry_interval: 13)

    receive_frame(session, child, offer("run-1"))
    expect_frame(child, %{"type" => "ack", "id" => "d-1"})

    progress = %{"type" => "progress", "run" => "run-1", "stage" => [], "note" => "Starting"}
    assert {:ok, id} = Session.request(session, {:send, :agent, progress})
    sent = Map.put(progress, "id", id)
    expect_frame(child, sent)
    fire(session, take_timer(:retry, 13))
    expect_frame(child, sent)

    refusal = %{"type" => "refusal", "id" => id, "code" => "unavailable", "message" => "Later."}
    receive_frame(session, child, refusal)
    assert_received {:effect, {:refusal, ^refusal, ^sent}}
    fire(session, take_timer(:retry, 13))
    expect_frame(child, sent)

    timer = take_timer(:retry, 13)
    receive_frame(session, child, %{"type" => "ack", "id" => id})
    fire(session, timer)
    refute_received {:written, _, _}
    refute_received {:timer, :retry, _, _}

    finish = %{
      "type" => "finish",
      "run" => "run-1",
      "outcome" => "failed",
      "summary" => "Stopped."
    }

    assert {:ok, id} = Session.request(session, {:send, :foreman, finish})
    expect_frame(child, Map.put(finish, "id", id))
    timer = take_timer(:retry, 13)
    receive_frame(session, child, %{refusal | "id" => id, "code" => "not_allowed"})
    fire(session, timer)
    refute_received {:written, _, _}
    refute_received {:timer, :retry, _, _}
  end

  @tag :tmp_dir
  test "a killed session leaves an outbox that is replayed only after the next peer hello", %{
    tmp_dir: folder
  } do
    {session, child} = start_session_with_hello(folder, handler: {Handler, {self(), :accept}})
    receive_frame(session, child, offer("run-1"))
    expect_frame(child, %{"type" => "ack", "id" => "d-1"})
    progress = %{"type" => "progress", "run" => "run-1", "stage" => [], "note" => "Starting"}
    assert {:ok, id} = Session.request(session, {:send, :foreman, progress})
    frame = Map.put(progress, "id", id)
    expect_frame(child, frame)
    monitor = Process.monitor(session)
    Process.exit(session, :kill)
    assert_receive {:DOWN, ^monitor, :process, ^session, :killed}
    assert {:ok, %{"run-1" => %{"outbox" => [^frame]}}, []} = Runs.open(folder)

    {session, child} = start_session(folder)
    expect_frame(child, hello(["run-1"]))
    refute_received {:written, _, _}
    assert {:error, %{code: :unavailable}} = Session.request(session, {:send, :agent, progress})
    receive_frame(session, child, hello([]))
    expect_frame(child, frame)
    receive_frame(session, child, %{"type" => "ack", "id" => id})
    assert {:ok, %{"run-1" => %{"outbox" => []}}, []} = Runs.open(folder)
  end

  @tag :tmp_dir
  test "a partial line is delivered only when its newline arrives", %{tmp_dir: folder} do
    {session, child} = start_session_with_hello(folder, handler: {Handler, {self(), :accept}})
    offer = offer("run-1")
    line = JSON.encode!(offer)
    <<first::binary-size(20), rest::binary>> = line

    bytes(session, child, first)
    refute_received {:effect, _}
    refute_received {:written, _, _}
    bytes(session, child, rest <> "\n")
    expect_frame(child, %{"type" => "ack", "id" => "d-1"})
    assert_received {:effect, {:start, ^offer}}
  end

  @tag :tmp_dir
  test "over-long and malformed lines count once each; numbering resets on reconnect",
       %{tmp_dir: folder} do
    {session, child} = start_session_with_hello(folder, handler: {Handler, {self(), :accept}})
    receive_frame(session, child, %{"type" => "ack", "id" => "unused"})
    bytes(session, child, "\n")
    expect_refusal(child, 3)
    assert_received {:effect, {:problem, %{code: :invalid, line_number: 3, line: ""}}}

    bytes(session, child, String.duplicate("x", 1_048_576))
    bytes(session, child, "x")
    refute_received {:effect, _}
    bytes(session, child, "\n{\n")
    expect_refusal(child, 4)
    expect_refusal(child, 5)
    assert_received {:effect, {:problem, %{code: :invalid, line_number: 4}}}
    assert_received {:effect, {:problem, %{code: :invalid, line_number: 5, line: "{"}}}
    refute_received {:written, _, _}

    exit_child(session, child)
    fire(session, take_timer(:reconnect, 250))
    child = opened()
    expect_frame(child, hello([]))
    bytes(session, child, "\n")
    assert_received {:effect, {:problem, %{code: :invalid, line_number: 1, line: ""}}}
    refute_received {:written, _, _}
    receive_frame(session, child, hello([]))
    bytes(session, child, "{\n")
    expect_refusal(child, 3)
  end

  defp expect_refusal(child, line),
    do:
      expect_frame(child, %{
        "type" => "refusal",
        "id" => nil,
        "line" => line,
        "reason" => "unparseable"
      })

  @tag :tmp_dir
  test "a bad hello closes with backoff and a good hello resets the delay", %{tmp_dir: folder} do
    {session, child} = start_session(folder, reconnect_delay: 5, reconnect_ceiling: 20)
    expect_frame(child, hello([]))
    receive_frame(session, child, %{hello([]) | "version" => 1})
    assert_closed(child)
    refute_received {:written, _, _}
    fire(session, take_timer(:reconnect, 5))
    child = opened()
    expect_frame(child, hello([]))
    receive_frame(session, child, %{hello([]) | "version" => 1})
    assert_closed(child)
    refute_received {:written, _, _}
    fire(session, take_timer(:reconnect, 10))
    child = opened()
    expect_frame(child, hello([]))
    receive_frame(session, child, hello([]))
    exit_child(session, child)
    take_timer(:reconnect, 5)
  end

  @tag :tmp_dir
  test "an exited child is replaced after the configured delay and hello reads the store again",
       %{tmp_dir: folder} do
    {session, child} = start_session(folder, reconnect_delay: 7, reconnect_ceiling: 10)
    expect_frame(child, hello([]))

    seed_run(folder, "another-run")
    assert {:ok, saved, []} = Foreman.Runs.open(folder)
    exit_child(session, child)
    timer = take_timer(:reconnect, 7)
    refute_received {:opened, _}
    assert {:ok, ^saved, []} = Runs.open(folder)

    fire(session, timer)
    child = opened()
    expect_frame(child, hello(["another-run"]))

    exit_child(session, child)
    fire(session, take_timer(:reconnect, 10))
    expect_frame(opened(), hello(["another-run"]))
  end

  @tag :tmp_dir
  test "an unreadable snapshot is reported and left alone", %{tmp_dir: folder} do
    bad = Path.join(folder, "bad.json")
    File.write!(bad, "{")
    {_, child} = start_session(folder, handler: {Handler, {self(), :accept}})
    assert_received {:effect, {:unreadable_run, %{file: "bad.json", reason: :invalid_record}}}
    expect_frame(child, hello([]))
    assert File.read!(bad) == "{"
  end

  @tag :tmp_dir
  test "a handler that raises after a saved start cannot undo it or kill the session", %{
    tmp_dir: folder
  } do
    {session, child} =
      start_session_with_hello(folder, handler: {Handler, {self(), :raise_on_start}})

    offer = offer("run-1")

    log =
      capture_log(fn ->
        send(session, {child, {:data, JSON.encode!(offer) <> "\n"}})

        result =
          try do
            :sys.get_state(session)
          catch
            :exit, _ -> :down
          end

        refute result == :down
      end)

    assert log =~ "Docket effect handler raised RuntimeError"
    expect_frame(child, %{"type" => "ack", "id" => "d-1"})
    assert {:ok, %{"run-1" => %{"status" => "offered"}}, []} = Runs.open(folder)
    receive_frame(session, child, offer)
    expect_frame(child, %{"type" => "ack", "id" => "d-1"})
    assert Process.alive?(session)
  end

  @tag :tmp_dir
  test "replays the recorded question, duplicate progress, and lost answer ack", %{tmp_dir: dir} do
    factory = conversation_factory(dir)
    folder = Path.join(dir, "runs")

    {session, child} =
      start_session(folder, factory: factory, handler: {Handler, {self(), :accept}})

    expect_frame(child, recorded(3))
    receive_frame(session, child, recorded(4))
    receive_frame(session, child, recorded(5))
    expect_frame(child, recorded(6))

    progress = request_recorded(session, child, :agent, 7)
    # The retry crosses the first ack in transit, so both copies reach Docket.
    fire(session, take_timer(:retry, 5_000))
    expect_frame(child, %{recorded(9) | "id" => progress})
    receive_frame(session, child, %{recorded(8) | "id" => progress})
    receive_frame(session, child, %{recorded(10) | "id" => progress})

    ask = request_recorded(session, child, :agent, 11)
    receive_frame(session, child, %{recorded(12) | "id" => ask})
    receive_frame(session, child, recorded(13))
    assert_received {:effect, {:answer, %{"id" => "d-2", "option" => "Handbook"}}}
    # Docket does not receive this first copy.
    expect_frame(child, recorded(18))

    assert {:ok, %{"run-1" => %{"last_outcome" => %{"outcome" => "answered"}}}, []} =
             Runs.open(folder)

    exit_child(session, child)
    fire(session, take_timer(:reconnect, 250))
    child = opened()
    expect_frame(child, recorded(15))
    receive_frame(session, child, recorded(16))
    receive_frame(session, child, recorded(17))
    expect_frame(child, recorded(18))
    refute_received {:effect, {:answer, _}}

    facts = %{unmerged_commits?: false, open_pull_request?: false}
    finish = request_recorded(session, child, :agent, 19, facts)
    receive_frame(session, child, %{recorded(20) | "id" => finish})
    assert {:ok, %{"run-1" => %{"status" => "finished", "outbox" => []}}, []} = Runs.open(folder)
    refute_received {:written, _, _}
  end

  @tag :tmp_dir
  test "replays the recorded changed PR head and answers at both pins", %{tmp_dir: folder} do
    {session, child} = resume_working_run(folder, "run-2")

    for {ask_line, ack_line, answer_line, reply_line} <- [{23, 24, 25, 26}, {27, 28, 29, 30}] do
      id = request_recorded(session, child, :foreman, ask_line)
      receive_frame(session, child, %{recorded(ack_line) | "id" => id})
      answer = recorded(answer_line)
      receive_frame(session, child, answer)
      expect_frame(child, recorded(reply_line))
      assert_received {:effect, {:answer, ^answer}}
    end

    assert {:ok,
            %{
              "run-2" => %{
                "last_outcome" => %{"outcome" => "approved", "commit" => pin},
                "outbox" => []
              }
            }, []} = Runs.open(folder)

    assert pin == recorded(29)["commit"]
    refute_received {:written, _, _}
  end

  @tag :tmp_dir
  test "replays the recorded stop and unknown-run refusal", %{tmp_dir: folder} do
    {session, child} = resume_working_run(folder, "run-3")
    stop = recorded(33)
    receive_frame(session, child, stop)
    expect_frame(child, recorded(34))
    assert_received {:effect, {:stop, ^stop}}
    id = request_recorded(session, child, :foreman, 35)
    receive_frame(session, child, %{recorded(36) | "id" => id})

    # The missing-run probe in line 37 represents a sender other than Session:
    # this session refuses it locally before Docket can see it.
    assert {:error, %{code: :unknown_run, message: "Foreman does not hold this run."}} =
             Session.request(session, {:send, :foreman, Map.delete(recorded(37), "id")})

    refusal = recorded(38)
    receive_frame(session, child, refusal)
    assert_received {:effect, {:refusal, ^refusal, nil}}
    assert {:ok, %{"run-3" => %{"status" => "finished", "outbox" => []}}, []} = Runs.open(folder)
    refute_received {:written, _, _}
  end

  @tag :tmp_dir
  test "replays the recorded refusals without consuming a rejected answer", %{tmp_dir: folder} do
    {session, child} = start_session_with_hello(folder, handler: {Handler, {self(), :accept}})
    bytes(session, child, "{\n")
    expect_frame(child, recorded(41))
    assert_received {:effect, {:problem, %{code: :invalid, line_number: 2}}}

    receive_frame(session, child, recorded(5))
    expect_frame(child, recorded(6))
    progress = %{"type" => "progress", "run" => "run-1", "stage" => [], "note" => "Setup"}
    assert {:ok, progress_id} = Session.request(session, {:send, :agent, progress})
    expect_frame(child, Map.put(progress, "id", progress_id))
    receive_frame(session, child, %{recorded(8) | "id" => progress_id})
    ask = request_recorded(session, child, :agent, 11)
    receive_frame(session, child, %{recorded(12) | "id" => ask})
    assert {:ok, %{"run-1" => %{"status" => "waiting"}} = waiting, []} = Runs.open(folder)

    answer = recorded(13)
    receive_frame(session, child, %{answer | "outcome" => "future_answer"})
    expect_frame(child, recorded(42))
    assert_received {:effect, {:problem, %{code: :invalid}}}
    refute_received {:effect, {:answer, _}}
    refute_received {:written, _, _}
    assert {:ok, ^waiting, []} = Runs.open(folder)

    exit_child(session, child)
    fire(session, take_timer(:reconnect, 250))
    child = opened()
    expect_frame(child, recorded(15))
    receive_frame(session, child, %{"type" => "hello", "version" => 3})
    {_observer, connection} = child

    assert_received event
                    when elem(event, 0) in [:written, :closed] and elem(event, 1) == connection

    assert {:written, ^connection, line} = event
    assert JSON.decode!(line) == recorded(43)
    assert_closed(child)
    assert_received {:effect, {:problem, %{code: :out_of_date}}}
    assert {:ok, ^waiting, []} = Runs.open(folder)

    fire(session, take_timer(:reconnect, 500))
    child = opened()
    expect_frame(child, recorded(15))
    receive_frame(session, child, recorded(16))
    receive_frame(session, child, recorded(17))
    expect_frame(child, recorded(18))
    assert_received {:effect, {:answer, ^answer}}
    assert {:ok, %{"run-1" => %{"status" => "working", "asks" => asks}}, []} = Runs.open(folder)
    assert asks == %{}

    receive_frame(session, child, recorded(17))
    expect_frame(child, recorded(18))
    refute_received {:effect, {:answer, _}}
    refute_received {:written, _, _}
  end

  @tag :tmp_dir
  test "the port writes newline-terminated UTF-8 and notices the child exit", %{tmp_dir: folder} do
    # head echoes exactly one line and exits. Foreman's hello with known run IDs
    # is intentionally invalid as Docket's echo: its runs must be objects.
    seed_run(folder, "café")

    opts = [
      runs_folder: folder,
      cwd: folder,
      factory: minimal_factory(),
      command: {"head", ["-n", "1"]},
      handler: {Handler, {self(), nil}},
      timer: timer(self())
    ]

    start_supervised!({Session, opts})
    assert_receive {:effect, {:problem, %{code: :invalid, line_number: 1, line: echoed}}}, 2_000
    assert JSON.decode!(echoed) == hello(["café"])
    assert_receive {:timer, :reconnect, 250, _}, 2_000
  end

  defp recorded(number) do
    [_sender, line] =
      @fixture
      |> File.read!()
      |> String.split("\n")
      |> Enum.at(number - 1)
      |> String.split(" ", parts: 2)

    JSON.decode!(line)
  end

  defp request_recorded(session, child, origin, number, facts \\ %{}) do
    frame = recorded(number)
    assert {:ok, id} = Session.request(session, {:send, origin, Map.delete(frame, "id")}, facts)
    expect_frame(child, %{frame | "id" => id})
    id
  end

  defp resume_working_run(folder, run) do
    {session, child} = start_session_with_hello(folder, handler: {Handler, {self(), :accept}})
    receive_frame(session, child, offer(run))
    expect_frame(child, %{"type" => "ack", "id" => "d-1"})
    progress = %{"type" => "progress", "run" => run, "stage" => [], "note" => "Setup"}
    assert {:ok, id} = Session.request(session, {:send, :foreman, progress})
    expect_frame(child, Map.put(progress, "id", id))
    receive_frame(session, child, %{"type" => "ack", "id" => id})

    exit_child(session, child)
    fire(session, take_timer(:reconnect, 250))
    child = opened()
    expect_frame(child, hello([run]))
    receive_frame(session, child, hello([]))
    {session, child}
  end

  defp minimal_factory do
    {:ok, factory} = FactorySpec.load(Path.join(@ofs, "minimal"))
    factory
  end

  defp conversation_factory(dir) do
    for worker <- ~w(lead implementer) do
      worker_dir = Path.join(dir, "workers/#{worker}")
      File.mkdir_p!(worker_dir)

      File.cp!(
        Path.join(@ofs, "gated/workers/#{worker}/worker.md"),
        Path.join(worker_dir, "worker.md")
      )
    end

    File.write!(Path.join(dir, "factory.yaml"), """
    schemaVersion: "0.2.0"
    name: conversation
    repositories: [{owner: example, name: demo}]
    workerDefaults: {}
    blueprint:
      worker: lead
      start: {to: research}
      stages:
        research:
          worker: implementer
          to: end
          start: {to: sources}
          stages:
            sources: {worker: implementer, prompt: Read the sources., to: end}
    """)

    assert {:ok, factory} = FactorySpec.load(dir)
    factory
  end

  defp hello(runs), do: %{"type" => "hello", "version" => 2, "runs" => runs}

  defp seed_run(folder, run) do
    state = Foreman.Connect.new(%{manifest: %{}})
    {_, _, [{:persist, record}, _]} = Foreman.Connect.step(state, JSON.encode!(offer(run)))
    :ok = Foreman.Runs.put(folder, record)
  end

  defp offer(run) do
    %{
      "type" => "start",
      "id" => "d-1",
      "run" => run,
      "ticket" => "demo-1",
      "title" => "Research",
      "body" => "Find a source.",
      "project" => "demo",
      "checkout" => "/projects/demo",
      "base_commit" => String.duplicate("1", 40)
    }
  end

  defp start_session_with_hello(folder, opts) do
    {session, child} = start_session(folder, opts)
    expect_frame(child, hello([]))
    receive_frame(session, child, hello([]))
    {session, child}
  end

  defp receive_frame(session, child, frame),
    do: bytes(session, child, JSON.encode!(frame) <> "\n")

  defp bytes(session, child, bytes), do: deliver(session, {child, {:data, bytes}})

  defp assert_closed({_observer, connection}), do: assert_received({:closed, ^connection})

  defp exit_child(session, child), do: deliver(session, {child, {:exit_status, 1}})

  defp fire(session, {ref, event}), do: deliver(session, {:timeout, ref, event})

  defp deliver(session, message) do
    send(session, message)
    :sys.get_state(session)
    :ok
  end

  defp take_timer(event, delay) do
    assert_received {:timer, ^event, ^delay, ref}
    {ref, event}
  end

  defp start_session(folder, overrides \\ []) do
    opts = [
      timer: timer(self()),
      runs_folder: folder,
      cwd: folder,
      factory: minimal_factory(),
      transport: Peer,
      command: {"peer", [self()]}
    ]

    session = start_supervised!({Session, Keyword.merge(opts, overrides)}, restart: :temporary)
    :sys.get_state(session)
    {session, opened()}
  end

  defp timer(observer) do
    fn delay, _owner, event ->
      ref = make_ref()
      send(observer, {:timer, event, delay, ref})
      ref
    end
  end

  defp opened do
    assert_received {:opened, connection}
    {self(), connection}
  end

  defp expect_frame(child, expected), do: assert(take_frame(child) == expected)

  defp take_frame({_observer, connection}) do
    assert_received {:written, ^connection, line}
    assert String.ends_with?(line, "\n")
    JSON.decode!(line)
  end
end
