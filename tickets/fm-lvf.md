---
id: fm-lvf
title: "Runner follows dispatch code to the repos that own it"
type: epic
status: closed
priority: 2
parent: null
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-26
closed: 2026-12-27
close_reason: "Replaced by fm-2hj (owner approved 2026-12-28 04:02 UTC; instruction 29cf143af4d8): the new runner calls no dispatch script, so there is nothing to follow. Never started; no code."
---

## For you
The runner calls docket and its own code for work that today lives in dispatch scripts, so fixes to that code land in the repo that owns it.

## Why now
The audit (skills sk-gmv.2) found about 6,180 lines of dispatch code that belong elsewhere, and you asked on 2026-12-26 for the moves to be planned and ticketed (skills sk-hcd; order decided in sk-q-900b8a85d5d85961). The runner calls several of those scripts by path, so each move needs a matching change here.

## Touches
The runner's calls to `instruct.py`, `go-state.py`, `closeout.py records`, `loop_record.py tally` and `validate_result.py`, one ticket each; the tally reader and a result-check command move into foreman.

## Leaves alone
`launch.py`, the gate runner, `coordinator-start`, `file-design-question.py` and `repo_factory.py`, which stay in skills. Slot code needs no change here.

## How to check
Each child ticket's check passes, and `rg -n "instruct.py|go-state.py|validate_result.py" lib` in foreman finds no call left.

## Risk or cost
Medium: the runner matches script output and refusal text exactly, so each switch can cause holds if the new command differs. Nothing starts before skills is settled on the runner (fm-0v5.11).

## Visual change
No

## Details
Chain for each docket move: docket ships the command; dotfiles guards accept both forms; foreman and skills switch callers and skills leaves a forwarding script with the same stdout JSON, exit codes and stderr; dotfiles drops the old name; skills deletes the forwarder. Reviews: `builds/sk-hcd/message-r1..r4.md` in the skills repo.

## Notes
- 2026-12-26 docket: Backlog: Created without an approved epic
- 2026-12-26 user: [instruction df92544047a5] The paused tickets were approved again from the owner's window between 22:17 and 22:18 UTC on 2026-12-26, one by one; no agent did it. The owner is being asked whether that was meant (docket-q-8682af47594562ca, on docket-q9m). Until that is answered, do not start any ticket on the pause list (docket builds/docket-n0r/pause.md), do not move them again, and do not set or clear Go. Everything else in the earlier pause instruction stands, including finishing builds already running.
- 2026-12-26 user: [instruction df92544047a5 acting] holding fm-lvf.1 to .5 as they are until docket-q-8682af47594562ca is answered
- 2026-12-26 user: [instruction df92544047a5 done] fm-lvf.1 to .5 left open with the owner Go marks, not moved again; none started (all blocked by fm-0v5.11); waiting on docket-q-8682af47594562ca
- 2026-12-26 user: [instruction a43f321f4bc7] Owner answered docket-q-8682af47594562ca on 2026-12-26: "Keep them paused: move them back to Backlog". Move fm-lvf.1 to .5 to Backlog again, leaving any that has started. This replaces the wait in the previous instruction; the pause plan in docket builds/docket-n0r/pause.md stands. They will show in Work approvals as undecided: file no question or step asking the owner to approve them. If one is approved again after this, treat it as the owner's newer decision for that ticket and tell owner-chat, rather than moving it back.
- 2026-12-26 user: [instruction a43f321f4bc7 acting] owner answer verified in docket-q-8682af47594562ca; moving fm-lvf.1 to .5 to Backlog, none has started
- 2026-12-26 user: [instruction a43f321f4bc7 paused] docket refused: only the owner can park marked work; owner step filed with the exact triage park command
- 2026-12-26 user: [instruction 8365cae0699d] This replaces the earlier instruction to move the paused tickets to Backlog, which docket reserves for the owner. The owner chose "Keep them paused" (docket-q-8682af47594562ca). Hold fm-lvf.1 to .5 with docket hold <id> --reason "Paused by the owner until docket and dotfiles are on the runner" --waits-on fm-0v5.13. Withdraw owner step fm-s-ccbb96416689db3c: the hold makes it unnecessary. Leave the owner's Go marks alone, never use --waits-on owner, and file no step or question about this. If docket refuses a hold, keep the ticket unstarted and report the refusal here. When fm-0v5.13 closes, check that the holds waiting on it have ended and release any that have not.
- 2026-12-26 user: [instruction 8365cae0699d acting] recording holds on fm-lvf.1 to .5 waiting on fm-0v5.13; withdrawing step fm-s-ccbb96416689db3c
- 2026-12-26 user: [instruction 8365cae0699d done] step fm-s-ccbb96416689db3c withdrawn. docket refused all five holds: "hold requires a ready approved ticket" (each is blocked by fm-0v5.11). Kept unstarted; reported to docket-chat; will record the holds when fm-0v5.11 closes and they become ready
- 2026-12-26 user: [instruction fe4be58f03b2] No holds are needed for the paused code moves. Owner-chat added fm-0v5.13 as a blocker on docket-q9m.3 to .6, dot-uef.1 to .4 and fm-lvf.1 to .5; the sk-ax0 tickets, sk-ax0.12 aside, and dot-uef.6 to .9 all wait on one of those. They become ready on their own after fm-0v5.13 closes, with the owner's Go still in place. Drop any plan to place or release holds on them, and keep these blockers.
- 2026-12-26 user: [instruction fe4be58f03b2 acting] checking blockers
- 2026-12-26 user: [instruction fe4be58f03b2 done] fm-lvf.1 to .5 each list fm-0v5.13 in blocked_by (docket show); hold plan dropped; blockers kept
- 2026-12-26 user: Correction to the fe4be58f03b2 outcome evidence: only fm-lvf.4 and fm-lvf.5 list fm-0v5.13 directly. fm-lvf.2 and .3 wait on docket-q9m.3/.4/.6, which carry it. fm-lvf.1 waits only on docket-q9m.2 and fm-0v5.11, neither of which waits on fm-0v5.13; reported to docket-chat.
- 2026-12-26 user: [instruction a43f321f4bc7 done] lookup fm-lvf notes: replaced by instructions 8365cae0699d and fe4be58f03b2; no Backlog move is wanted, the pause is carried by the fm-0v5.13 blocker; step fm-s-ccbb96416689db3c withdrawn
