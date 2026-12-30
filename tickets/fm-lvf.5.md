---
id: fm-lvf.5
title: "A foreman command checks agent result files"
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
Foreman has its own command for checking an agent's result file, so the runner no longer calls the dispatch script `validate_result.py`.

## Why now
You allowed the read-only pieces to move into foreman (sk-q-a64a6cf1c1e68bb4), and skills sk-hcd row 5 splits this one out because skills worker files also tell agents to run the script.

## Touches
A `foreman` command that checks a result file the way `validate_result.py` does; the runner's four calls (`drive.ex:467`, `hold.ex:168`, `question.ex:94`, `question.ex:294`) and the comment at `packet.ex:73`.

## Leaves alone
The copy of `validate_result.py` in skills, which stays while coordinator-run repos use the workers; the skills worker files, which skills switches in its own ticket.

## How to check
`mix precommit` passes. For each case in skills `test_validate_result.py`, the foreman command gives the same accept or refuse answer. `rg -n "validate_result.py" lib` finds only comments or nothing.

## Risk or cost
Medium: two implementations exist until skills drops its copy, and they can drift. The shared cases are the guard.

## Visual change
No

## Details
Blocked by fm-0v5.11. Skills files the worker-file switch blocked by this ticket.

## Notes
- 2026-12-26 docket: Backlog: Created without an approved epic
- 2026-12-26 docket: Backlog: Deferred by request
