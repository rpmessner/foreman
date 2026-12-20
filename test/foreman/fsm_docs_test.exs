defmodule Foreman.FsmDocsTest do
  use ExUnit.Case, async: true
  alias Foreman.FsmProbe

  test "diagram shows declared transitions and leaves group stays to the matrix" do
    text = FsmProbe.to_mermaid()
    assert text =~ "stateDiagram-v2\n    [*] --> off\n"
    assert text =~ "off --> on: start [ready?] / emit(first)"
    assert text =~ ~s(state "live: off, on" as live)
    refute text =~ "live --> live"
  end

  test "matrix includes guarded fallbacks and ordered state effects" do
    text = FsmProbe.matrix()

    assert text =~ "| off | start [ready?] | -> on | emit(exit), emit(first), emit(enter) |\n"
    assert text =~ "| off | start | invalid |  |\n"
    assert text =~ "| on | pulse | stay | emit(pulse) |\n"
    assert text =~ "| closed | quit | ignored |  |\n"
  end
end
