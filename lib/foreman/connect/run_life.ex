defmodule Foreman.Connect.RunLife do
  @moduledoc false
  use Foreman.Fsm

  initial(:unseen)
  state(:unseen)
  state(:offered)
  state(:working)
  state(:waiting)
  state(:stopping)
  state(:finished)

  event(:start)
  event(:progress)
  event(:ask)
  event(:answer)
  event(:stop)
  event(:finish)
  event(:recover_workspace)

  guard(:declined?)
  guard(:allowed_stage?)
  guard(:check_progress?)
  guard(:allowed_ask?)
  guard(:agent_only_done?)
  guard(:agent_stops?)
  guard(:matching_answer?)
  guard(:can_decline_offer?)
  guard(:unapproved_merge?)
  guard(:can_finish?)
  guard(:child_at_exit?)
  guard(:agent_child?)

  effects([
    :decline,
    :accept,
    :record_stage,
    :name_allowed_stages,
    :report_checks,
    :open_ask,
    :blocked_ask,
    :deliver_answer,
    :stale_answer,
    :stop_run,
    :record_finish,
    :return_child,
    :blocked_child_exit,
    :blocked_merge,
    :blocked_finish,
    :foreman_only_finish,
    :interrupt_start,
    :end_workspace
  ])

  transition(:start, from: :unseen, to: :finished, guard: :declined?, do: [decline: nil])
  transition(:start, from: :unseen, to: :offered, do: [accept: nil])
  invalid(:start, from: :any)

  group(:moving, [:offered, :working])

  transition(:progress,
    from: :working,
    to: :stay,
    guard: :check_progress?,
    do: [report_checks: nil]
  )

  transition(:progress,
    from: :moving,
    to: :working,
    guard: :allowed_stage?,
    do: [record_stage: nil]
  )

  transition(:progress, from: :moving, to: :stay, do: [name_allowed_stages: nil])
  invalid(:progress, from: :any)

  transition(:ask, from: :working, to: :waiting, guard: :allowed_ask?, do: [open_ask: nil])
  transition(:ask, from: :working, to: :stay, do: [blocked_ask: nil])
  invalid(:ask, from: :any)

  transition(:answer,
    from: :waiting,
    to: :working,
    guard: :matching_answer?,
    do: [deliver_answer: nil]
  )

  transition(:answer, from: :waiting, to: :stay, do: [stale_answer: nil])
  invalid(:answer, from: :any)

  group(:stoppable, [:offered, :working, :waiting])
  transition(:stop, from: :stoppable, to: :stopping, do: [stop_run: nil])
  invalid(:stop, from: :any)

  group(:finishable, [:working, :waiting, :stopping])

  transition(:finish,
    from: :offered,
    to: :stay,
    guard: :agent_only_done?,
    do: [foreman_only_finish: nil]
  )

  transition(:finish,
    from: :working,
    to: :finished,
    guard: :agent_stops?,
    do: [record_finish: nil]
  )

  transition(:finish,
    from: :finishable,
    to: :stay,
    guard: :agent_only_done?,
    do: [foreman_only_finish: nil]
  )

  transition(:finish,
    from: :offered,
    to: :finished,
    guard: :can_decline_offer?,
    do: [record_finish: nil]
  )

  transition(:finish, from: :working, to: :stay, guard: :child_at_exit?, do: [return_child: nil])

  transition(:finish,
    from: :finishable,
    to: :stay,
    guard: :agent_child?,
    do: [blocked_child_exit: nil]
  )

  transition(:finish,
    from: :finishable,
    to: :stay,
    guard: :unapproved_merge?,
    do: [blocked_merge: nil]
  )

  transition(:finish,
    from: :finishable,
    to: :finished,
    guard: :can_finish?,
    do: [record_finish: nil]
  )

  transition(:finish, from: :finishable, to: :stay, do: [blocked_finish: nil])
  invalid(:finish, from: :any)

  transition(:recover_workspace, from: :offered, to: :stay, do: [interrupt_start: nil])

  transition(:recover_workspace,
    from: [:stopping, :finished],
    to: :stay,
    do: [end_workspace: nil]
  )

  ignore(:recover_workspace, from: [:working, :waiting])
  invalid(:recover_workspace, from: :unseen)

  def allowed_ask?(
        record,
        %{origin: :foreman, frame: %{"content" => %{"records" => true}}} = payload
      ),
      do:
        match?(%{"phase" => "publishing"}, Foreman.Connect.RecordsGate.gate(record)) and
          is_map(payload.context[:records_target])

  def allowed_ask?(_record, %{origin: :foreman}), do: true

  def allowed_ask?(_record, %{origin: :agent, frame: %{"kind" => kind}}),
    do: kind in ~w(question pictures)

  def matching_answer?(record, %{frame: %{"ask" => id, "outcome" => outcome} = frame}) do
    case record["asks"][id] do
      %{"kind" => "merge", "records" => true, "commit" => pin} ->
        (outcome == "approved" and frame["commit"] == pin) or
          outcome in ~w(out_of_date unanswered merged withdrawn)

      %{"kind" => "merge", "commit" => pin}
      when outcome in ~w(approved merged out_of_date unanswered) ->
        frame["commit"] == pin

      %{} ->
        outcome in ~w(answered withdrawn unanswered)

      nil ->
        false
    end
  end

  def agent_only_done?(_data, %{origin: :agent, frame: %{"outcome" => outcome}}),
    do: outcome != "done"

  def agent_only_done?(_data, _payload), do: false

  def agent_stops?(_data, %{origin: :agent, frame: %{"outcome" => "stopped", "summary" => reason}})
      when is_binary(reason),
      do: String.trim(reason) != ""

  def agent_stops?(_data, _payload), do: false

  def can_decline_offer?(_data, %{frame: %{"outcome" => outcome}}),
    do: outcome in ~w(stopped failed)

  def unapproved_merge?(record, %{frame: %{"outcome" => "merged"} = frame}) do
    records = Foreman.Connect.RecordsGate.gate(record)

    (records != nil and records["phase"] != "complete") or
      not Foreman.Connect.MergeGate.approved_finish?(record, frame["commit"])
  end

  def unapproved_merge?(_record, _payload), do: false

  def agent_child?(record, %{origin: :agent}), do: Foreman.Connect.Execution.child?(record)
  def agent_child?(_record, _payload), do: false

  def child_at_exit?(record, %{frame: %{"outcome" => "done"}} = payload),
    do: agent_child?(record, payload) and :end in payload.allowed

  def child_at_exit?(_record, _payload), do: false

  def can_finish?(_data, %{frame: %{"outcome" => "done"}, allowed: allowed, context: context}) do
    match?(%{unmerged_commits?: false, open_pull_request?: false}, context) and :end in allowed
  end

  def can_finish?(_data, _payload), do: true

  def final_check_stage(stage), do: stage ++ ["running final checks"]

  def check_progress?(%{"merge" => %{}, "stage" => stage}, %{
        origin: :foreman,
        context: %{final_checks?: true},
        frame: %{"stage" => display}
      }),
      do: display in [stage, final_check_stage(stage)]

  def check_progress?(_record, _payload), do: false

  def allowed_stage?(%{"status" => "offered", "launch" => _}, %{
        origin: :foreman,
        context: %{started_workspace: _},
        frame: %{"stage" => ["start"]}
      }),
      do: true

  def allowed_stage?(_data, %{frame: %{"stage" => path}, allowed: allowed}), do: path in allowed

  def declined?(_data, %{decline: %{}}), do: true
  def declined?(_data, _payload), do: false
end
