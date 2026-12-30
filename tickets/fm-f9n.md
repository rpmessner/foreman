---
id: fm-f9n
title: "README says what a connected foreman is sent and how to limit it"
type: chore
status: closed
priority: 2
parent: null
blocked_by: []
related: ["fm-2hj"]
supersedes: []
discovered_from: null
labels: []
created: 2026-12-29
closed: 2026-12-29
close_reason: "PR https://github.com/rpmessner/foreman/pull/56 at 79efc09: README now says what a connected foreman is sent and how to limit it. mix precommit passed (200 tests, 0 failures). README-only, so no separate review."
---

## For you
The README tells you, before you start `foreman run`, that a connected foreman is sent every new build start in every project, and names what limits it: approvals, holds, pauses and the build limit. Today the README doesn't say this.

## How to check
Read the README's section on running foreman. It says in a few sentences that every new build start in every project goes to foreman while it is connected, that tickets with a build already running are skipped, and which four things limit what it is sent. `mix precommit` passes.

## Visual change
No

## Notes
- 2026-12-29 docket: Backlog: Created without an approved epic
