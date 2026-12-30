---
id: fm-0v5.13
title: "docket and dotfiles move to drive"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.12"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: 2026-12-27
close_reason: "Replaced by fm-2hj (owner approved 2026-12-28; instruction 29cf143af4d8). Never started."
---

## For you
docket and dotfiles builds are run by the runner, with each repo's differences honoured; phase 2 is done.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first.

## Touches
Each repo's house.yaml notes become declared rules or agent-stage notes (decision 28), their mode-key PRs, one runner build each including docket's Mac check at the exact head on work_mac.

## Leaves alone
form-engine (parked; its own ticket when it returns).

## How to check
Acceptance 22 and 23: each repo has a runner build select to end; the last 5 runner builds across skills, docket and dotfiles have no missing-rule hold.

## Risk or cost
Medium.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md, decisions 28, 30, 36.

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
