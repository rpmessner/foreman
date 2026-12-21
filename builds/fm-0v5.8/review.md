# Review: fm-0v5.8 round 1

Reviewed `97e4dbd` on `feat/fm-0v5.8-answerer` against base `932d5e4` (8 files, 341 lines added). Reviewer: repo coordinator `t5cj`. This is the agreed partial slice: row 14 only; rows 15 and 16 fail closed until skills ships sk-xr6.45 (answerer result contract) and sk-xr6.47 (relay record).

## Standards

- **Important: none.**
- **Minor:** `Build` sets `return_to` on the view with `if event == :question` after the table step (`lib/foreman/runner/build.ex`). It is data, not a transition, so the state-machine rule holds, but the special case will want to move beside the other `return_to` handling when fm-0v5.9 lands its own.
- **Minor:** `Runner.wake/2` and `Poller` now carry the line; `Runner.poll/1` still sends `:wake`. Both paths are handled. No stale caller of the removed `handle_call(:wake, ...)` remains.

## Spec

- **Important: a question the runner cannot act on is dropped without a trace.** A build's question exists only in its message line. `Question.route/2` returns nil when no repo or more than one repo records the ticket; `Build.next_event/2` returns nil when the ticket already has an open docket question; and the reader passes no question when the repo is not driving. In each case the line is discarded and nothing is printed, so in a driving repo the build waits with no answerer, no hold and no line on the runner terminal saying why. Decision 9 makes messages wake-ups and records the deciders, but a question has no record, so losing the line loses the question. The runner must at least say so.
- **Partial, as agreed:** acceptance 17 is covered up to the hand-off to the answerer. Rows 15 and 16, the owner-answer wait and exactly-once relay are not built.
- **Open for the next round, depends on skills:** `Records.question_state/3` rebuilds `asked` from any answerer `agent` line in the current phase. Once answers are relayed, a build that returned to `building` would be rebuilt as `asked` again after a restart unless the relay is recorded (sk-xr6.47).
- No scope creep. `factory.pin`, the generated table and `tickets/` are unchanged.

## Risk

- Input from the runner's terminal is untrusted text. The path form is confined to `<recorded worktree>/builds/<ticket>/question.md`, checked with `lstat`, size-limited and required to be a regular file; inline text starting with `/` is not read as a file. Spec paths are taken only from the brief and ticket and reject `.` and `..` segments. This is sound.
- No relay can happen: `relay_answer` always returns an error and a present result holds the build. Safe because nothing reaches `hc send`; the scratch release log shows zero relays.
- No repo is set to drive, so none of this runs outside tests today.

## Result

Findings: Standards 0 Important (2 Minor); Spec 1 Important (silently dropped question); Risk none. Sent back as round 2 for the dropped-question finding only.

# Review: fm-0v5.8 round 2

Reviewed `398f381` against round 1 head `97e4dbd` (base `932d5e4`). Reviewer: repo coordinator `t5cj`.

## Standards

No findings. The refusals are decided where the fact is known (routing in `Question`, drive permission in the repo reader, build state in `Build`) and all print through one `Lines.question_ignored/4`. A refused question returns no table event, so no transition happens outside the machine.

## Spec

The round 1 finding is fixed: every case where a question line cannot be acted on prints one `QUESTION ignored: <reason>` line and takes no step (no route, ambiguous route, malformed message, repo not driving, open docket question, ineligible state, unreadable file form, permission lost before the claim). Non-question lines print nothing new. Rows 15 and 16 still fail closed, as agreed.

## Risk

Unchanged from round 1: nothing can reach `hc send`, and no repo is set to drive.

## Result

Pass for the partial slice. The ticket stays open for rows 15 and 16, which wait on sk-xr6.45 and sk-xr6.47 in skills.
