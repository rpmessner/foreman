---
id: fm-0v5.12
title: "The runner takes the global coordinator role and runs records PRs"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.11"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: 2026-12-27
close_reason: "Replaced by fm-2hj (owner approved 2026-12-28; instruction 29cf143af4d8). Never started."
---

## For you
The runner replaces the global coordinator: it forwards notices for repos it does not drive, handles records-only merges, tells the owner about covered repos, and opens records PRs at epic close.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first.

## Touches
global-coordinator role and global.md behaviour, Inbox message plus terminal line (decision 38), the records PR job (decision 24).

## Leaves alone
Repo coordinators.

## How to check
Acceptance 21: docket coordinator --json names the runner as global coordinator; a covered-repo notice reaches the owner as an Inbox message and a terminal line.

## Risk or cost
Medium.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md, decisions 24, 27, 38.

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
- 2026-12-20 user: From fm-0v5.6: the watcher writes watch lines and files disagreement bugs in every repo in watch mode it discovers. Decision 29 gives only skills a watch phase. Phase W is scoped to the skills checkout by the discovery root; before the runner discovers all repos here, restrict watch writes to repos in phase W.
