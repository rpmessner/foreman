---
id: fm-0v5.9
title: "Drive: holds, recovery and owner instructions"
type: task
status: open
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.7"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: null
close_reason: null
stage: "review"
---

## For you
Anything the runner has no rule for holds that one build, shows in docket and starts a recovery agent; owner holds, abandon and owner instructions are handled.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first.

## Touches
Rows 34-39, hold causes (missing-rule, timeout, result-unknown, agent-failed, launch-failed, install-failed, usage-limit, rebuild, owner), recovery outcomes, pending_instructions.

## Leaves alone
Fallback policy itself (the recovery agent may run launch.py fallback).

## How to check
Acceptance 18: a pull request closed without merge holds with cause missing-rule, docket shows it, a recovery agent starts with the build record, and a resume continues on a blueprint edge. A held build takes no step but recovery, release or abandon.

## Risk or cost
Medium.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md, decisions 2, 22, 25.

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
