---
id: fm-lvf.1
title: "Runner uses docket's instruction command in place of instruct.py"
type: task
status: closed
priority: 2
parent: fm-lvf
blocked_by: ["docket-q9m.2","fm-0v5.11","fm-0v5.13"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-26
closed: 2026-12-27
close_reason: "Replaced by fm-2hj (owner approved 2026-12-28 04:02 UTC; instruction 29cf143af4d8): the new runner calls no dispatch script, so there is nothing to follow. Never started; no code."
---

## For you
The runner reads and records instructions through docket's own instruction command instead of the dispatch script `instruct.py`.

## Why now
Docket is taking over ordinary instructions (skills sk-hcd, row 1; first in the order you set in sk-q-900b8a85d5d85961). The runner calls `instruct.py` by path and would break when the script goes.

## Touches
`lib/foreman/runner/repo_facts.ex` (the `instruct.py status --json` read at :268 and the note wire format parsed at :12), `lib/foreman/runner/hold.ex` (calls at :452 and :609, the timeout key at :604, and the recovery packet text at :859 that tells an agent which command to run), the test stub `test/fixtures/runner/dispatch.py` and the command strings in `test/foreman/runner_test.exs`.

## Leaves alone
How the runner decides what an instruction means; the Herdr lookup, which stays in skills; `file-design-question.py`, which stays in skills.

## How to check
`mix precommit` passes. `rg -n "instruct.py" lib` finds nothing. In a scratch driven project, a stop instruction on a live build is seen once, recorded once and reaches recovery, as the existing runner tests assert, with the docket command in the call log.

## Risk or cost
Medium: the runner parses the instruction note format directly today. If docket's JSON differs from the script's, instructions could be missed or recorded twice; the existing tests for both cases must stay green.

## Visual change
No

## Details
Blocked by fm-0v5.11 and by docket's ticket for ordinary instructions as a docket instruction kind. Skills deletes its forwarding script only after this merges.

## Notes
- 2026-12-26 docket: Backlog: Created without an approved epic
- 2026-12-26 docket: Backlog: Deferred by request
- 2026-12-26 user: Owner-chat: fm-0v5.13 is now a direct blocker here. The first attempt to add it failed on a lock and was retried after instruction fe4be58f03b2 went out. Nothing to add.
