---
id: fm-0v5.11
title: "Skills moves to drive"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.10","fm-0v5.8","fm-0v5.9"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: 2026-12-27
close_reason: "Replaced by fm-2hj (owner approved 2026-12-28; instruction 29cf143af4d8). Not completed: the first drive of skills ran and was rolled back; the acceptance of 5 runner skills builds from select to end was never met and the second drive never started."
stage: "end"
---

## For you
Skills builds are run by the runner instead of a coordinator, once phase W's bar is met.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first.

## Touches
The x-house.runner: drive PR in skills (owner Approves), five runner skills builds.

## Leaves alone
Other repos.

## How to check
Acceptance 20: foreman tally shows 5 runner skills builds from select to end with no missing-rule hold.

## Risk or cost
Medium: first live driving.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md, decisions 29, 35. Starts only after the phase W bar (10 followed, last 5 agreed).

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
- 2026-12-20 user: Owner answer fm-q-24833b1ee06942d2 (2026-12-20): whether agreements on inferred inputs count toward the phase W bar is decided after the first real numbers from watching skills. Re-ask with the tally's inferred-input line once builds have been followed.
- 2026-12-20 user: Before drive is enabled on skills: skills ticket sk-xr6.40 (gates outlive an outer cancel) must be merged. The runner treats an outer timeout of closeout.py as result-unknown and does not replay, but a surviving gate process could still be running. Found by the fm-0v5.7 build; filed by the skills coordinator 2026-12-20, waiting on the owner's Go there.
- 2026-12-24 user: Owner answer fm-q-8af9bc5f1b3dc413 (2026-12-24): inferred agreements count; the bar is met (tally: 18 of 10 followed, last 5 agreed, 5 of 45 changes inferred), start this ticket. Found before starting: lib has no reader for house.yaml differences, so decision 28 (stage notes into agent packets; a note on a stage no agent works blocks driving) is not implemented; skills has three notes, all on stage build. Driving also needs no live skills coordinator (decision 26).
- 2026-12-25 user: First live drive 2026-12-25 12:45-EST: owner ended the skills coordinator (step fm-s-c334e0c88da301fb); the runner (t80q) took over within a minute and held sk-cmw and sk-gmv.5 (missing-rule: closeout.py approved refused and asked for regate) and sk-gmv.4 (agent-failed: builder ended without a report). All three recovery agents (t82c, t82d, t82f) stopped with 'Codex error: The usage limit has been reached'; launched as pi openai-codex/gpt-6.3-astra though the recovery worker file names anthropic/claude-opus-5-5. Owner answer fm-q-91b0177d7740121f: go back; he runs coordinator-start ~/dev/utils/skills. Open before a second try: worker models must be usable; the approved-then-regate refusal has no factory row.
