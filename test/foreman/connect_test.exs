defmodule Foreman.ConnectTest do
  use ExUnit.Case, async: true

  alias Foreman.Connect
  alias Foreman.Connect.{ChildLife, MergeLife, RunLife}

  test "the generated lifecycle diagram and exhaustive matrix match the reviewed table" do
    fixtures = Path.expand("../fixtures/docket_connect", __DIR__)

    for {machine, name} <- [
          {RunLife, "life"},
          {ChildLife, "child_life"},
          {MergeLife, "merge_life"}
        ] do
      assert machine.to_mermaid() == File.read!(Path.join(fixtures, "#{name}.mmd"))
      assert machine.matrix() == File.read!(Path.join(fixtures, "#{name}.matrix.md"))
    end
  end

  test "a version 1 hello closes the connection without emitting a wire refusal" do
    state = Connect.new(%{manifest: %{}})
    line = ~s({"type":"hello","version":1,"runs":[]})

    assert {^state, [], [{:problem, %{code: :out_of_date, line: ^line}}, :close_connection]} =
             Connect.step(state, line)
  end

  test "a malformed hello does not establish a peer version" do
    state = Connect.new(%{manifest: %{}})

    for version <- ["2.0", "4294967296"] do
      line = ~s({"type":"hello","version":#{version},"runs":[]})
      assert {^state, [], [{:problem, %{code: :invalid}}]} = Connect.step(state, line)
    end
  end

  test "a new hello clears refusal support from the previous connection" do
    state = Connect.new(%{manifest: %{}})
    {greeted, [], []} = Connect.step(state, ~s({"type":"hello","version":2,"runs":[]}))
    invalid = ~s({"type":"stop","id":9})

    assert {^greeted, [line], [{:problem, %{code: :invalid}}]} =
             Connect.step(greeted, invalid, %{line_number: 2})

    assert JSON.decode!(line) == %{
             "type" => "refusal",
             "id" => nil,
             "line" => 2,
             "reason" => "schema"
           }

    assert {reopened, [_hello], []} = Connect.step(greeted, :hello)

    assert {^reopened, [], [{:problem, %{code: :invalid}}]} =
             Connect.step(reopened, invalid, %{line_number: 1})
  end

  test "start is recorded before acknowledging, and a repeated id does not start the run twice" do
    state = Connect.new(%{manifest: %{}})
    line = start_line()

    assert {held, [ack], [{:persist, record}, {:start, offer}]} = Connect.step(state, line)
    assert record["run"] == "run-1"
    assert record["ticket"] == "demo-1"
    assert offer["checkout"] == "/projects/demo"
    assert JSON.decode!(ack) == %{"type" => "ack", "id" => "d-1"}
    assert {^held, [^ack], []} = Connect.step(held, line)

    assert {^held, [hello], []} = Connect.step(held, :hello)
    assert JSON.decode!(hello) == %{"type" => "hello", "version" => 2, "runs" => ["run-1"]}
  end

  test "malformed lines become local invalid problems without being acknowledged" do
    state = Connect.new(%{manifest: %{}})

    for line <- ["{", ~s({"type":"start","id":"d-1"}), <<255>>] do
      assert {^state, [], [{:problem, %{code: :invalid, line: ^line, message: message}}]} =
               Connect.step(state, line)

      assert is_binary(message) and message != ""
    end
  end

  test "stage paths follow blueprint targets and a nested end returns to the parent scope" do
    state = offered(factory())
    progress = progress("f-1", ["build"])

    assert {^state, [], [{:problem, %{code: :not_allowed, allowed: allowed}}]} =
             Connect.step(state, {:send, :agent, progress})

    assert allowed == [["research"], ["research", "sources"]]
    sources = progress("f-1", ["research", "sources"])

    assert {research, [line], [{:persist, record}]} =
             Connect.step(state, {:send, :agent, sources})

    assert JSON.decode!(line) == sources
    assert record["stage"] == ["research", "sources"]

    review = progress("f-2", ["review"])
    assert {_, [line], [{:persist, _}]} = Connect.step(research, {:send, :agent, review})
    assert JSON.decode!(line) == review
  end

  test "an invalid outgoing frame does not change the run or go on the wire" do
    state = offered(factory())
    frame = progress("f-1", ["research"]) |> Map.delete("note")

    assert {^state, [], [{:problem, %{code: :invalid, frame: ^frame}}]} =
             Connect.step(state, {:send, :agent, frame})
  end

  test "done requires neither unmerged commits nor an open pull request" do
    state = working()

    finish = %{
      "type" => "finish",
      "id" => "f-2",
      "run" => "run-1",
      "outcome" => "done",
      "summary" => "Research only",
      "commit" => nil
    }

    event = {:send, :agent, finish}

    for facts <- [
          %{unmerged_commits?: true, open_pull_request?: false},
          %{unmerged_commits?: false, open_pull_request?: true},
          %{}
        ] do
      assert {^state, [], [{:problem, %{code: :not_allowed}}]} = Connect.step(state, event, facts)
    end

    assert {_, [line], [{:persist, %{"status" => "finished"}}]} =
             Connect.step(state, event, %{unmerged_commits?: false, open_pull_request?: false})

    assert JSON.decode!(line) == finish
  end

  test "an agent cannot claim a merged or failed finish, or stop without a reason" do
    state = working()

    for {outcome, summary} <- [{"merged", "Merged."}, {"failed", "Failed."}, {"stopped", " "}] do
      frame = %{
        "type" => "finish",
        "id" => "f-2",
        "run" => "run-1",
        "outcome" => outcome,
        "summary" => summary
      }

      assert {^state, [], [{:problem, %{code: :not_allowed}}]} =
               Connect.step(state, {:send, :agent, frame})
    end
  end

  test "declining an offered start only acknowledges and sends a stopped or failed finish" do
    for outcome <- ["stopped", "failed"] do
      state = Connect.new(factory())
      offer = start_line()
      decision = %{decline: %{id: "f-1", outcome: outcome, summary: "Cannot take the offer."}}

      assert {held, [ack, finish], [{:persist, %{"status" => "finished"}}]} =
               Connect.step(state, offer, decision)

      assert JSON.decode!(ack) == %{"type" => "ack", "id" => "d-1"}

      assert JSON.decode!(finish) == %{
               "type" => "finish",
               "id" => "f-1",
               "run" => "run-1",
               "outcome" => outcome,
               "summary" => "Cannot take the offer.",
               "commit" => nil
             }

      assert {^held, [^ack], []} = Connect.step(held, offer)
    end
  end

  test "only foreman can ask for an exact-head merge approval" do
    state = working()
    pin = String.duplicate("a", 40)
    frame = ask("merge", %{"pull" => "https://github.com/example/demo/pull/1", "commit" => pin})

    assert {^state, [], [{:problem, %{code: :not_allowed}}]} =
             Connect.step(state, {:send, :agent, frame})

    assert {_, [line], [{:persist, %{"status" => "waiting"}}]} =
             Connect.step(state, {:send, :foreman, frame})

    assert JSON.decode!(line) == frame
  end

  test "an already merged answer reports a fact and does not permit another merge" do
    pin = String.duplicate("a", 40)

    state =
      waiting(:foreman, "merge", %{
        "pull" => "https://github.com/example/demo/pull/1",
        "commit" => pin
      })

    frame = answer("merged", pin)

    assert {next, [line],
            [{:persist, %{"status" => "working", "asks" => asks}}, {:answer, ^frame}]} =
             Connect.step(state, JSON.encode!(frame))

    assert asks == %{}
    assert JSON.decode!(line) == %{"type" => "ack", "id" => "d-2"}
    assert {^next, [^line], []} = Connect.step(next, JSON.encode!(frame))
  end

  test "an unanswered question leaves the run working without inventing a choice" do
    state = waiting(:agent, "question", %{"title" => "Scope", "text" => "Which?"})
    frame = answer("unanswered", nil)

    assert {_, [_],
            [
              {:persist,
               %{"status" => "working", "last_outcome" => %{"outcome" => "unanswered"}}},
              {:answer, ^frame}
            ]} =
             Connect.step(state, JSON.encode!(frame))
  end

  test "an approval that names a different commit is acknowledged but cannot answer the merge ask" do
    state =
      waiting(:foreman, "merge", %{
        "pull" => "https://github.com/example/demo/pull/1",
        "commit" => String.duplicate("a", 40)
      })

    frame = answer("approved", String.duplicate("b", 40))

    assert {_, [ack], [{:persist, %{"status" => "waiting"}}, {:problem, %{code: :out_of_date}}]} =
             Connect.step(state, JSON.encode!(frame))

    assert JSON.decode!(ack) == %{"type" => "ack", "id" => "d-2"}
  end

  test "an obsolete legacy slot refusal does not change the connection or a run" do
    state = working()

    frame = %{
      "type" => "refusal",
      "id" => nil,
      "code" => "not_allowed",
      "message" => "test-1: this resume belongs to the legacy build, not Foreman."
    }

    assert {^state, [], []} = Connect.step(state, JSON.encode!(frame))
  end

  test "an offer setup error with a null id is surfaced without changing a run" do
    state = working()
    {state, [], _} = Connect.step(state, ~s({"type":"ack","id":"f-1"}))
    {state, [], []} = Connect.step(state, ~s({"type":"hello","version":2,"runs":[]}))

    frame = %{
      "type" => "refusal",
      "id" => nil,
      "code" => "unavailable",
      "message" => "test-1: cannot pin the checkout's work branch"
    }

    assert {^state, [], [{:grant_diagnostic, ^frame}]} = Connect.step(state, JSON.encode!(frame))
  end

  test "owner stop takes a run into stopping and the stopped finish ends it" do
    state = working()
    stop = %{"type" => "stop", "id" => "d-2", "run" => "run-1", "reason" => "Owner request."}

    assert {stopping, [ack], [{:persist, %{"status" => "stopping"}}, {:stop, ^stop}]} =
             Connect.step(state, JSON.encode!(stop))

    assert JSON.decode!(ack) == %{"type" => "ack", "id" => "d-2"}

    finish = %{
      "type" => "finish",
      "id" => "f-2",
      "run" => "run-1",
      "outcome" => "stopped",
      "summary" => "Stopped."
    }

    assert {_, [line], [{:persist, %{"status" => "finished"}}]} =
             Connect.step(stopping, {:send, :foreman, finish})

    assert JSON.decode!(line) == finish
  end

  test "reconnect resends unacknowledged frames in order without repeating their effects" do
    hello = ~s({"type":"hello","version":2,"runs":[]})
    state = waiting(:agent, "question", %{"title" => "Scope", "text" => "Which?"})
    assert {state, lines, []} = Connect.step(state, hello)
    assert Enum.map(lines, &JSON.decode!(&1)["id"]) == ["f-1", "f-2"]
    assert {next, [], [{:persist, _}]} = Connect.step(state, ~s({"type":"ack","id":"f-1"}))
    assert {^next, [ask], []} = Connect.step(next, hello)
    assert JSON.decode!(ask)["id"] == "f-2"
    assert {^next, [], []} = Connect.step(next, ~s({"type":"ack","id":"f-1"}))
  end

  test "random repeats of handled docket frames do not affect the lifecycle" do
    :rand.seed(:exsss, {2, 9, 7})
    question = ask("question", %{"title" => "Source", "text" => "Which?"})
    answer = answer("answered", nil) |> Map.put("option", "Handbook") |> JSON.encode!()
    stop = ~s({"type":"stop","id":"d-3","run":"run-1","reason":"Owner request."})

    finish = %{
      "type" => "finish",
      "id" => "f-3",
      "run" => "run-1",
      "outcome" => "stopped",
      "summary" => "Stopped."
    }

    script = [
      start_line(),
      {:send, :agent, progress("f-1", ["research", "sources"])},
      {:send, :agent, question},
      answer,
      stop,
      {:send, :foreman, finish}
    ]

    for _ <- 1..12 do
      {finished, _} =
        Enum.reduce(script, {Connect.new(factory()), []}, fn event, {state, handled} ->
          {next, [line], [{:persist, _} | _]} = Connect.step(state, event)
          handled = if is_binary(event), do: [{event, line} | handled], else: handled

          for {prior, ack} <- Enum.take_random(handled, Enum.random(0..length(handled))) do
            assert {^next, [^ack], []} = Connect.step(next, prior)
          end

          {next, handled}
        end)

      assert {^finished, [], [{:problem, %{code: :out_of_date}}]} =
               Connect.step(finished, {:send, :agent, progress("f-4", ["review"])})
    end
  end

  test "the shared default factory can be supplied directly from FactorySpec.load" do
    folder = Path.expand("../fixtures/ofs/gated", __DIR__)
    assert {:ok, loaded} = Foreman.FactorySpec.load(folder)
    state = offered(loaded)

    assert {^state, [], [{:problem, %{allowed: [["spec"]]}}]} =
             Connect.step(state, {:send, :agent, progress("f-1", ["handoff"])})

    assert {working, [_], [{:persist, _}]} =
             Connect.step(state, {:send, :agent, progress("f-1", ["spec"])})

    assert {_, [_], [{:persist, %{"stage" => ["handoff"]}}]} =
             Connect.step(working, {:send, :agent, progress("f-2", ["handoff"])})
  end

  defp waiting(origin, kind, content) do
    {waiting, [_], [{:persist, _}]} = Connect.step(working(), {:send, origin, ask(kind, content)})
    waiting
  end

  defp ask(kind, content) do
    %{
      "type" => "ask",
      "id" => "f-2",
      "run" => "run-1",
      "ask" => "ask-1",
      "kind" => kind,
      "content" => content
    }
  end

  defp answer(outcome, commit) do
    %{
      "type" => "answer",
      "id" => "d-2",
      "run" => "run-1",
      "ask" => "ask-1",
      "outcome" => outcome,
      "commit" => commit
    }
  end

  defp working do
    {working, [_], [{:persist, _}]} =
      Connect.step(offered(factory()), {:send, :agent, progress("f-1", ["research", "sources"])})

    working
  end

  defp factory do
    %{
      manifest: %{
        "blueprint" => %{
          "start" => %{"to" => "research"},
          "stages" => %{
            "research" => %{
              "start" => %{"to" => "sources"},
              "stages" => %{"sources" => %{"to" => "end"}},
              "to" => [
                %{"when" => "ready", "stage" => "review"},
                %{"when" => "no review", "stage" => "end"}
              ]
            },
            "review" => %{"to" => "end"}
          }
        }
      }
    }
  end

  defp offered(factory) do
    {state, [_], _} = Connect.step(Connect.new(factory), start_line())
    state
  end

  defp progress(id, stage) do
    %{"type" => "progress", "id" => id, "run" => "run-1", "stage" => stage, "note" => "Reading"}
  end

  defp start_line do
    JSON.encode!(%{
      "type" => "start",
      "id" => "d-1",
      "run" => "run-1",
      "ticket" => "demo-1",
      "title" => "Research",
      "body" => "Find a source.",
      "project" => "demo",
      "checkout" => "/projects/demo",
      "base_commit" => String.duplicate("1", 40)
    })
  end
end
