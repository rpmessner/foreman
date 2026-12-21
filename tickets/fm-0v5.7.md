---
id: fm-0v5.7
title: "Drive: the happy path with nothing visible"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.6","sk-xr6.16"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: 2026-12-21
close_reason: "PR 13 merged as 932d5e4 at approved head 866ec7c; mix precommit passed at that head; scratch release drove smoke-1.7 select to end. Live rollout stays with fm-0v5.11; holds, questions, recovery, design and try-it stay with fm-0v5.8 to fm-0v5.10."
stage: "end"
---

## For you
The runner runs a build with no visible change from select to end, starting fresh agents for the brief, the review, the PR text and the close-out evidence, and taking every mechanical step itself.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first.

## Touches
Rows 1-3, 13, 18-21, 24-33: briefer, launch with the 60-second start check, builder, reviewer verdict (stale and malformed handling), fix rounds and stuckReview, writer, publish, awaiting Approve, the guarded merge, close-out evidence and follow-up; packets and result files.

## Leaves alone
Design and try-it paths; questions; holds (their own tickets).

## How to check
Acceptance 15 and 16 in the scratch repo: a build runs select to end with no coordinator; every stage-log line names the runner; agent lines match worker files; reviewer runs on pi at high reasoning with tokens recorded. Driving real skills waits for the skills-to-drive ticket.

## Risk or cost
Large.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md, decisions 1, 2, 5, 10, 17, 18, 21, 24.

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
