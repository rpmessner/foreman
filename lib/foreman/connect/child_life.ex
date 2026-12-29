defmodule Foreman.Connect.ChildLife do
  @moduledoc false
  use Foreman.Fsm

  initial(:pending)
  state(:pending)
  state(:launching)
  state(:active)
  state(:retiring)
  state(:returned)

  event(:reconcile)
  event(:launch)
  event(:attached)
  event(:done)
  event(:ended)

  effects([:launch_child, :find_child, :end_child])

  transition(:reconcile, from: :pending, to: :stay, do: [launch_child: nil])
  transition(:reconcile, from: :launching, to: :stay, do: [find_child: nil])
  transition(:reconcile, from: :retiring, to: :stay, do: [end_child: nil])
  ignore(:reconcile, from: [:active, :returned])

  transition(:launch, from: :pending, to: :launching, do: [])
  transition(:attached, from: :launching, to: :active, do: [])
  transition(:done, from: :active, to: :retiring, do: [])
  transition(:ended, from: :retiring, to: :returned, do: [])
  invalid(:launch, from: :any)
  invalid(:attached, from: :any)
  invalid(:done, from: :any)
  invalid(:ended, from: :any)
end
