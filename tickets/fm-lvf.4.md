---
id: fm-lvf.4
title: "foreman tally reads build records itself"
type: task
status: closed
priority: 2
parent: fm-lvf
blocked_by: ["fm-0v5.11","fm-0v5.13"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-26
closed: 2026-12-27
close_reason: "Replaced by fm-2hj (owner approved 2026-12-28 04:02 UTC; instruction 29cf143af4d8): the new runner calls no dispatch script, so there is nothing to follow. Never started; no code."
---

## For you
`foreman tally` reads the build records itself instead of asking the dispatch script, so the tally and the runner that writes its lines live in one repo.

## Why now
You allowed the read-only pieces to move into foreman (sk-q-a64a6cf1c1e68bb4), and skills sk-hcd row 5 schedules this one after skills is settled on the runner.

## Touches
`lib/foreman/tally.ex` and `lib/foreman/runner/commands.ex` (the `loop_record.py tally --json` call at :81): a reader for stage progress, watch lines and the phase W measures in foreman; the fixture copy `test/fixtures/runner/tally/loop_record.py`, which goes.

## Leaves alone
`loop_record.py`'s writing of stage and runner lines, which stays in skills; the output of `foreman tally`.

## How to check
`mix precommit` passes. On the fixtures in `test/fixtures/runner/tally/` and on the live skills checkout, `foreman tally <repo>` prints the same numbers before and after. `rg -n "loop_record.py tally" lib` finds nothing.

## Risk or cost
Low: read-only. The risk is a number that differs from the script's; the before and after comparison covers it.

## Visual change
No

## Details
Blocked by fm-0v5.11: the tally is the measure that ticket closes on and must not change mid-count. Skills removes the `tally` subcommand after this merges.

## Notes
- 2026-12-26 docket: Backlog: Created without an approved epic
- 2026-12-26 docket: Backlog: Deferred by request
