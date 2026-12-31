defmodule Foreman.Connect.MergeLife do
  @moduledoc false
  use Foreman.Fsm

  initial(:discovering)
  state(:discovering)
  state(:waiting)
  state(:checking)
  state(:dispatched)
  state(:verified)
  state(:installing)
  state(:closing)
  state(:correcting)
  state(:running_correction)
  state(:reporting)
  state(:report_waiting)
  state(:blocked)

  event(:reconcile)
  event(:ask)
  event(:answer)
  event(:dispatch)
  event(:conflict)
  event(:verified)
  event(:install)
  event(:close)
  event(:correct)
  event(:run_command)
  event(:command_passed)
  event(:report_failure)
  event(:ask_owner)
  event(:report_settled)
  event(:block_finish)
  event(:stop)

  guard(:already_merged?)
  guard(:sent_back?)

  effects([
    :discover_pull,
    :check_answer,
    :verify_dispatch,
    :drop_intent,
    :return_to_build,
    :prepare_closeout,
    :interrupted_install,
    :finish_closeout,
    :correct_closeout,
    :interrupted_correction,
    :report_closeout,
    :cancel_report,
    :blocked_closeout
  ])

  transition(:reconcile, from: :discovering, to: :stay, do: [discover_pull: nil])
  ignore(:reconcile, from: :waiting)
  transition(:reconcile, from: :checking, to: :stay, do: [check_answer: nil])
  transition(:reconcile, from: :dispatched, to: :stay, do: [verify_dispatch: nil])
  transition(:reconcile, from: :verified, to: :stay, do: [prepare_closeout: nil])
  transition(:reconcile, from: :installing, to: :stay, do: [interrupted_install: nil])
  transition(:reconcile, from: :closing, to: :stay, do: [finish_closeout: nil])
  transition(:reconcile, from: :correcting, to: :stay, do: [correct_closeout: nil])
  transition(:reconcile, from: :running_correction, to: :stay, do: [interrupted_correction: nil])
  transition(:reconcile, from: :reporting, to: :stay, do: [report_closeout: nil])
  ignore(:reconcile, from: :report_waiting)
  transition(:reconcile, from: :blocked, to: :stay, do: [blocked_closeout: nil])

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
  transition(:conflict, from: :dispatched, to: :stay, do: [return_to_build: nil])
  invalid(:conflict, from: :any)

  transition(:verified, from: [:discovering, :checking, :dispatched], to: :verified)
  invalid(:verified, from: :any)
  transition(:install, from: :verified, to: :installing)
  invalid(:install, from: :any)
  transition(:close, from: [:verified, :installing, :correcting], to: :closing)
  invalid(:close, from: :any)
  transition(:correct, from: :closing, to: :correcting)
  invalid(:correct, from: :any)
  transition(:run_command, from: :correcting, to: :running_correction)
  invalid(:run_command, from: :any)
  transition(:command_passed, from: :running_correction, to: :correcting)
  invalid(:command_passed, from: :any)
  transition(:report_failure, from: [:closing, :running_correction], to: :reporting)
  invalid(:report_failure, from: :any)
  transition(:ask_owner, from: :reporting, to: :report_waiting)
  invalid(:ask_owner, from: :any)
  transition(:report_settled, from: [:reporting, :report_waiting], to: :closing)
  invalid(:report_settled, from: :any)
  transition(:block_finish, from: :closing, to: :blocked)
  invalid(:block_finish, from: :any)

  transition(:stop, from: :checking, to: :stay, guard: :already_merged?)
  transition(:stop, from: [:discovering, :waiting, :checking], to: :stay, do: [drop_intent: nil])

  transition(:stop, from: :report_waiting, to: :closing, do: [cancel_report: nil])

  ignore(:stop,
    from: [
      :dispatched,
      :verified,
      :installing,
      :closing,
      :correcting,
      :running_correction,
      :reporting,
      :blocked
    ]
  )

  def sent_back?(_data, %{"outcome" => "unanswered"}), do: true
  def sent_back?(_data, _answer), do: false

  def already_merged?(_data, %{"outcome" => "merged"}), do: true
  def already_merged?(_data, _answer), do: false
end
