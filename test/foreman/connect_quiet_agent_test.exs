defmodule Foreman.ConnectQuietAgentTest do
  use ExUnit.Case, async: true

  alias Foreman.Connect.QuietAgent

  test "the quiet state table sends two reminders and escalates once" do
    assert {:reminded_once, [remind: nil]} = QuietAgent.step(:listening, :quiet, nil)
    assert {:reminded_twice, [remind: nil]} = QuietAgent.step(:reminded_once, :quiet, nil)
    assert {:escalated, [escalate: nil]} = QuietAgent.step(:reminded_twice, :quiet, nil)
    assert {:escalated, []} = QuietAgent.step(:escalated, :quiet, nil)
  end

  test "foreman steps and questions take the active terminal out of quiet monitoring" do
    root = %{"terminal" => "t1", "state" => "active"}

    record = %{
      "status" => "working",
      "asks" => %{},
      "execution" => %{"stack" => [root], "notices" => []}
    }

    assert QuietAgent.candidate(record) == "t1"
    child = %{"terminal" => "t2", "state" => "active"}
    stack = ["execution", "stack"]
    assert QuietAgent.candidate(put_in(record, stack, [child, root])) == "t2"

    blockers = [
      %{record | "status" => "offered"},
      %{record | "status" => "waiting", "asks" => %{"owner" => %{"kind" => "question"}}},
      put_in(record, stack, [%{"state" => "launching"}, root]),
      put_in(record, stack, [%{child | "state" => "retiring"}, root]),
      put_in(record, stack, [Map.put(child, "lead_question", "lead"), root]),
      put_in(record, ["execution", "notices"], [%{"id" => "answer/a", "terminal" => "t1"}])
    ]

    for blocked <- blockers, do: assert(QuietAgent.candidate(blocked) == nil)

    for gate <- [
          %{"phase" => "discovering"},
          %{"phase" => "checking"},
          %{"phase" => "dispatched"},
          %{"phase" => "verified", "records" => %{"phase" => "snapshot"}},
          %{"phase" => "installing"}
        ] do
      assert QuietAgent.candidate(Map.put(record, "merge", gate)) == nil
    end
  end
end
