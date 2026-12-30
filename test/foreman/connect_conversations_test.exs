defmodule Foreman.ConnectConversationsTest do
  use ExUnit.Case, async: true

  alias Foreman.{Connect, Runs}

  @fixture Path.expand("../../priv/docket_connect/connect.conversations", __DIR__)
  alias Foreman.Connect.{MergeGate, RecordsGate}

  @first_pin String.duplicate("2", 40)
  @new_pin String.duplicate("3", 40)
  @pull "https://github.com/example/demo/pull/4"

  @tag :tmp_dir
  test "question, duplicate progress, and reconnect before the answer ack", %{tmp_dir: folder} do
    assert {:ok, records, []} = Runs.open(folder)

    drivers = %{
      3 => :hello,
      7 => {:send, :agent, progress("f-1", "run-1", ["research", "sources"], "Reading")},
      9 => {:duplicate, "f-1"},
      11 =>
        {:send, :agent,
         ask("f-2", "run-1", "source", "question", %{
           "title" => "Source",
           "text" => "Which source should I use?",
           "options" => ["Handbook", "Manual"]
         })},
      13 => :drop_ack,
      15 => :reopen,
      19 =>
        {:with_facts, {:send, :agent, finish("f-3", "run-1", "done", "Read the handbook.")},
         %{unmerged_commits?: false, open_pull_request?: false}}
    }

    replayed = replay(3..20, session(Connect.new(factory(), records), folder), drivers)
    assert [%{"outcome" => "answered", "option" => "Handbook"}] = answers(replayed)
  end

  test "a changed PR head needs a new ask and exact-head answer" do
    drivers = %{
      63 =>
        {:send, :foreman,
         ask("f-4", "run-2", "merge-1", "merge", %{"pull" => @pull, "commit" => @first_pin})},
      67 =>
        {:send, :foreman,
         ask("f-5", "run-2", "merge-2", "merge", %{"pull" => @pull, "commit" => @new_pin})}
    }

    replayed = replay(63..70, session(working("run-2")), drivers)

    assert [
             %{"outcome" => "out_of_date", "commit" => @first_pin},
             %{"outcome" => "approved", "commit" => @new_pin}
           ] = answers(replayed)
  end

  @tag :tmp_dir
  test "replays a set-aside question and the worker continuing after reconnect", %{
    tmp_dir: folder
  } do
    state = working("run-4")
    assert :ok = Runs.put(folder, state.runs["run-4"])

    replayed =
      replay(23..34, session(state, folder), %{
        23 => :hello,
        25 => {:send, :agent},
        27 => :drop_ack,
        29 => :reopen,
        33 => {:send, :agent}
      })

    assert [%{"outcome" => "unanswered", "text" => "The owner set the question aside."}] =
             answers(replayed)

    assert replayed.state.runs["run-4"]["stage"] == ["build"]
  end

  @tag :tmp_dir
  test "replays a sent-back work ask after reconnect, then a new ask at the fixed head", %{
    tmp_dir: folder
  } do
    replayed =
      replay(37..46, session(working("run-5"), folder), %{
        37 => {:send, :foreman},
        39 => :drop_ack,
        41 => :reopen,
        45 => {:send, :foreman}
      })

    assert [%{"outcome" => "unanswered", "commit" => @first_pin, "text" => text}] =
             answers(replayed)

    assert text =~ "Please fix the smoke test."
    assert replayed.state.runs["run-5"]["asks"]["merge-fix"]["commit"] == @new_pin
    refute MergeGate.approved_finish?(replayed.state.runs["run-5"], @first_pin)
  end

  test "replays an automatic send-back without granting merge authority" do
    replayed = replay(49..52, session(working("run-6")), %{49 => {:send, :foreman}})

    assert [%{"outcome" => "unanswered", "text" => text, "commit" => @first_pin}] =
             answers(replayed)

    assert text =~ "Before picture exceeds the size limit."
    refute MergeGate.approved_finish?(replayed.state.runs["run-6"], @first_pin)
  end

  test "replays a written design answer separately from merge approval" do
    replayed =
      replay(55..60, session(working("run-7")), %{55 => {:send, :agent}, 59 => {:send, :foreman}})

    assert [%{"outcome" => "answered", "text" => "Show one count."}] = answers(replayed)
    refute MergeGate.approved_finish?(replayed.state.runs["run-7"], @new_pin)
  end

  test "replays work approval with checks, separate records approval, and install attestation" do
    work_pin = String.duplicate("4", 40)
    record_pin = String.duplicate("5", 40)

    state =
      put_in(working("run-10").runs["run-10"]["merge"], %{
        "phase" => "discovering",
        "summary" => "Installed and verified.",
        "id" => "f-20"
      })

    replayed =
      replay(73..82, session(state), %{73 => :work_ask, 77 => :records_ask, 81 => :records_finish})

    assert [%{"commit" => ^work_pin}, %{"commit" => ^record_pin}] = answers(replayed)
    assert replayed.state.runs["run-10"]["last_outcome"]["commit"] == work_pin
  end

  test "replays an unanswered records ask without replacing the work outcome" do
    replayed = replay(85..88, session(working("run-11")), %{85 => :records_ask})
    record = replayed.state.runs["run-11"]
    assert RecordsGate.effect(record) == :cleanup
    assert record["last_outcome"] == nil
    assert record["stage"] == ["research", "sources"]
  end

  test "replays both work asks that stay waiting after the ack" do
    for {line, run} <- [{91, "run-12"}, {95, "run-13"}] do
      replayed = replay(line..(line + 1), session(working(run)), %{line => {:send, :foreman}})
      assert replayed.state.runs[run]["status"] == "waiting"
      refute MergeGate.approved_finish?(replayed.state.runs[run], @new_pin)
    end
  end

  test "replays refusal of omitted and incomplete attestations before the corrected finish" do
    replayed =
      replay(99..104, session(approved_run("run-9")), %{
        99 => {:send, :foreman},
        101 => {:send, :foreman},
        103 => {:send, :foreman}
      })

    assert %{
             "status" => "finished",
             "outbox" => [],
             "refusals" => [
               %{"id" => "f-15", "code" => "not_allowed", "type" => "finish"},
               %{"id" => "f-27", "code" => "not_allowed", "type" => "finish"}
             ]
           } = replayed.state.runs["run-9"]

    refute Map.has_key?(replayed.sent["f-27"], "after_merge")
    assert %{"after_merge" => ["task install"]} = replayed.sent["f-16"]
  end

  test "replays a failed install without an install attestation" do
    replayed = replay(107..108, session(approved_run("run-14")), %{107 => {:send, :foreman}})

    assert %{"outcome" => "failed", "summary" => "Install failed."} =
             replayed.state.runs["run-14"]["last_outcome"]
  end

  test "owner stop and unknown run refusal" do
    drivers = %{
      113 => {:send, :foreman, finish("f-6", "run-3", "stopped", "Stopped by the owner.")},
      115 => :probe_missing
    }

    replayed = replay(111..116, session(working("run-3")), drivers)
    assert Enum.any?(replayed.effects, &match?({:stop, %{"run" => "run-3"}}, &1))

    assert Enum.any?(
             replayed.effects,
             &match?({:refusal, %{"id" => "f-7", "code" => "unknown_run"}, nil}, &1)
           )
  end

  test "replays the recorded refusals by line, by id, and for a newer hello" do
    s = session(working("run-1"))

    replayed =
      replay(119..121, s, %{
        119 => {:with_facts, "{", %{line_number: 2}},
        120 => {:with_facts, ~s({"type":"start","id":"d-2"}), %{line_number: 3}},
        121 => ~s({"type":"hello","version":3,"runs":[]})
      })

    assert [
             {:problem, %{code: :invalid}},
             {:problem, %{code: :invalid}},
             {:problem, %{code: :out_of_date}},
             :close_connection
           ] = replayed.effects

    assert replayed.state.runs == s.state.runs
  end

  defp replay(range, session, drivers) do
    final =
      @fixture
      |> File.read!()
      |> String.split("\n")
      |> Enum.with_index(1)
      |> Enum.reduce(session, fn {line, number}, acc ->
        driver = Map.get(drivers, number)

        case {number in range, String.split(line, " ", parts: 2)} do
          {true, ["docket", frame]} -> read_docket(acc, frame, driver)
          {true, ["foreman", frame]} -> expect_foreman(acc, JSON.decode!(frame), driver, number)
          _ -> acc
        end
      end)

    assert final.lines == []
    final
  end

  defp read_docket(session, line, driver) do
    assert session.lines == []
    session = advance(session, line)

    if driver == :drop_ack do
      id = JSON.decode!(line)["id"]
      assert [%{"type" => "ack", "id" => ^id}] = session.lines
      %{session | lines: []}
    else
      session
    end
  end

  defp expect_foreman(session, expected, :duplicate, _number) do
    assert session.lines == []
    assert session.sent[expected["id"]] == expected
    session
  end

  defp expect_foreman(session, expected, {:duplicate, id}, number) do
    assert id == expected["id"]
    expect_foreman(session, expected, :duplicate, number)
  end

  defp expect_foreman(session, frame, :probe_missing, _number) do
    assert session.lines == []

    assert {state, [], [{:problem, %{code: :unknown_run}}]} =
             Connect.step(session.state, {:send, :foreman, frame})

    assert state == session.state
    # The recorded probe goes to docket in the fixture, not through Foreman's sender.
    session
  end

  defp expect_foreman(session, expected, driver, number) do
    session =
      case driver do
        nil ->
          session

        :reopen ->
          assert {:ok, records, []} = Runs.open(session.folder)
          advance(%{session | state: Connect.new(factory(), records)}, :hello)

        {:with_facts, event, facts} ->
          advance(session, event, facts)

        {:send, origin} ->
          advance(session, {:send, origin, expected})

        :work_ask ->
          advance(session, {:send, :foreman, expected}, %{merge_target: target(expected)})

        :records_ask ->
          run = expected["run"]

          session =
            update_run(session, run, fn record ->
              # The transcript omits the forge effects between the two asks.
              record =
                if record["merge"],
                  do:
                    MergeGate.verified(
                      record,
                      record["last_outcome"]["commit"],
                      String.duplicate("a", 40)
                    ),
                  else: Map.put(record, "merge", %{"phase" => "verified"})

              record
              |> RecordsGate.begin()
              |> RecordsGate.snapshot_saved(expected["content"]["commit"], [])
            end)

          advance(session, {:send, :foreman, expected}, %{records_target: target(expected)})

        :records_finish ->
          session =
            update_run(session, expected["run"], fn record ->
              assert RecordsGate.effect(record) == :merge
              refute MergeGate.approved_finish?(record, RecordsGate.gate(record)["pin"])

              record
              |> RecordsGate.verified(String.duplicate("b", 40))
              |> RecordsGate.clean()
              |> RecordsGate.complete()
            end)

          advance(session, {:send, :foreman, expected})

        event ->
          advance(session, event)
      end

    refute session.lines == [], "no foreman output for fixture line #{number}"
    [actual | lines] = session.lines

    assert actual == expected,
           "foreman output differs at fixture line #{number}: #{inspect(actual)}"

    %{session | lines: lines, sent: Map.put(session.sent, actual["id"], actual)}
  end

  defp update_run(session, run, change),
    do: update_in(session, [:state, Access.key!(:runs), run], change)

  defp target(frame) do
    %{"pull" => url, "commit" => pin} = frame["content"]

    %{
      "repo" => "example/demo",
      "number" => url |> String.split("/") |> List.last() |> String.to_integer(),
      "url" => url,
      "commit" => pin
    }
  end

  defp approved_run(run) do
    put_in(working(run).runs[run]["last_outcome"], %{
      "type" => "answer",
      "ask" => "work",
      "outcome" => "approved",
      "commit" => String.duplicate("9", 40)
    })
  end

  defp session(state, folder \\ nil),
    do: %{state: state, folder: folder, lines: [], effects: [], sent: %{}}

  defp advance(session, event, facts \\ %{}) do
    {state, lines, effects} = Connect.step(session.state, event, facts)

    for {:persist, record} <- effects,
        session.folder,
        do: assert(:ok == Runs.put(session.folder, record))

    %{
      session
      | state: state,
        lines: session.lines ++ Enum.map(lines, &JSON.decode!/1),
        effects: session.effects ++ effects
    }
  end

  defp answers(session), do: for({:answer, answer} <- session.effects, do: answer)

  defp working(run) do
    s = session(Connect.new(factory()))
    s = advance(s, ~s({"type":"hello","version":2,"runs":[]}))

    s =
      advance(
        s,
        JSON.encode!(%{
          "type" => "start",
          "id" => "seed-d",
          "run" => run,
          "ticket" => "seed-ticket",
          "title" => "Seed",
          "body" => "",
          "project" => "demo",
          "checkout" => "/projects/demo",
          "base_commit" => @first_pin
        })
      )

    s = advance(s, {:send, :foreman, progress("seed-f", run, ["research", "sources"], "Setup")})
    s = advance(s, ~s({"type":"ack","id":"seed-f"}))
    s.state
  end

  defp factory do
    %{
      manifest: %{
        "blueprint" => %{
          "start" => %{"to" => "research"},
          "stages" => %{
            "research" => %{
              "to" => [%{"stage" => "end"}, %{"stage" => "build"}],
              "start" => %{"to" => "sources"},
              "stages" => %{"sources" => %{"to" => "end"}}
            },
            "build" => %{"to" => "end"}
          }
        }
      }
    }
  end

  defp progress(id, run, path, note),
    do: %{"type" => "progress", "id" => id, "run" => run, "stage" => path, "note" => note}

  defp ask(id, run, ask, kind, content),
    do: %{
      "type" => "ask",
      "id" => id,
      "run" => run,
      "ask" => ask,
      "kind" => kind,
      "content" => content
    }

  defp finish(id, run, outcome, summary),
    do: %{
      "type" => "finish",
      "id" => id,
      "run" => run,
      "outcome" => outcome,
      "summary" => summary,
      "commit" => nil
    }
end
