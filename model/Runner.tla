\* Model fragment. The table, state-to-stage map and edges are generated.
VARIABLES st, ret, visible, go, head, reviewed, tried, picked, approved, merged,
          prevStage, viaStage, reentered, abandonedStep, reviewWaived, stopped, ownerResumeOK,
          research, researchAccepted, researchPrepareOK, abandonOK
vars == <<st, ret, visible, go, head, reviewed, tried, picked, approved, merged,
          prevStage, viaStage, reentered, abandonedStep, reviewWaived, stopped, ownerResumeOK,
          research, researchAccepted, researchPrepareOK, abandonOK>>

MaxHead == 3
Eff(s, r) == IF s \in Interrupts THEN r ELSE s
StageOf(s, r) == LET effective == Eff(s, r) IN
  IF effective \in DOMAIN StageMap THEN StageMap[effective] ELSE "none"

\* clear is checked in the per-repo machine. Unclaimed, slot and digest can only block select.
MaySkipReview(payload) == payload = "not_required" /\ ~visible

GuardValues(payload) == [
  clear |-> TRUE,
  go_unclaimed_slot_free_and_digest_matches |-> go,
  not_visible_or_picked_or_specified |-> (~visible \/ picked),
  visible_and_not_picked |-> (visible /\ ~picked),
  visible |-> visible,
  not_visible |-> ~visible,
  review_required_or_visible |-> ~MaySkipReview(payload),
  review_not_required_and_non_visible |-> MaySkipReview(payload),
  research_ticket |-> research,
  research_resources_retired |-> payload = "retired",
  approve_names_current_head |-> approved = head,
  regate_passes |-> payload = "passes",
  regate_fails |-> payload = "fails",
  return_to_only |-> payload = ret /\ ret \in DOMAIN StageMap,
  matching_owner_stop |-> stopped /\ payload = "ordered_resume",
  pending_abandon_for_current_build |-> payload = "pending_for_this_build"
]
Payloads(event) == CASE
  event = "recovery_resume" -> DOMAIN StageMap \cup {"none"}
  [] event = "merge_failed" -> {"passes", "fails"}
  [] event = "approval_gates_stale" -> {"passes", "fails"}
  [] event = "reported" -> {"required", "not_required", "unknown"}
  [] event = "owner_hold" -> {"stop_completed", "other_hold"}
  [] event = "owner_resume" -> {"ordered_resume", "no_matching_instruction"}
  [] event = "research_sent_back" -> {"retired", "resources_remain"}
  [] event = "abandoned" -> {"pending_for_this_build", "no_matching_abandonment"}
  [] OTHER -> {"none"}

Guard(name, payload) == GuardValues(payload)[name]

\* A no-op only means no change to the abstract data, not no FSM transition.
EventKinds == [
  go_ready |-> "none", brief_written |-> "none", started |-> "none", images |-> "none",
  reported |-> "report", verdict_pass |-> "review", verdict_findings |-> "none",
  picked |-> "pick", revise |-> "none", question |-> "none", answered |-> "none",
  owner_answered |-> "none", verdict_sent_back |-> "none", presented |-> "try",
  try_failed |-> "none", pr_written |-> "none", published |-> "none", gate_failed |-> "none",
  conflict |-> "none", approved |-> "none", head_changed |-> "newHead", sent_back |-> "none",
  merge_failed |-> "none", merge_verified |-> "merge", evidence_written |-> "none",
  approval_gates_stale |-> "none",
  retired |-> "none", abandoned |-> "abandon", no_row |-> "none", timeout |-> "none",
  result_unknown |-> "none", agent_failed |-> "none", launch_failed |-> "none",
  install_failed |-> "none", usage_limit |-> "none", owner_hold |-> "ownerHold",
  recovery_resume |-> "none", recovery_owner |-> "none", owner_released |-> "none",
  design_question_written |-> "none", design_question_open |-> "none",
  routing_requires_review |-> "routeReview", owner_resume |-> "ownerResume",
  research_accepted |-> "researchAccept", research_sent_back |-> "researchPrepare"
]

KnownNames ==
  /\ \A name \in TableEvents : Assert(name \in DOMAIN EventKinds, <<"unknown model event", name>>)
  /\ \A name \in TableGuards : Assert(name \in DOMAIN GuardValues("none"), <<"unknown model guard", name>>)

Init ==
  /\ st = InitialState /\ ret = "none" /\ visible \in BOOLEAN /\ go = FALSE
  /\ head = 0 /\ reviewed = -1 /\ tried = -1 /\ picked = FALSE
  /\ approved = -1 /\ merged = FALSE /\ prevStage = "start"
  /\ viaStage = "none" /\ reentered = FALSE /\ abandonedStep = FALSE /\ reviewWaived = FALSE
  /\ stopped = FALSE /\ ownerResumeOK = TRUE
  /\ research \in BOOLEAN /\ researchAccepted = FALSE /\ researchPrepareOK = TRUE
  /\ abandonOK = TRUE
  /\ KnownNames

