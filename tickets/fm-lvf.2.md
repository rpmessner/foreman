---
id: fm-lvf.2
title: "Runner reads the Go queue from docket in place of go-state.py"
type: task
status: closed
priority: 2
parent: fm-lvf
blocked_by: ["docket-q9m.3","docket-q9m.4","fm-0v5.11","fm-0v5.13"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-26
closed: 2026-12-27
close_reason: "Replaced by fm-2hj (owner approved 2026-12-28 04:02 UTC; instruction 29cf143af4d8): the new runner calls no dispatch script, so there is nothing to follow. Never started; no code."
---

## For you
The runner reads the Go queue's extra facts from docket instead of the dispatch script `go-state.py`.

## Why now
Docket is adding those facts to `docket ready --go --json` and `docket stalled` (skills sk-hcd, row 2). The runner calls `go-state.py` by path and would break when the script goes.

## Touches
`lib/foreman/runner/commands.ex` (the `go-state.py` call at :63, today classed as a command that may act though it only reads) and `lib/foreman/runner/repo_facts.ex` (the accepted-abandonment read at :229), the test stub `test/fixtures/runner/dispatch.py` and the command strings in `test/foreman/runner_test.exs`.

## Leaves alone
What the runner does with an abandonment or a pending instruction; `/tmp` pressure, which stays out of docket and is not read by the runner.

## How to check
`mix precommit` passes. `rg -n "go-state.py" lib` finds nothing. The existing runner tests for an owner abandonment and for more than one abandonment on a build pass with the docket command in the call log.

## Risk or cost
Low to medium: a read. If a field is missing the runner must treat it as unknown and hold, not as empty.

## Visual change
No

## Details
Blocked by fm-0v5.11 and by docket's tickets for the Go-queue fields on `docket ready --go --json` and stopped builds in `docket stalled` (both after docket-n0r.10).

## Notes
- 2026-12-26 docket: Backlog: Created without an approved epic
- 2026-12-26 docket: Backlog: Deferred by request
