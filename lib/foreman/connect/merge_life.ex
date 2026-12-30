defmodule Foreman.Connect.MergeLife do
  @moduledoc false
  use Foreman.Fsm

  initial(:discovering)
  state(:discovering)
  state(:waiting)
  state(:checking)
  state(:dispatched)

  event(:reconcile)
  event(:ask)
  event(:answer)
  event(:dispatch)
  event(:stop)

  guard(:already_merged?)
  guard(:sent_back?)

  effects([:discover_pull, :check_answer, :verify_dispatch, :drop_intent, :return_to_build])

  transition(:reconcile, from: :discovering, to: :stay, do: [discover_pull: nil])
  ignore(:reconcile, from: :waiting)
  transition(:reconcile, from: :checking, to: :stay, do: [check_answer: nil])
  transition(:reconcile, from: :dispatched, to: :stay, do: [verify_dispatch: nil])

  transition(:ask, from: [:discovering, :checking], to: :waiting)
  invalid(:ask, from: :any)

  transition(:answer,
    from: :waiting,
    to: :stay,
    guard: :sent_back?,
    do: [return_to_build: nil]
  )

  transition(:answer, from: :waiting, to: :checking)
  invalid(:answer, from: :any)
  transition(:dispatch, from: :checking, to: :dispatched)
  invalid(:dispatch, from: :any)

  transition(:stop, from: :checking, to: :stay, guard: :already_merged?)
  transition(:stop, from: [:discovering, :waiting, :checking], to: :stay, do: [drop_intent: nil])
  ignore(:stop, from: :dispatched)

  def sent_back?(_data, %{"outcome" => "unanswered"}), do: true
  def sent_back?(_data, _answer), do: false

  def already_merged?(_data, %{"outcome" => "merged"}), do: true
  def already_merged?(_data, _answer), do: false
end
