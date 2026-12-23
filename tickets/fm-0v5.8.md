---
id: fm-0v5.8
title: "Drive: build questions through the answerer"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.7"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: 2026-12-23
close_reason: "PR 15 (question intake and answerer) and PR 26 (a154116c8c94da98bea0285d4307d7e7fd652c35, answer relay) merged; mix precommit passed on the published tree; rows 14-16 run from the table; not yet exercised with a real answerer model or a live build"
stage: "end"
---

## For you
A build question goes to a fresh answerer that answers only when the brief, spec or records settle it, citing which, and otherwise files a docket question whose answer the runner relays.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first.

## Touches
Rows 14-16, the answerer packet and result.

## Leaves alone
Questions to the owner outside builds.

## How to check
Acceptance 17: a question the brief settles gets an answer citing the brief; one it does not becomes a docket question and the owner's answer reaches the build.

## Risk or cost
Small.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md, decision 4.

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
