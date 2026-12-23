---
id: fm-0v5.25
title: "Stale pin makes the watcher file false disagreement bugs"
type: bug
status: closed
priority: 0
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-23
closed: 2026-12-23
close_reason: "PR 29 merged: a watcher with a stale table skips comparisons with one notice, no watch line and no bug; generator check warns on live drift; mix precommit ok, 311 tests serial. Built release discovery with a stale table not exercised in scratch (guard refusal, waived)."
stage: "end"
---

## For you
When skills changes its factory table and foreman's pin is behind, the watcher says so once and stops comparing, instead of filing a false disagreement bug in skills for every new build.

## Why now
On 2026-12-23 a watcher built from a pin one change behind filed two false bugs in skills (sk-7r6, sk-s68) within ten minutes: its Go guard includes "compiled digest matches", so every start to select and select to prepare replayed as no next stage. Skills PR 342 (sk-xr6.65) is about to change the table again, so any running watcher would repeat this the moment it merges. fm-0v5.11's Phase W count needs a watcher that can stay up across skills merges.

## Touches
lib/foreman/runner/replay.ex and the watch path in lib/foreman/runner/repo.ex: when the compiled digest differs from the live factory/factory.yaml, a watched stage change is recorded as not comparable (no agree or disagree, no bug filed) and one notice line is printed; lib/foreman/tally.ex so such lines neither count toward the bar nor reset the streak, and the report shows how many there were; `mix foreman.factory.generate --check` prints a warning when the live table in the skills checkout differs from the pin (the check still passes for the pinned commit); tests; README.

## Leaves alone
Drive mode's rule (no new builds while the digest differs); the pin and the generated table; how a real disagreement is recorded and filed; skills' scripts.

## How to check
mix precommit passes. Runner test in a scratch repo: with a live table that differs from the compiled digest, a normal start to select to prepare writes a not-comparable watch line, files no bug, and prints the notice once; with matching digests the same moves agree; a real disagreement with matching digests still files a bug. Tally test: not-comparable lines do not count toward 10, do not break the last-5 streak, and appear as their own count. The generator check prints the warning when the scratch skills checkout's live file differs from the pin.

## Risk or cost
Low. The danger is hiding real disagreements: only a digest mismatch may make a line not comparable, and the tally must show the count so a long stale period is visible.

## Visual change
No

## Details
Found by the watcher start on 2026-12-23 (terminal t7b0, stopped the same hour). The fm-0v5.24 report's follow-up section describes the generator-check gap. A build watched partly while stale should not count as followed from select to end.
