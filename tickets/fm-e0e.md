---
id: fm-e0e
title: "Foreman can be left unattended: dead agents, stalled commands, worktree cleanup"
type: feature
status: closed
priority: 2
parent: null
blocked_by: []
related: ["fm-2hj"]
supersedes: []
discovered_from: null
labels: []
created: 2026-12-28
closed: 2026-12-28
close_reason: "Merged as PR 55 after the owner's Approve; full checks on 41fe0ed passed (mix precommit, 200 tests, 0 failures). The ticket's check was run by the build from the built release against a stand-in docket with real Herdr: a closed agent terminal failed its run with a plain reason, a hung gh was reported within its limit, a merged run's worktree was removed and a stopped run's kept. README updated in the same change. Not tried: a real Herdr daemon restart."
---

## For you
Foreman can be left running without someone watching it. Today a run whose agent dies, or whose `git`, `gh` or `hc` call hangs, waits for ever and keeps its build slot until you press Stop in docket.

## Why now
fm-2hj's ten slices are merged and `foreman run` exists. Its README says "Run it where you can see and respond to problems." These are the gaps behind that sentence, found in the reviews of slices 8 to 10.

## Touches
- foreman: notice when a run's agent terminal has ended without `foreman done`, and end the run as failed with the reason on docket.
- foreman: a time limit on each `git`, `gh` and `hc` call, with the run told or failed when one is exceeded. Never a second merge call.
- foreman: remove a run's worktree and local branch after its pull request merged; keep them after stopped or failed.

## Leaves alone
Docket, the factory, the wire format, and the rule that foreman merges only the commit you approved.

## How to check
With foreman running against a stand-in for docket: close an agent's terminal by hand and see the run finish as failed with a plain reason. Make a stand-in `gh` hang and see foreman report it within the limit and stay responsive. Merge a run and see its worktree gone; stop a run and see its worktree kept.

## Risk or cost
Low to medium. Ending a run because its terminal looks dead must not fire on a terminal that is only slow or briefly unreachable.

## Visual change
No

## Details
From builds/fm-2hj/review-r8.md, review-r9.md and review-r10.md. The base branch is fixed as `main`; a setting for it can ride along if cheap.

## Notes
- 2026-12-28 docket: Backlog: Created without an approved epic
- 2026-12-28 user: Started: build fm-e0e-unattended (t10d9, Pi on Sol), branch feat/fm-e0e-unattended, grant 282827.
- 2026-12-28 user: Published as PR 55 (build commits c0cfc66 and c8e1ac6, Pi on Sol). Review sent back two things, both fixed (missing timeout program misreported; repeated lookup line). Open question for later: a real Herdr daemon restart answering not_found would fail live runs; not tried.
