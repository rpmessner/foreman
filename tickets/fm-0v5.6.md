---
id: fm-0v5.6
title: "Phase W: watch skills builds"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.5","sk-xr6.13","sk-xr6.15"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: 2026-12-20
close_reason: "Merged in PR 11 (75905fc). mix precommit on main: 110 tests, 0 failures, model check holds. Watcher and foreman tally checked on scratch repos with the built release; starting it on skills is a separate step."
stage: "end"
---

## For you
The runner follows every skills build a coordinator runs and writes, for each stage change, what its table would have done; disagreements become tickets; foreman tally reports the bar.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first.

## Touches
watch lines through loop_record.py runner, agreement judged on the table, a disagreement filed as a skills bug from a fixed template, foreman tally.

## Leaves alone
Any claimed step: the runner only reads here.

## How to check
Acceptance 11 to 14: every coordinator stage change has a watch line; tally reports 10 followed builds with the last 5 agreed; a seeded disagreement writes agree false, files a ticket and resets the count.

## Risk or cost
Small.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md, decisions 23, 29.

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
