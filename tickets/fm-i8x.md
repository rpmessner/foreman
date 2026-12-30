---
id: fm-i8x
title: "Foreman's screen says which worker each agent is"
type: task
status: in_progress
priority: 2
parent: null
blocked_by: []
related: ["fm-2hj"]
supersedes: []
discovered_from: null
labels: []
created: 2026-12-29
closed: null
close_reason: null
---

## For you
When foreman starts agents, its screen names the worker each one is. In the first trial it printed the same line twice, once for the foreman agent and once for the builder: `fm-f9n: Agent started in t10g6.` and `fm-f9n: Agent started in t10g7.`

## Why now
It is the small, visible change the second foreman trial needs: the trial has to put a wording choice in front of you on a card.

## Touches
The agent-started line on the `foreman run` screen (`lib/foreman/run_console.ex` and where the runner reports a started agent), its tests, and the README if it quotes the line.

## Leaves alone
Every other screen line, the notices typed into agents' terminals, and the wire to docket.

## How to check
Run a ticket through foreman. The screen shows one started line per agent, and each names its worker in the wording you picked. `mix precommit` passes.

## Risk or cost
Small. One line of text and its tests.

## Visual change
Specified
> Use "Worker builder started in t10g7." No pictures or further wording questions needed.

## Notes
- 2026-12-29 docket: Backlog: Created without an approved epic
- 2026-12-29 user: Built under the second foreman trial (run-d1bb0f96, stopped as broken). The coordinator took PR 58 over by hand per owner instruction e275161547f6. Owner's wording, from fm-q-a1e819db4de34bed: 'Use "Worker builder started in t10g7." No pictures or further wording questions needed.' Docket still needs a Design approval on record, so one confirmation card fm-q-ec3075309f641d87 was filed with the build's before and after captures. Diff read by the coordinator at f89f779: no findings; the full checks run before the merge.
- 2026-12-29 user: [instruction 7d0f4a95d533] Remove the card fm-q-ec3075309f641d87 instead of waiting for the owner to answer it. They already gave the wording in fm-q-a1e819db4de34bed: "Use \"Worker builder started in t10g7.\" No pictures or further wording questions needed." So: change the ticket Visual change answer from Yes to Specified, quoting those exact words on lines starting with "> ", and remove the design label. Keep the rest of the ticket. Withdraw the card. Make the Design line in the PR 58 body match (Specified: the owner described the look). Check that docket then lets the owner approve PR 58; the only thing left for them is that Approve. If docket refuses, record the exact refusal here and tell owner-chat (t109n); do not file another card.
- 2026-12-29 user: [instruction 7d0f4a95d533 seen] Read 2026-12-29
- 2026-12-29 user: [instruction 7d0f4a95d533 acting] Editing ticket, card and PR body
- 2026-12-29 user: [instruction 7d0f4a95d533 done] Visual change set to Specified with the owner's quoted words; design label removed; card fm-q-ec3075309f641d87 withdrawn; PR 58 body now has 'Design: Specified: the owner described the look' and its Visual change line; docket pull check-body on that body at f89f779 returns complete with no gaps; docket pull show returns reason 'missing', i.e. only the owner's Approve. Not verified: pressing Approve itself
