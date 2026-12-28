---
id: fm-0v5.36
title: "Runner regates a stale approval and merges"
type: feature
status: closed
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.35"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-26
closed: 2026-12-26
close_reason: "Merged as PR 43. mix precommit passed in the publish gate on the merged pin bump (350 tests). Runner tests cover: stale refusal regates once then merges; failed regate returns to review; second stale refusal holds; other refusals hold; watch replays. Not verified: a real stale approval in a live driven project."
stage: "end"
---

## For you
When main moves after you approve a pull request, the runner reruns the checks and merges it, instead of holding the build for a coordinator.

## Why now
In the first live drive of skills (2026-12-25) the runner held sk-cmw and sk-gmv.5 as missing-rule because `closeout.py approved` refused them ("missing gates" and "gates ran against another base"). Skills has now added the rows for this (sk-xr6.106, PR 381); the runner does not use them yet. A second live drive would stall the same way.

## Touches
- How the runner handles an approval that `closeout.py approved` refuses for stale or missing gates: it runs `closeout.py regate` once, then merges if the checks pass or sends the build back to review if they fail.
- The watcher's replay of that step from a build's records.

## Leaves alone
- Approval itself: the approved head must still be the current head, and a regate never changes it.
- Every other refusal from `closeout.py approved`, which still holds the build.
- The regate after a failed merge, which already works.

## How to check
In a scratch repo with an approved build whose gates ran against an older base: the runner regates once and merges. With a failing check: it goes back to review and does not merge. With any other refusal: it holds as today, with no regate.

## Risk or cost
The runner merges after rerunning checks without asking again. The approval still names the exact head it merges.

## Visual change
No

## Details
Skills `factory/factory.yaml` rows 27a and 27b: event `approval_gates_stale` from `awaiting_approve`, guards `approve_names_current_head` plus `regate_passes` (to `merging`: `approved`, `run_guarded_merge`) or `regate_fails` (to `reviewing`: `log_review`, `start_reviewer`). "Run closeout.py regate once per approval_gates_stale event, before choosing a row."

Refusal texts in skills `closeout.py`: "missing gates; run … --gate" and "gates ran against another base; run … for the current base".

Needs the pin bump in fm-0v5.35 first. Found from fm-0v5.11.
