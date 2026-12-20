\* Model fragment. The table, state-to-stage map and edges are generated.
VARIABLES st, ret, visible, go, head, reviewed, tried, picked, approved, merged,
          prevStage, viaStage, reentered, abandonedStep
vars == <<st, ret, visible, go, head, reviewed, tried, picked, approved, merged,
          prevStage, viaStage, reentered, abandonedStep>>

MaxHead == 3
Eff(s, r) == IF s \in Interrupts THEN r ELSE s
StageOf(s, r) == LET effective == Eff(s, r) IN
  IF effective \in DOMAIN StageMap THEN StageMap[effective] ELSE "none"

Init ==
  /\ st = InitialState /\ ret = "none" /\ visible \in BOOLEAN /\ go = FALSE
  /\ head = 0 /\ reviewed = -1 /\ tried = -1 /\ picked = FALSE
  /\ approved = -1 /\ merged = FALSE /\ prevStage = "start"
  /\ viaStage = "none" /\ reentered = FALSE /\ abandonedStep = FALSE

\* clear is checked in the per-repo machine. Unclaimed, slot and digest can only block select.
Guard(name, payload) == CASE
  name = "clear" -> TRUE
  [] name = "go_unclaimed_slot_free_and_digest_matches" -> go
  [] name = "not_visible_or_picked_or_specified" -> ~visible \/ picked
  [] name = "visible_and_not_picked" -> visible /\ ~picked
  [] name = "visible" -> visible
  [] name = "not_visible" -> ~visible
  [] name = "approve_names_current_head" -> approved = head
  [] name = "regate_passes" -> payload = TRUE
  [] name = "regate_fails" -> payload = FALSE
  [] name = "return_to_or_edge" ->
      payload = ret \/ <<StageOf(st, ret), StageOf(payload, ret)>> \in Edges

\* Unknown observed facts still move according to the generated fallback row. They do not
\* carry the successful result of the event that missed (e.g. a stray report is not a new head).
HeadMoves(event, fallback) == ~fallback /\
  (event = "head_changed" \/ (event = "reported" /\ st \in {"building", "correcting"}))

Choose(from, event, to, via, reenter, fallback, enabled) ==
  /\ st = from /\ enabled
  /\ (~HeadMoves(event, fallback) \/ head < MaxHead)
  /\ st' = to
  /\ ret' = IF to \in Interrupts THEN Eff(st, ret) ELSE "none"
  /\ prevStage' = StageOf(st, ret) /\ viaStage' = via
  /\ reentered' = reenter /\ abandonedStep' = (event = "abandoned")
  /\ head' = IF HeadMoves(event, fallback) THEN head + 1 ELSE head
  /\ reviewed' = IF ~fallback /\ event = "verdict_pass" /\ st = "reviewing" THEN head ELSE reviewed
  /\ tried' = IF ~fallback /\ event = "presented" THEN head ELSE tried
  /\ picked' = IF ~fallback /\ event = "picked" THEN TRUE ELSE picked
  /\ merged' = IF event = "merge_verified" THEN TRUE ELSE merged
  /\ UNCHANGED <<visible, go, approved>>

OwnerGo == ~go /\ go' = TRUE
  /\ UNCHANGED <<st, ret, visible, head, reviewed, tried, picked, approved, merged,
                prevStage, viaStage, reentered, abandonedStep>>
OwnerApproves == st = "awaiting_approve" /\ approved # head /\ approved' = head
  /\ UNCHANGED <<st, ret, visible, go, head, reviewed, tried, picked, merged,
                prevStage, viaStage, reentered, abandonedStep>>
Ended == st \in Ends /\ UNCHANGED vars

BuildOn == {"building", "reviewing", "correcting", "trying", "writing_pr", "publishing",
            "awaiting_approve", "merging", "closing", "done"}
PublishOn == {"writing_pr", "publishing", "awaiting_approve", "merging", "closing", "done"}

NoBuildWithoutGo == st # InitialState => go
StepsFollowBlueprint ==
  LET now == StageOf(st, ret) IN
    IF viaStage # "none" THEN
      <<prevStage, viaStage>> \in Edges /\ <<viaStage, now>> \in Edges
    ELSE
      \/ now = prevStage /\ ~reentered
      \/ <<prevStage, now>> \in Edges
      \/ IF abandonedStep /\ Len(AbandonEdge) = 2 THEN
           now = AbandonEdge[2] /\ prevStage # "start" /\
             (AbandonEdge[1] = "*" \/ prevStage = AbandonEdge[1])
         ELSE FALSE
MergeOnlyApprovedHead == (st = "merging" \/ merged) => approved = head
PublishOnlyReviewedHead == Eff(st, ret) \in PublishOn => reviewed = head
VisibleDesignFirst == (visible /\ Eff(st, ret) \in BuildOn) => picked
VisibleTriedBeforePublish == (visible /\ Eff(st, ret) \in PublishOn) => tried = head
