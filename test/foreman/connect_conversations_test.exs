defmodule Foreman.ConnectConversationsTest do
  use ExUnit.Case, async: true

  alias Foreman.{Connect, Runs}

  @fixture Path.expand("../../priv/docket_connect/connect.conversations", __DIR__)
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
      23 =>
        {:send, :foreman,
         ask("f-4", "run-2", "merge-1", "merge", %{"pull" => @pull, "commit" => @first_pin})},
      27 =>
        {:send, :foreman,
         ask("f-5", "run-2", "merge-2", "merge", %{"pull" => @pull, "commit" => @new_pin})}
    }

    replayed = replay(23..30, session(working("run-2")), drivers)

    assert [
             %{"outcome" => "out_of_date", "commit" => @first_pin},
             %{"outcome" => "approved", "commit" => @new_pin}
           ] = answers(replayed)
  end

  test "owner stop and unknown run refusal" do
    drivers = %{
      35 => {:send, :foreman, finish("f-6", "run-3", "stopped", "Stopped by the owner.")},
      37 => :probe_missing
    }

    replayed = replay(33..38, session(working("run-3")), drivers)
    assert Enum.any?(replayed.effects, &match?({:stop, %{"run" => "run-3"}}, &1))

    assert Enum.any?(
             replayed.effects,
             &match?({:refusal, %{"id" => "f-7", "code" => "unknown_run"}, nil}, &1)
           )
  end

  test "replays the recorded refusals by line, by id, and for a newer hello" do
    s = session(working("run-1"))

    replayed =
      replay(41..43, s, %{
        41 => {:with_facts, "{", %{line_number: 2}},
        42 => {:with_facts, ~s({"type":"start","id":"d-2"}), %{line_number: 3}},
        43 => ~s({"type":"hello","version":3,"runs":[]})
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
      assert [%{"type" => "ack", "id" => "d-2"}] = session.lines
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

        event ->
          advance(session, event)
      end

    refute session.lines == [], "no foreman output for fixture line #{number}"
    [actual | lines] = session.lines

    assert actual == expected,
           "foreman output differs at fixture line #{number}: #{inspect(actual)}"

    %{session | lines: lines, sent: Map.put(session.sent, actual["id"], actual)}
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
              "to" => "end",
              "start" => %{"to" => "sources"},
              "stages" => %{"sources" => %{"to" => "end"}}
            }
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
