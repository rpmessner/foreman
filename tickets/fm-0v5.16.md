---
id: fm-0v5.16
title: "The watcher accepts a merge logged after the fact"
type: bug
status: closed
priority: 0
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-20
closed: 2026-12-21
close_reason: "PR 14 merged as 7b5be09 at approved head 8b1936f; mix precommit passed on the merged tree; the sk-xr6.33 stage log replays as an inferred agreement. Not verified on the live watcher: it uses the change after its release is rebuilt and restarted."
stage: "end"
---

## For you
The watcher stops reporting a false disagreement when a coordinator's merge is logged after the fact, so the phase W streak counts real disagreements only.

## Why now
The watcher's first disagreement on skills (skills bug sk-dok, build sk-xr6.33, 2026-12-21) was false. The coordinator's move from merge-approval to integrate was logged by the close-out script after the merge, with the reason "merge verified on the base branch" and no head. The watcher only takes an approved head from a row logged by `closeout.py approved`, so it recorded "approval head unrecoverable" and predicted no move. By then `docket pull show` returns `closed`, so the approval cannot be read back. Any build logged this way resets the streak, which blocks the phase W bar.

## Touches
- `lib/foreman/runner/replay.ex`: the input for a merge-approval to integrate row whose reason is the script's verified-merge catch-up line and whose pull request matches the published one. The approved head is taken as the published head, and the watch line carries the inferred-input marker so the tally's inferred line counts it.
- Tests for that row, and for a catch-up row naming a different pull request (still unrecoverable).
- README: one sentence on which builds the watcher follows. It adds watch lines to builds already in flight from their next stage change; only builds seen from select count toward the 10.

## Leaves alone
The table, the pin, the guards, drive mode, and skills' scripts. No reading of closed pull requests from the forge.

## How to check
Replay the sk-xr6.33 stage log from the skills checkout in a test fixture: change 7 agrees, marked inferred. `mix precommit` passes.

## Risk or cost
Small. The risk is counting a real disagreement as agreement, limited by requiring the script's exact reason and a matching pull request, and by marking the line as inferred.

## Visual change
No

## Details
Evidence: `builds/sk-xr6.33/loop.md` in the skills checkout, stage rows at 2026-12-21T02:29:00Z and the watch line after them. The watcher was started at about 01:33Z; sk-xr6.33 was launched at 21:19Z the day before and was watched from its publish change on, which is the baseline rule working as built, not a scope slip.
