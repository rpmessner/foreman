---
id: fm-0v5.15
title: "Read the phase W numbers from skills' tally instead of foreman's copy"
type: task
status: closed
priority: 1
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-20
closed: 2026-12-21
close_reason: "PR 18 merged; mix precommit passed on the merged tree before publish; release output byte-identical to the fm-0v5.6 report against the real skills script"
stage: "end"
---

## For you
foreman tally reports the phase W bar from one source, skills' own tally script, so the two cannot drift.

## Why now
Skills merged sk-xr6.37 (PR 283): loop_record.py tally --json now gives phase_w.followed_builds, agreed_streak, bar_met, last5.reviews and last5.events. fm-0v5.6 computed these here only because the script lacked them.

## Touches
lib/foreman/tally.ex and its tests: read the phase_w object from tally --json (absent means zero) and drop the local rollups for followed builds, the streak, review timing and event counts. The inferred-input line stays computed here until skills reports it.

## Leaves alone
The watcher, the watch line shape, what counts toward the bar.

## How to check
mix precommit passes; the built release's foreman tally on a scratch repo with fixture loops prints the same bar as before, with the numbers taken from the script's JSON; with no watch lines it prints zeros and bar not met.

## Risk or cost
Small.

## Visual change
No
