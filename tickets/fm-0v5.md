---
id: fm-0v5
title: "Factory runner (phase 2)"
type: epic
status: open
priority: 0
parent: null
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: null
close_reason: null
---

## For you
A deterministic runner in Elixir drives every build from Go to close-out on the shared factory, taking each mechanical step itself and starting a fresh agent for each judgment or writing job. The owner keeps Go, the design pick and Approve.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first. Phase 2 of the factory (skills epic sk-xr6).

## Touches
This repo: a fresh Mix project on top of the old main (the legacy branch keeps the old code), its gate, and its pull requests. Script additions live in skills under sk-xr6.

## Leaves alone
Docket, Herdr, the ticket format, the dispatch scripts as the implementation of each step.

## How to check
Spec acceptance checks 1 to 23: done when skills, docket and dotfiles each had a runner build from select to end and the last 5 had no missing-rule hold.

## Risk or cost
Large.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md. Ticket breakdown: docs/specs/factory-runner.tickets.md in skills.

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
- 2026-12-22 user: Coordinator t5cj, 2026-12-22: before any repo is set to drive, sk-xr6.79 must land. The runner's owner-resume guard (fm-0v5.20, row 40) trusts '[instruction …]' notes in the ticket body, and skills confirmed nothing checks who wrote one: docket records every note's author as 'user' and no hook refuses an instruction note from a build session. A build could write itself a resume or an outcome line. Also open in skills: sk-xr6.76 (resume done-before-release cannot be replayed), sk-xr6.80 (JSON read so Foreman drops its copy of the note pattern), sk-xr6.65 (typed abandonment record).
