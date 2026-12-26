---
id: fm-0v5.35
title: "Bump the blueprint pin for the stale-approval rows"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-26
closed: 2026-12-26
close_reason: "PR 41 merged at 95dfd9f (main 2b212b9): pin 545626f/efcb5f77, two approval_gates_stale rows generated, model event added, mix precommit passed (342 tests, model check clean). Skills has since moved to 06ffe736; fm-0v5.37 carries that pin and the watcher restart."
stage: "end"
---

## For you
The runner's table matches the skills blueprint again, so the skills watcher resumes comparing builds. Since skills added rows for a stale approval, the watcher skips every comparison.

## Why now
Skills PR 381 (sk-xr6.106, merge 545626f) changed `factory/factory.yaml`: rows 27a and 27b add the event `approval_gates_stale` from awaiting_approve, which regates and then merges (regate passes) or goes back to review (regate fails). The live table now hashes to efcb5f77…, the compiled digest is b8c9feec…. While they differ the runner compares nothing and would start no new builds. This ticket only moves the pin; the runner does not raise the new event until fm-0v5.36, so a stale approval still holds as a missing rule, as today.

## Touches
factory.pin (new skills commit and digest); the regenerated lib/foreman/build_machine.ex; docs/machines/build_machine.md if the generator changes it; tests that name the pinned digest.

## Leaves alone
The runner's code (the new event is raised in fm-0v5.36); watch and tally; skills' scripts.

## How to check
mix precommit passes: the generator check is clean against the new pin with no drift warning, and the compiled digest equals the SHA-256 of the live `factory/factory.yaml` in skills. `git diff` of the generated machine shows only the two new rows and the new event. After the release is rebuilt and the watcher restarted, it prints no "factory digest changed" line.

## Risk or cost
Low: a pin and generated lines. Until fm-0v5.36 the new rows are never taken.

## Visual change
No

## Notes
- 2026-12-26 user: Build found two more files the pin needs: model/Runner.tla must name the new event (its kind and its passes/fails payloads) or the model check refuses the table, and lib/foreman/build_model_check.ex gives TLC a larger thread stack, because one more row overflowed the default.
