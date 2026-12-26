# Generated from skills 545626f44fc9e5b61884c83d87a7967912dfc757. Do not edit; run mix foreman.factory.generate.
# Blueprint SHA-256: efcb5f77a7f03489718cb272ea005b3708b6170812531b974abf5fa738ff2528
defmodule Foreman.BuildMachine do
  @moduledoc "Generated per-build transition table."
  use Foreman.Fsm
  def pin, do: "545626f44fc9e5b61884c83d87a7967912dfc757"
  def digest, do: "efcb5f77a7f03489718cb272ea005b3708b6170812531b974abf5fa738ff2528"

  initial(:waiting)
  state(:waiting)
  state(:briefing)
  state(:launching)
  state(:designing)
  state(:design_review)
  state(:writing_design_question)
  state(:filing_design_question)
  state(:design_pick)
  state(:rebriefing)
  state(:relaunching)
  state(:building)
  state(:reviewing)
  state(:correcting)
  state(:trying)
  state(:writing_pr)
  state(:publishing)
  state(:awaiting_approve)
  state(:merging)
  state(:closing)
  state(:done)
  state(:abandoned)
  state(:asked)
  state(:held)
  event(:go_ready, source: :observed)
  event(:brief_written, source: :observed)
  event(:started, source: :claimed)
  event(:images, source: :observed)
  event(:reported, source: :observed)
  event(:verdict_pass, source: :observed)
  event(:design_question_written, source: :observed)
  event(:design_question_open, source: :claimed)
  event(:verdict_findings, source: :observed)
  event(:picked, source: :observed)
  event(:revise, source: :observed)
  event(:question, source: :observed)
  event(:answered, source: :observed)
  event(:owner_answered, source: :observed)
  event(:research_sent_back, source: :observed)
  event(:research_accepted, source: :observed)
  event(:verdict_sent_back, source: :observed)
  event(:presented, source: :observed)
  event(:try_failed, source: :observed)
  event(:pr_written, source: :observed)
  event(:routing_requires_review, source: :claimed)
  event(:published, source: :claimed)
  event(:gate_failed, source: :claimed)
  event(:conflict, source: :claimed)
  event(:approved, source: :observed)
  event(:approval_gates_stale, source: :observed)
  event(:head_changed, source: :observed)
  event(:sent_back, source: :observed)
  event(:merge_failed, source: :claimed)
  event(:merge_verified, source: :claimed)
  event(:evidence_written, source: :observed)
  event(:retired, source: :claimed)
  event(:abandoned, source: :observed)
  event(:no_row, source: :observed)
  event(:timeout, source: :observed)
  event(:result_unknown, source: :observed)
  event(:agent_failed, source: :observed)
  event(:launch_failed, source: :observed)
  event(:install_failed, source: :observed)
  event(:usage_limit, source: :observed)
  event(:owner_hold, source: :observed)
  event(:recovery_resume, source: :observed)
  event(:recovery_owner, source: :observed)
  event(:owner_released, source: :observed)
  event(:owner_resume, source: :observed)
  guard(:go_unclaimed_slot_free_and_digest_matches)
  guard(:clear)
  guard(:not_visible_or_picked_or_specified)
  guard(:visible_and_not_picked)
  guard(:review_required_or_visible)
  guard(:review_not_required_and_non_visible)
  guard(:visible)
  guard(:not_visible)
  guard(:research_ticket)
  guard(:research_resources_retired)
  guard(:approve_names_current_head)
  guard(:regate_passes)
  guard(:regate_fails)
  guard(:pending_abandon_for_current_build)
  guard(:return_to_only)
  guard(:matching_owner_stop)

  effects([
    :launch_prepare,
    :start_briefer,
    :launch_fill,
    :launch_start,
    :start_presenter_for_images,
    :start_mockup_reviewer,
    :start_design_question_writer,
    :file_design_question,
    :retire_design_round,
    :launch_round,
    :start_build_briefer,
    :launch_design_round,
    :log_review,
    :start_reviewer,
    :start_pr_writer,
    :start_answerer,
    :relay_answer,
    :log_try_it,
    :start_presenter,
    :log_publish,
    :retire_research,
    :launch_fix_round_with_stuck_review_model_policy,
    :launch_sent_back_round,
    :publish_with_brief_gates,
    :print_pr_line,
    :start_reviewer_with_log,
    :approved,
    :run_guarded_merge,
    :sync_main,
    :install,
    :retire_close,
    :start_follow_up,
    :publish_records_pr,
    :log_end,
    :retire_keep,
    :log_hold,
    :docket_hold,
    :start_recovery,
    :instruct_stop,
    :docket_release,
    :log_recovery,
    :wait,
    :instruct_resume
  ])

  transition(:go_ready,
    from: :waiting,
    to: :briefing,
    guard: :go_unclaimed_slot_free_and_digest_matches,
    do: [launch_prepare: nil, start_briefer: nil],
    notes: [actor: :world, via: "select"]
  )

  transition(:brief_written,
    from: :briefing,
    to: :launching,
    do: [launch_fill: nil, launch_start: nil],
    notes: [actor: :agent]
  )

  transition(:started,
    from: :launching,
    to: :building,
    guard: [:clear, :not_visible_or_picked_or_specified],
    do: [],
    notes: [actor: :runner]
  )

  transition(:started,
    from: :launching,
    to: :designing,
    guard: [:clear, :visible_and_not_picked],
    do: [],
    notes: [actor: :runner]
  )

  transition(:images,
    from: :designing,
    to: :designing,
    do: [start_presenter_for_images: nil],
    notes: [actor: :world]
  )

  transition(:reported,
    from: :designing,
    to: :design_review,
    do: [start_mockup_reviewer: nil],
    notes: [actor: :world]
  )

  transition(:verdict_pass,
    from: :design_review,
    to: :writing_design_question,
    do: [start_design_question_writer: nil],
    notes: [actor: :agent]
  )

  transition(:design_question_written,
    from: :writing_design_question,
    to: :filing_design_question,
    do: [file_design_question: nil],
    notes: [actor: :agent]
  )

  transition(:design_question_open,
    from: :filing_design_question,
    to: :design_pick,
    guard: :clear,
    do: [retire_design_round: nil],
    notes: [actor: :runner]
  )

  transition(:verdict_findings,
    from: :design_review,
    to: :designing,
    do: [launch_round: nil],
    notes: [actor: :agent]
  )

  transition(:picked,
    from: :design_pick,
    to: :rebriefing,
    do: [start_build_briefer: nil],
    notes: [actor: :owner]
  )

  transition(:revise,
    from: :design_pick,
    to: :designing,
    do: [launch_design_round: nil],
    notes: [actor: :owner, reenter: true]
  )

  transition(:brief_written,
    from: :rebriefing,
    to: :relaunching,
    do: [launch_prepare: nil, launch_fill: nil, launch_start: nil],
    notes: [actor: :agent]
  )

  transition(:started,
    from: :relaunching,
    to: :building,
    guard: :clear,
    do: [],
    notes: [actor: :runner]
  )

  transition(:reported,
    from: :building,
    to: :reviewing,
    guard: :review_required_or_visible,
    do: [log_review: nil, start_reviewer: nil],
    notes: [actor: :world]
  )

  transition(:reported,
    from: :building,
    to: :writing_pr,
    guard: :review_not_required_and_non_visible,
    do: [start_pr_writer: nil],
    notes: [actor: :world]
  )

  transition(:question,
    from: [:designing, :building, :correcting],
    to: :asked,
    do: [start_answerer: nil],
    notes: [actor: :world]
  )

  transition(:answered,
    from: :asked,
    to: {:data, :return_to, [:designing, :building, :correcting]},
    do: [relay_answer: nil],
    notes: [actor: :agent]
  )

  transition(:owner_answered,
    from: :asked,
    to: {:data, :return_to, [:designing, :building, :correcting]},
    do: [relay_answer: nil],
    notes: [actor: :owner]
  )

  transition(:verdict_pass,
    from: :reviewing,
    to: :trying,
    guard: :visible,
    do: [log_try_it: nil, start_presenter: nil],
    notes: [actor: :agent]
  )

  transition(:verdict_pass,
    from: :reviewing,
    to: :writing_pr,
    guard: :not_visible,
    do: [log_publish: nil, start_pr_writer: nil],
    notes: [actor: :agent]
  )

  transition(:research_sent_back,
    from: :reviewing,
    to: :briefing,
    guard: [:research_ticket, :research_resources_retired],
    do: [launch_prepare: nil, start_briefer: nil],
    notes: [actor: :owner]
  )

  transition(:research_accepted,
    from: :reviewing,
    to: :closing,
    guard: :research_ticket,
    do: [retire_research: nil],
    notes: [actor: :owner]
  )

  transition(:verdict_findings,
    from: :reviewing,
    to: :correcting,
    do: [launch_fix_round_with_stuck_review_model_policy: nil],
    notes: [actor: :agent]
  )

  transition(:verdict_sent_back,
    from: :reviewing,
    to: :building,
    do: [launch_sent_back_round: nil],
    notes: [actor: :agent]
  )

  transition(:reported,
    from: :correcting,
    to: :reviewing,
    do: [log_review: nil, start_reviewer: nil],
    notes: [actor: :world]
  )

  transition(:presented,
    from: :trying,
    to: :writing_pr,
    do: [log_publish: nil, start_pr_writer: nil],
    notes: [actor: :agent]
  )

  transition(:try_failed,
    from: :trying,
    to: :building,
    do: [launch_round: nil],
    notes: [actor: :agent]
  )

  transition(:pr_written,
    from: :writing_pr,
    to: :publishing,
    do: [publish_with_brief_gates: nil],
    notes: [actor: :agent]
  )

  transition(:routing_requires_review,
    from: :writing_pr,
    to: :reviewing,
    guard: :clear,
    do: [log_review: nil, start_reviewer: nil],
    notes: [actor: :runner]
  )

  transition(:published,
    from: :publishing,
    to: :awaiting_approve,
    guard: :clear,
    do: [print_pr_line: nil],
    notes: [actor: :runner]
  )

  transition([:gate_failed, :conflict],
    from: :publishing,
    to: :reviewing,
    guard: :clear,
    do: [log_review: nil, start_reviewer_with_log: nil],
    notes: [actor: :runner]
  )

  transition(:approved,
    from: :awaiting_approve,
    to: :merging,
    guard: :approve_names_current_head,
    do: [approved: nil, run_guarded_merge: nil],
    notes: [actor: :owner]
  )

  transition(:approval_gates_stale,
    from: :awaiting_approve,
    to: :merging,
    guard: [:approve_names_current_head, :regate_passes],
    do: [approved: nil, run_guarded_merge: nil],
    notes: [actor: :world]
  )

  transition(:approval_gates_stale,
    from: :awaiting_approve,
    to: :reviewing,
    guard: [:approve_names_current_head, :regate_fails],
    do: [log_review: nil, start_reviewer: nil],
    notes: [actor: :world]
  )

  transition([:head_changed, :sent_back],
    from: :awaiting_approve,
    to: :reviewing,
    do: [log_review: nil, start_reviewer: nil],
    notes: [actor: :world]
  )

  transition(:merge_failed,
    from: :merging,
    to: :merging,
    guard: [:clear, :regate_passes],
    do: [approved: nil],
    notes: [actor: :runner]
  )

  transition(:merge_failed,
    from: :merging,
    to: :reviewing,
    guard: [:clear, :regate_fails],
    do: [log_review: nil, start_reviewer: nil],
    notes: [actor: :runner]
  )

  transition(:merge_verified,
    from: :merging,
    to: :closing,
    guard: :clear,
    do: [sync_main: nil, install: nil],
    notes: [actor: :runner]
  )

  transition(:evidence_written,
    from: :closing,
    to: :closing,
    do: [retire_close: nil, start_follow_up: nil, publish_records_pr: nil],
    notes: [actor: :agent]
  )

  transition(:retired, from: :closing, to: :done, guard: :clear, do: [], notes: [actor: :runner])

  transition(:abandoned,
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :abandoned,
    guard: :pending_abandon_for_current_build,
    do: [log_end: nil, retire_keep: nil],
    notes: [actor: :owner]
  )

  transition(
    [
      :no_row,
      :timeout,
      :result_unknown,
      :agent_failed,
      :launch_failed,
      :install_failed,
      :usage_limit
    ],
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [actor: :world]
  )

  transition(:owner_hold,
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, instruct_stop: nil],
    notes: [actor: :owner]
  )

  transition(:recovery_resume,
    from: :held,
    to:
      {:data, :return_to,
       [
         :briefing,
         :launching,
         :designing,
         :design_review,
         :writing_design_question,
         :filing_design_question,
         :design_pick,
         :rebriefing,
         :relaunching,
         :building,
         :reviewing,
         :correcting,
         :trying,
         :writing_pr,
         :publishing,
         :awaiting_approve,
         :merging,
         :closing
       ]},
    guard: :return_to_only,
    do: [docket_release: nil, log_recovery: nil],
    notes: [actor: :agent]
  )

  transition(:recovery_owner, from: :held, to: :held, do: [wait: nil], notes: [actor: :agent])

  transition([:owner_released, :owner_answered],
    from: :held,
    to:
      {:data, :return_to,
       [
         :briefing,
         :launching,
         :designing,
         :design_review,
         :writing_design_question,
         :filing_design_question,
         :design_pick,
         :rebriefing,
         :relaunching,
         :building,
         :reviewing,
         :correcting,
         :trying,
         :writing_pr,
         :publishing,
         :awaiting_approve,
         :merging,
         :closing
       ]},
    do: [log_recovery: nil],
    notes: [actor: :owner]
  )

  transition(:owner_resume,
    from: :held,
    to:
      {:data, :return_to,
       [
         :briefing,
         :launching,
         :designing,
         :design_review,
         :writing_design_question,
         :filing_design_question,
         :design_pick,
         :rebriefing,
         :relaunching,
         :building,
         :reviewing,
         :correcting,
         :trying,
         :writing_pr,
         :publishing,
         :awaiting_approve,
         :merging,
         :closing
       ]},
    guard: :matching_owner_stop,
    do: [instruct_resume: nil, log_recovery: nil],
    notes: [actor: :owner]
  )

  # Generated coverage: observed misses use spec row 35 where it can hold.
  transition(
    [
      :go_ready,
      :research_sent_back,
      :research_accepted,
      :approved,
      :approval_gates_stale,
      :abandoned,
      :recovery_resume,
      :owner_resume
    ],
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  invalid(
    [
      :go_ready,
      :brief_written,
      :images,
      :reported,
      :verdict_pass,
      :design_question_written,
      :verdict_findings,
      :picked,
      :revise,
      :question,
      :answered,
      :owner_answered,
      :research_sent_back,
      :research_accepted,
      :verdict_sent_back,
      :presented,
      :try_failed,
      :pr_written,
      :approved,
      :approval_gates_stale,
      :head_changed,
      :sent_back,
      :evidence_written,
      :abandoned,
      :no_row,
      :timeout,
      :result_unknown,
      :agent_failed,
      :launch_failed,
      :install_failed,
      :usage_limit,
      :owner_hold,
      :recovery_resume,
      :recovery_owner,
      :owner_released,
      :owner_resume
    ],
    from: [:waiting, :done, :abandoned]
  )

  transition([:brief_written],
    from: [
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  invalid(
    [
      :started,
      :design_question_open,
      :routing_requires_review,
      :published,
      :gate_failed,
      :conflict,
      :merge_failed,
      :merge_verified,
      :retired
    ],
    from: [
      :waiting,
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :done,
      :abandoned,
      :asked,
      :held
    ]
  )

  transition([:images],
    from: [
      :briefing,
      :launching,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:reported],
    from: [
      :briefing,
      :launching,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:verdict_pass],
    from: [
      :briefing,
      :launching,
      :designing,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:design_question_written],
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:verdict_findings],
    from: [
      :briefing,
      :launching,
      :designing,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:picked, :revise],
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:question],
    from: [
      :briefing,
      :launching,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :reviewing,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:answered],
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:owner_answered],
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:verdict_sent_back],
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:presented, :try_failed],
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:pr_written],
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:head_changed, :sent_back],
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :merging,
      :closing,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:evidence_written],
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :asked,
      :held
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  transition([:recovery_owner, :owner_released],
    from: [
      :briefing,
      :launching,
      :designing,
      :design_review,
      :writing_design_question,
      :filing_design_question,
      :design_pick,
      :rebriefing,
      :relaunching,
      :building,
      :reviewing,
      :correcting,
      :trying,
      :writing_pr,
      :publishing,
      :awaiting_approve,
      :merging,
      :closing,
      :asked
    ],
    to: :held,
    do: [log_hold: nil, docket_hold: nil, start_recovery: nil],
    notes: [generated_from: "spec row 35"]
  )

  def go_unclaimed_slot_free_and_digest_matches(data, payload),
    do: Foreman.BuildGuards.check(:go_unclaimed_slot_free_and_digest_matches, data, payload)

  def clear(data, payload), do: Foreman.BuildGuards.check(:clear, data, payload)

  def not_visible_or_picked_or_specified(data, payload),
    do: Foreman.BuildGuards.check(:not_visible_or_picked_or_specified, data, payload)

  def visible_and_not_picked(data, payload),
    do: Foreman.BuildGuards.check(:visible_and_not_picked, data, payload)

  def review_required_or_visible(data, payload),
    do: Foreman.BuildGuards.check(:review_required_or_visible, data, payload)

  def review_not_required_and_non_visible(data, payload),
    do: Foreman.BuildGuards.check(:review_not_required_and_non_visible, data, payload)

  def visible(data, payload), do: Foreman.BuildGuards.check(:visible, data, payload)
  def not_visible(data, payload), do: Foreman.BuildGuards.check(:not_visible, data, payload)

  def research_ticket(data, payload),
    do: Foreman.BuildGuards.check(:research_ticket, data, payload)

  def research_resources_retired(data, payload),
    do: Foreman.BuildGuards.check(:research_resources_retired, data, payload)

  def approve_names_current_head(data, payload),
    do: Foreman.BuildGuards.check(:approve_names_current_head, data, payload)

  def regate_passes(data, payload), do: Foreman.BuildGuards.check(:regate_passes, data, payload)
  def regate_fails(data, payload), do: Foreman.BuildGuards.check(:regate_fails, data, payload)

  def pending_abandon_for_current_build(data, payload),
    do: Foreman.BuildGuards.check(:pending_abandon_for_current_build, data, payload)

  def return_to_only(data, payload), do: Foreman.BuildGuards.check(:return_to_only, data, payload)

  def matching_owner_stop(data, payload),
    do: Foreman.BuildGuards.check(:matching_owner_stop, data, payload)
end
