---
id: fm-0v5.29
title: "Bump the blueprint pin for the Claude Code harness entries"
type: task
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
close_reason: "Merged PR 33 at 3edc652: pin 4b67e32, digest 1b6295ee equal to the live skills factory.yaml; generate --check clean with no drift warning; regenerated machine differs only in pin and digest; mix precommit passed at publish. Serial suite not run."
stage: "end"
---

## For you
The runner's table matches the skills blueprint again, so the skills watcher resumes comparing builds. Since skills merged its Claude Code harness change, the watcher has been skipping every comparison, and the count toward fm-0v5.11 is paused.

## Why now
Skills PR 350 (sk-xr6.92, merge 4b67e32) changed `factory/factory.yaml`: `x-house.models.fallback` gains `claude:claude-haiku-5-5` and `claude:claude-sonnet-5-5` after the Pi entries, and runner harness type `claude` is valid. No transition, guard or effect changed. The live table now hashes to 1b6295ee…, the compiled digest is 7aac0ec7…. The watcher printed "factory digest changed … watch comparisons skipped while different" and waits for a release built on the new pin.

## Touches
factory.pin (new skills commit and digest); the regenerated lib/foreman/build_machine.ex and docs/machines/build_machine.md if the generator changes them; lib/foreman/factory_generator.ex or its checks only if they refuse harness `claude`; tests that name the pinned digest.

## Leaves alone
Every transition row, guard and effect; the runner's worker launch (it passes the harness and model that `launch.py` reports); watch and tally; skills' scripts; fm-0v5.23.

## How to check
mix precommit passes: the generator check is clean against the new pin with no drift warning, and the compiled digest equals the SHA-256 of the live `factory/factory.yaml` in skills. `git diff` of the generated machine shows no transition change. After the release is rebuilt and the watcher restarted, it prints no "factory digest changed" line and compares the next skills move.

## Risk or cost
Low. Data-only change in the model list. If the generator or the model refuses the new harness name, that is fixed here by accepting what the table declares, not by special-casing.

## Visual change
No

## Details
Blueprint diff: `git diff a9b4954..4b67e32 -- factory/factory.yaml` in the skills checkout (4 added lines). Earlier pin bumps for the pattern: fm-0v5.24 (PR 28). Skills PR 342 (sk-xr6.65) is still open and will change the abandon row; that is a separate bump with guard wiring. If skills main has moved again when the build starts, pin the newest commit whose runner rows are fully tabled and report what else changed.
