---
id: fm-0v5.10
title: "Drive: design rounds and try-it"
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
close_reason: "PR 27 merged: pictured design question, design-round retirement, pick to real brief, and PR writer after a current try-it are wired; rules 5 and 6 covered by scratch-repo runner tests (288 tests, mix precommit ok). Not yet exercised with a real writer model, owner pick or image push."
stage: "end"
---

## For you
A visible change is designed and picked before build and tried at the current head before publish, with the presenter putting images and previews in front of the owner.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first.

## Touches
Rows 4-12, 17, 22, 23; presenter for design images and try-it preview and recording; writer for the pictured design question.

## Leaves alone
The docket design question format.

## How to check
Rules 5 and 6 in scratch-repo tests: a visible build reaches build only after a pick, and publish only after a try-it at the current head.

## Risk or cost
Medium.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md, decision 20 rows and rules 5-6.

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