\* A missed observed fact takes the generated hold row, not the success action of that fact.
Effect(event, fallback) == IF fallback THEN "none" ELSE EventKinds[event]
HeadMoves(effect) == effect = "newHead" \/ (effect = "report" /\ st \in {"building", "correcting"})

Choose(from, event, to, via, reenter, fallback, payload, enabled) ==
  LET effect == Effect(event, fallback) IN
    /\ st = from /\ enabled
    /\ (~HeadMoves(effect) \/ head < MaxHead)
    /\ st' = to
    /\ stopped' = (to = "held" /\ (IF st = "held" THEN stopped
                                    ELSE effect = "ownerHold" /\ payload = "stop_completed"))
    /\ ownerResumeOK' = (effect # "ownerResume" \/
                           (st = "held" /\ stopped /\ payload = "ordered_resume" /\ to = ret))
    /\ ret' = IF to \in Interrupts THEN Eff(st, ret) ELSE "none"
    /\ prevStage' = StageOf(st, ret) /\ viaStage' = via
    /\ reentered' = reenter /\ abandonedStep' = (effect = "abandon")
    /\ head' = IF HeadMoves(effect) THEN head + 1 ELSE head
    /\ reviewed' = IF effect = "review" /\ st = "reviewing" THEN head ELSE reviewed
    /\ reviewWaived' = IF HeadMoves(effect)
         THEN effect = "report" /\ st = "building" /\ to = "writing_pr" /\ payload = "not_required"
         ELSE (reviewWaived /\ effect # "routeReview")
    /\ tried' = IF effect = "try" THEN head ELSE tried
    /\ picked' = IF effect = "pick" THEN TRUE ELSE picked
    /\ merged' = (merged \/ effect = "merge")
    /\ researchAccepted' = (researchAccepted \/ effect = "researchAccept")
    /\ researchPrepareOK' = (effect # "researchPrepare" \/ (research /\ payload = "retired"))
    /\ abandonOK' = (effect # "abandon" \/ payload = "pending_for_this_build")
    /\ UNCHANGED <<visible, go, approved, research>>

OwnerGo == ~go /\ go' = TRUE
  /\ UNCHANGED <<st, ret, visible, head, reviewed, tried, picked, approved, merged,
                prevStage, viaStage, reentered, abandonedStep, reviewWaived, stopped, ownerResumeOK,
                research, researchAccepted, researchPrepareOK, abandonOK>>
OwnerApproves == st = "awaiting_approve" /\ approved # head /\ approved' = head
  /\ UNCHANGED <<st, ret, visible, go, head, reviewed, tried, picked, merged,
                prevStage, viaStage, reentered, abandonedStep, reviewWaived, stopped, ownerResumeOK,
                research, researchAccepted, researchPrepareOK, abandonOK>>
Ended == st \in Ends /\ UNCHANGED vars

PublishStages == {"publish", "merge-approval", "integrate"}
CloseoutStages == {"close-out"}
BuildStages == {"build", "review", "correct", "try-it"} \cup PublishStages \cup CloseoutStages
InStages(stages) == StageOf(st, ret) \in stages \/ st = "done"
ResearchCloseout == research /\ researchAccepted
NeedsPublishedHead == StageOf(st, ret) \in PublishStages \/ (InStages(CloseoutStages) /\ ~ResearchCloseout)
AllowedEdge(from, to) == <<from, to>> \in Edges /\ (<<from, to>> \in ResearchEdges => research)

NoBuildWithoutGo == st # InitialState => go
StepsFollowBlueprint ==
  LET now == StageOf(st, ret) IN
    IF st \in Interrupts THEN now = prevStage
    ELSE IF viaStage # "none" THEN
      AllowedEdge(prevStage, viaStage) /\ AllowedEdge(viaStage, now)
    ELSE
      \/ now = prevStage /\ ~reentered
      \/ AllowedEdge(prevStage, now)
      \/ IF abandonedStep /\ Len(AbandonEdge) = 2 THEN
           now = AbandonEdge[2] /\ prevStage # "start" /\
             (AbandonEdge[1] = "*" \/ prevStage = AbandonEdge[1])
         ELSE FALSE
MergeOnlyApprovedHead == (StageOf(st, ret) = "integrate" \/ merged) => approved = head
PublishOnlyReviewedHead == NeedsPublishedHead =>
  reviewed = head \/ (reviewWaived /\ ~visible)
VisibleDesignFirst == (visible /\ InStages(BuildStages)) => picked
VisibleTriedBeforePublish == (visible /\ NeedsPublishedHead) => tried = head
OwnerResumeMatchesStop == ownerResumeOK
CloseoutRequiresMergeOrResearchAccept == InStages(CloseoutStages) => merged \/ ResearchCloseout
ResearchPrepareRequiresRetiredResearch == researchPrepareOK
AbandonRequiresPendingAbandonment == abandonOK
