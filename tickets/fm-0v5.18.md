---
id: fm-0v5.18
title: "Bump the blueprint pin for the single regate on a failed merge"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-21
closed: 2026-12-21
close_reason: "PR 16 merged at approved head c6e1a81; pin names skills 7257323 and the compiled digest equals the live blueprint; mix precommit passed on the merged tree."
stage: "end"
---

## For you
The runner's table matches the blueprint again: after a failed merge the regate runs once and its result picks the row, as the code already does.

## Why now
Skills merged sk-xr6.39 (PR 288, skills main 7257323): runner rows 29 and 30 changed. Before, row 29 had guard clear and regate_passes with effects regate then approved. Now `closeout.py regate` runs once per merge_failed before a row is chosen, row 29's effects are approved only, and row 30 reads the same shared result. The live blueprint's digest now differs from the compiled one, so the runner would select nothing and watch lines would carry an old digest.

## Touches
factory.pin (new skills commit and digest), the regenerated lib/foreman/build_machine.ex and docs/machines/build_machine.md, the row 29 and 30 guards and effects where the hand-written modules name them (lib/foreman/build_guards.ex, lib/foreman/runner/integration.ex and drive.ex only as far as the renamed effect list needs), model/Runner.tla and lib/foreman/build_model.ex with their tests, and lib/foreman/runner/replay.ex if the watcher's prediction for a failed merge changes.

## Leaves alone
Every other row, the six rules, the watcher's behaviour for other rows, and the question, hold and design paths being built in fm-0v5.8, fm-0v5.9 and fm-0v5.10.

## How to check
mix precommit passes: the generator check is clean against the new pin, TLC holds all six rules on the regenerated table, the compiled digest equals the SHA-256 of the live factory/factory.yaml in skills, and the existing runner tests for a failed merge (regate passes, fails, conflicts, is refused, cannot be classified) still pass with exactly one regate call each.

## Risk or cost
Small. It touches files the three drive builds also edit, so it may need a small merge when it publishes.

## Visual change
No

## Details
Exact YAML before and after: builds/sk-xr6.39/report.md in the skills checkout. Previous pin bump for comparison: fm-0v5.14 (PR 12).
