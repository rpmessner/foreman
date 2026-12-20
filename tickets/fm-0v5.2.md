---
id: fm-0v5.2
title: "Generate the runner machine from the blueprint"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.1","sk-xr6.14"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: 2026-12-20
close_reason: "Merged in PR 7 (merge 7836fb9). mix precommit on main after merge: factory check 0 errors, generated table and docs match the pin, 68 tests, 0 failures. Digest equals the pinned blueprint; pinned checker names removed edge, cross-stage row and unstaged state; removing a row fails Fsm coverage."
stage: "end"
---

## For you
A mix task generates the Elixir table from the pinned skills commit's x-runner rows, carrying the blueprint digest; the gate regenerates it and fails on any difference.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first.

## Touches
The generator mix task, the skills pin, the committed golden matrix and Mermaid, the gate step that runs skills' check_factory.py on the pinned factory.

## Leaves alone
skills factory.yaml (only read at the pin).

## How to check
Acceptance 1 and 2: digest equals the pinned blueprint; removing an edge, adding a cross-stage row with no edge or a state with no stage fails with a named message; regenerating changes nothing; removing a row fails the Fsm coverage check.

## Risk or cost
Medium.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md, decisions 12, 14. Interfaces: consumes x-runner rows (skills).

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
