---
id: fm-0v5.5
title: "Rebuild from records, the per-repo machine and the waits"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.2","fm-0v5.4"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: 2026-12-20
close_reason: "Merged in PR 8. mix precommit on main after merge passes (81 tests, 0 failures). Scratch-repo tests show acceptance 5, 8, 9, 10 and 19: restart rebuilds both builds with no repeated effect or stage-log line; park/unpark, the mode key and a live coordinator take effect within one poll; the digest stop prints one line and selects nothing new. Durable holds, hc events and real effects remain with fm-0v5.7 to fm-0v5.10."
stage: "end"
---

## For you
On start the runner rebuilds every build from the records; each repo is watching, driving or paused, read again before each claimed step; polling and message wakes drive reads.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first.

## Touches
Rebuild (rebuild hold on disagreeing records), per-repo machine (mode key x-house.runner, docket park, a live coordinator moves the repo to watching), 60-second polling plus message wakes, the digest stop of decision 34, the terminal line shape.

## Leaves alone
Docket and Herdr.

## How to check
Acceptance 5, 8, 9, 10, 19 in the scratch repo: restart resumes both builds with no duplicate agent or line; park stops claimed steps within a poll and unpark resumes; a live factory edit prints one line, the in-flight build finishes and the ready one is not selected; the mode key switches watch and drive by the next poll; coordinator-start moves the repo to watching.

## Risk or cost
Medium.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md, decisions 8, 9, 16, 26, 34, 35.

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
