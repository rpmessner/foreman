defmodule Foreman.BuildModelTest do
  use ExUnit.Case, async: true

  alias Foreman.{BuildMachine, BuildModel}

  test "renders the machine's rows as deterministic TLA+" do
    [select | _] = BuildMachine.__fsm__(:rows)

    blueprint = %{
      initial: "waiting",
      stages: %{"waiting" => "start", "briefing" => "prepare"},
      interrupts: [],
      ends: [],
      edges: [{"start", "select"}, {"select", "prepare"}],
      wildcard: []
    }

    model = BuildModel.render([select], blueprint)
    assert model == BuildModel.render([select], blueprint)

    assert model =~
             ~S|Row0_go_ready == \E target \in Payloads("go_ready"): Choose("waiting", "go_ready", "briefing", "select",|

    assert model =~ ~s|Guard("go_unclaimed_slot_free_and_digest_matches", target)|
  end
end
