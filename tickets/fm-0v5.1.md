---
id: fm-0v5.1
title: "Runner skeleton on the old main, with the hc probes"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: 2026-12-19
close_reason: "Merged PR 3 at 274f2d3: fresh Mix project (:foreman, release foreman) with Foreman.Fsm ported; mix precommit passes (40 tests) on the merged tree; the built release printed \"foreman 0.1.0 started\" in a Herdr terminal; hc send and hc events probes recorded in docs/probes.md (hc 0.1.23)."
stage: "end"
---

## For you
A pull request on top of main replaces the old code with a fresh Mix project at the repo root (OTP app :foreman, release foreman), ports Foreman.Fsm, and its release runs in a Herdr terminal.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first. First runner ticket; nothing blocks it.

## Touches
The repo root (old code removed by this PR; legacy branch keeps it), Foreman.Fsm port with its compile-time coverage check, mix precommit, a release start line, and two probes recorded in the repo: hc send delivers one line per message to the runner, and hc events filters to its children and ticket= labels.

## Leaves alone
The legacy branch; ~/.config/foreman.

## How to check
mix precommit passes; the release (not the checkout) runs in a Herdr terminal and prints its start line; the probe results are written down with the hc version.

## Risk or cost
Medium.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md, decisions 11, 12, 32; verification plan (first runner ticket probes). Only Foreman.Fsm and small helpers may be ported (sk-q-6ecfcbdaf8207800).

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
