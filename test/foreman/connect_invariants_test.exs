defmodule Foreman.ConnectInvariantsTest do
  use ExUnit.Case, async: true

  alias Foreman.Connect

  @pin String.duplicate("a", 40)
  @other_pin String.duplicate("b", 40)

  test "the session lifecycle declares every phase and event" do
    life = Foreman.Connect.SessionLife

    assert life.to_mermaid() == """
           stateDiagram-v2
               [*] --> offline
               offline --> awaiting_hello: opened / send_hello()
               awaiting_hello --> awaiting_hello: line / read_greeting()
               ready --> ready: line / receive_line()
               awaiting_hello --> ready: greeted / reset_delay()
               ready --> ready: request / send_request()
               ready --> ready: retry / retry_pending()
               fsm_any --> offline: lost / reconnect()
               state "any state" as fsm_any
           """

    rows = [
      "| state | event | result | effects |",
      "| --- | --- | --- | --- |",
      "| offline | opened | -> awaiting_hello | send_hello() |",
      "| offline | line | invalid |  |",
      "| offline | greeted | invalid |  |",
      "| offline | request | invalid |  |",
      "| offline | retry | invalid |  |",
      "| offline | lost | -> offline | reconnect() |",
      "| awaiting_hello | opened | invalid |  |",
      "| awaiting_hello | line | stay | read_greeting() |",
      "| awaiting_hello | greeted | -> ready | reset_delay() |",
      "| awaiting_hello | request | invalid |  |",
      "| awaiting_hello | retry | invalid |  |",
      "| awaiting_hello | lost | -> offline | reconnect() |",
      "| ready | opened | invalid |  |",
      "| ready | line | stay | receive_line() |",
      "| ready | greeted | invalid |  |",
      "| ready | request | stay | send_request() |",
      "| ready | retry | stay | retry_pending() |",
      "| ready | lost | -> offline | reconnect() |"
    ]

    assert life.matrix() == Enum.join(rows ++ [""], "\n")
  end

  test "a local request cannot reuse an id already in the outbox" do
    working = working()
    request = {:send, :foreman, ask("f-1")}

    assert {^working, [], [{:problem, %{code: :invalid, message: sentence}}]} =
             Connect.step(working, request)

    assert sentence == "This frame id is already in the outbox. Retry the pending frame instead."
    assert {^working, [line], []} = Connect.step(working, {:retry, "f-1"})
    assert JSON.decode!(line)["type"] == "progress"
  end

  test "a merged finish needs the last approved or already merged answer for exactly that commit" do
    working = working()

    finish = %{
      "type" => "finish",
      "id" => "f-3",
      "run" => "run-1",
      "outcome" => "merged",
      "summary" => "Merged.",
      "commit" => @pin
    }

    event = {:send, :foreman, finish}

    assert {^working, [], [{:problem, %{code: :not_allowed, message: sentence}}]} =
             Connect.step(working, event)

    assert sentence == "Merged requires an approved or already merged answer for that commit."
    assert {waiting, [_], [_]} = Connect.step(working, {:send, :foreman, ask("f-2")})

    for outcome <- ~w(approved merged out_of_date unanswered) do
      answer = %{
        "type" => "answer",
        "id" => "d-2",
        "run" => "run-1",
        "ask" => "merge-1",
        "outcome" => outcome,
        "commit" => @pin
      }

      assert {answered, [_], [_, {:answer, ^answer}]} =
               Connect.step(waiting, JSON.encode!(answer))

      assert {^answered, [], [{:problem, %{code: :not_allowed}}]} =
               Connect.step(answered, {:send, :foreman, %{finish | "commit" => @other_pin}})

      if outcome in ~w(out_of_date unanswered) do
        assert {^answered, [], [{:problem, %{code: :not_allowed}}]} =
                 Connect.step(answered, event)
      else
        assert {pending, [line], [{:persist, %{"status" => "working"}}]} =
                 Connect.step(answered, event)

        assert JSON.decode!(line) == finish
        other = %{finish | "id" => "different-finish"}

        assert {^pending, [], [{:problem, %{code: :not_allowed}}]} =
                 Connect.step(pending, {:send, :foreman, other})

        ack = JSON.encode!(%{"type" => "ack", "id" => finish["id"]})

        assert {_, [], [{:persist, %{"status" => "finished", "outbox" => outbox}}]} =
                 Connect.step(pending, ack)

        refute finish in outbox
      end
    end
  end

  defp working do
    state = Connect.new(%{manifest: %{}})

    offer =
      ~s({"type":"start","id":"d-1","run":"run-1","ticket":"demo-1","title":"Demo","body":"","project":"demo","checkout":"/demo","base_commit":"#{@pin}"})

    {offered, [_], _} = Connect.step(state, offer)

    progress = %{
      "type" => "progress",
      "id" => "f-1",
      "run" => "run-1",
      "stage" => [],
      "note" => "Started"
    }

    {working, [_], _} = Connect.step(offered, {:send, :foreman, progress})
    working
  end

  defp ask(id) do
    %{
      "type" => "ask",
      "id" => id,
      "run" => "run-1",
      "ask" => "merge-1",
      "kind" => "merge",
      "content" => %{"pull" => "https://github.com/example/demo/pull/4", "commit" => @pin}
    }
  end
end
