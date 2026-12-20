---
id: fm-0v5.4
title: "Command runner: house hooks, hard timeouts, result unknown"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.1"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: 2026-12-19
close_reason: "Merged PR 4: Foreman.Command.run/2 runs the house hooks first and fails closed, kills the command group at a hard OS deadline, returns result unknown for a may-act command that timed out, and retries transient answers; mix precommit passes (53 tests) plus three extra suite runs; the real merge hook refused an unapproved gh pr merge with a stub docket and gh was never called."
stage: "end"
---

## For you
Every external command the runner runs passes the house pre-command hooks first and fails closed, has a hard OS timeout that kills its process group, and a command that may have acted then timed out is result unknown, never repeated.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first.

## Touches
The command module, stub dispatch scripts in a scratch repo and docket project for tests.

## Leaves alone
The hooks themselves (dotfiles).

## How to check
Acceptance 4, 6, 7: a merge with no Approve on the current head is refused by the hook and no gh pr merge runs; a hanging stub is killed and its build holds with cause timeout while another build moves; a publish stub that pushes then times out gives result unknown: check <PR> with no second push; a transient answer is retried.

## Risk or cost
Medium.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md, decisions 31, 32.

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
