---
id: fm-lvf.3
title: "Runner follows the docket records plan, with one pin bump for the protected paths"
type: task
status: closed
priority: 2
parent: fm-lvf
blocked_by: ["docket-q9m.6","fm-0v5.11","fm-0v5.13"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-26
closed: 2026-12-27
close_reason: "Replaced by fm-2hj (owner approved 2026-12-28 04:02 UTC; instruction 29cf143af4d8): the new runner calls no dispatch script, so there is nothing to follow. Never started; no code."
---

## For you
The runner publishes a build's records through the new docket records plan, and its table pin follows the protected paths that move with it.

## Why now
Docket is taking over the decision of which files are records and what a records tree holds (skills sk-hcd, row 4); the push and the pull request stay in skills. `closeout.py` and `loop_record.py` are protected paths in the factory table, so their new homes change the table and the runner's pin.

## Touches
`lib/foreman/runner/drive.ex` (the `closeout.py records` call at :1128) if its command line changes; `factory.pin` and the regenerated `lib/foreman/build_machine.ex` for the protected-path change, batched into one pin bump; the test stub and command strings in the tests.

## Leaves alone
`closeout.py publish`, `approved`, `regate`, `install` and `retire`, which the runner keeps calling in skills; the gate runner.

## How to check
`mix precommit` passes with the generator check clean against the new pin. In a scratch driven project a finished build's records reach the work branch as today. After the release is rebuilt and the watcher restarted it prints no "factory digest changed" line.

## Risk or cost
Medium: each change to the protected paths stops the watcher comparing until the pin moves; batching keeps that to one stop.

## Visual change
No

## Details
Blocked by fm-0v5.11 and by docket's ticket for `docket records plan` (after docket-p9m.12 and docket-ivk). If the skills switch keeps `closeout.py records` with the same output, this ticket is only the pin bump.

## Notes
- 2026-12-26 docket: Backlog: Created without an approved epic
- 2026-12-26 docket: Backlog: Deferred by request
