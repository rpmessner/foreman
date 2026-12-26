---
id: fm-0v5.31
title: "Runner leaves projects with changed stages to the coordinator"
type: feature
status: closed
priority: 2
parent: fm-0v5
blocked_by: ["docket-n0r.2"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-25
closed: 2026-12-25
close_reason: "PR 39 merged; six new runner tests pass and mix precommit passed in the publish gate; against the installed docket, skills reads as unchanged and foreman as no answer"
stage: "end"
---

## For you
The runner leaves a project alone when you have changed its stages, and the coordinator runs those builds instead.

## Why now
The runner can't read settings yet, so it would run stages you turned off.

## Touches
- How the runner decides which projects it may handle

## Leaves alone
- Projects whose stages match their template
- Everything else the runner does

## How to check
Change a scratch project's stages: the runner skips it and says why. Change them back: it picks it up again.

## Risk or cost
Fewer builds run through the runner until it can read settings itself.

## Visual change
No

## Details
Decision 47.

Consumes: docket's answer on whether a project's stages differ from its template.

- [ ] When docket can't answer, the runner leaves the project alone
- [ ] A build already running under the runner finishes under the rules it started with

Spec: docket `docs/specs/project-settings.md`. Design pack: docket `docs/specs/project-settings.design.md`. Both approved in docket-q-b9f60f3566fe6a31; this breakdown in docket-q-8d5e012a7f6c8fcb.

## Notes
- 2026-12-25 docket: Backlog: Deferred by request
- 2026-12-25 user: Owner answer fm-q-679000ff65b758eb (2026-12-25): wait; the owner will give docket-n0r.2 Go in docket, and this starts when it merges. Docket coordinator t805 will message the foreman coordinator at merge.
