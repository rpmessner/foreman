---
id: fm-0v5.11
title: "Skills moves to drive"
type: task
status: open
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.10","fm-0v5.8","fm-0v5.9"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: null
close_reason: null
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
