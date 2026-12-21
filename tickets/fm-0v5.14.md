---
id: fm-0v5.14
title: "Bump the blueprint pin for the narrowed recovery row"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-20
closed: 2026-12-20
close_reason: "PR 12 merged as 1556ac5 at approved head 0e2ed04. mix precommit on main: 112 tests, 0 failures, model check holds. Pin is skills e747149, digest 0b340d3d; only row 37 changed."
stage: "end"
---

## For you
The runner's table matches the blueprint again: recovery resumes only at the interrupted state, in the table itself and not just in the model.

## Why now
Skills merged sk-xr6.36 (PR 281): row 37 changed from guard return_to_or_edge and destination target to guard return_to_only and destination return_to. The live blueprint's digest now differs from the compiled one, so the runner would select nothing, and watch lines would carry an old digest. This must land before the watcher is started on skills.

## Touches
factory.pin (new skills commit and digest), the regenerated lib/foreman/build_machine.ex and docs/machines/build_machine.md, the guard name in lib/foreman/build_guards.ex, the guard and destination in model/Runner.tla and lib/foreman/build_model.ex, the two recovery mutants in the model tests, and the recovery handling in lib/foreman/runner/replay.ex.

## Leaves alone
Every other row, the six rules, the watcher's behaviour.

## How to check
mix precommit passes: the generator check is clean against the new pin, TLC holds all six rules on the regenerated table, the two old recovery policies still break VisibleDesignFirst as mutants, and the compiled digest equals the SHA-256 of the live factory/factory.yaml in skills.

## Risk or cost
Small.

## Visual change
No
