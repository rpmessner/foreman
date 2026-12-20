defmodule Foreman.RepoMachineTest do
  use ExUnit.Case, async: true
  alias Foreman.RepoMachine

  test "the checked-in repo machine document matches the compiled table" do
    assert File.read!("docs/machines/repo_machine.md") ==
             Foreman.Fsm.Renderer.document(RepoMachine, "repo_machine")
  end

  test "DriveOnlyWhenClear and NoStepOutsideDriving hold for every state and fact combination" do
    for state <- [:watching, :driving, :paused],
        mode <- [:drive, :watch],
        parked <- [true, false],
        coordinator <- [true, false] do
      facts = %{mode: mode, parked: parked, coordinator: coordinator}

      expected =
        cond do
          parked -> :paused
          coordinator or mode == :watch -> :watching
          true -> :driving
        end

      assert {^expected, []} = RepoMachine.step(state, :reconcile, facts)

      case RepoMachine.step(state, :claimed_step, facts) do
        {:driving, [step_build: nil]} ->
          assert state == :driving
          assert mode == :drive and not parked and not coordinator

        {^state, []} ->
          refute state == :driving and expected == :driving
      end

      effect = if state == :watching, do: [watch_record: nil], else: []
      assert {^state, ^effect} = RepoMachine.step(state, :watch_record, facts)
    end
  end
end
