defmodule Foreman.RepoMachine do
  @moduledoc "One tracked repo. World changes are observed through a fresh facts snapshot."
  use Foreman.Fsm

  initial(:watching)
  state(:watching)
  state(:driving)
  state(:paused)

  event(:reconcile, source: :observed)
  event(:claimed_step)
  event(:watch_record)

  guard(:parked)
  guard(:clear)
  effects([:step_build, :watch_record])

  transition(:reconcile, from: :any, to: :paused, guard: :parked, do: [])
  transition(:reconcile, from: :any, to: :driving, guard: :clear, do: [])
  transition(:reconcile, from: :any, to: :watching, do: [])
  transition(:claimed_step, from: :driving, to: :stay, guard: :clear, do: [step_build: nil])
  ignore(:claimed_step, from: :any)
  transition(:watch_record, from: :watching, to: :stay, do: [watch_record: nil])
  ignore(:watch_record, from: [:driving, :paused])

  def parked(facts, _payload), do: match?(%{parked: true}, facts)

  def clear(facts, _payload),
    do: match?(%{mode: :drive, parked: false, coordinator: false}, facts)
end
