---
id: fm-0v5.27
title: "Watcher files a false bug when the live factory table is unreadable"
type: bug
status: closed
priority: 2
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-23
closed: 2026-12-23
close_reason: "PR 31 merged: the watcher waits (one notice, cursor kept) when the live factory file is unreadable and compares the same moves once it is readable; mix precommit ok. Serial suite not run."
stage: "end"
---

## For you
If the watcher cannot read the live skills factory table at all, it skips the comparison instead of filing a false disagreement bug.

## How to check
mix precommit passes. Runner test in a scratch repo: with the live `factory/factory.yaml` missing or unreadable, a normal start to select to prepare writes no watch line and files no bug, and one notice says the live table could not be read; when the file is readable again and equal to the compiled digest, later changes are compared as before. The existing stale-digest and matching-digest tests stay green. Drive mode still selects no new build while the table is unreadable.

## Visual change
No

## Details
Review finding on fm-0v5.25 (PR 29): `Watch.compare/7` passes `status == :matches` to replay, so `Digest.live_status/1` returning `:unavailable` is replayed with the digest guard false and a start to select move is recorded and filed as a disagreement. Same false-bug shape as the stale case. Touches `lib/foreman/runner/watch.ex`, `digest.ex` (the notice) and tests only.
