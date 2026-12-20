---
id: fm-0v5.3
title: "Model-check the generated runner table"
type: task
status: open
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.2"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: null
close_reason: null
stage: "correct"
---

## For you
TLC checks the generated table against the six rules in the owner's words, and each rule has a mutant that is caught.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first.

## Touches
A TLC model generated from the table, six mutants, the gate step; rerun of skills' verify-merge-approval against the runner.

## Leaves alone
The table itself.

## How to check
Acceptance 3: rules 1 to 6 hold; each mutant (no Approve guard, visible skipping design, visible skipping try-it, head change kept, report straight to publish, select without Go) is caught; verify-merge-approval passes.

## Risk or cost
Medium.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md, decisions 15, 20; pack State section.

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
