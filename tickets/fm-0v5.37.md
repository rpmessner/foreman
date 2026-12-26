---
id: fm-0v5.37
title: "Bump the blueprint pin to skills 06ffe736 (skipped stage event)"
type: chore
status: closed
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.35"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-26
closed: 2026-12-26
close_reason: "Merged as PR 42 (merge 10417db). factory.pin digest 24c536dc… equals sha256 of skills factory/factory.yaml; mix precommit passed in the publish gate. Not yet verified at close: the rebuilt watcher printing no digest-changed line."
stage: "end"
---

## For you
The runner's table matches the skills blueprint again, so the skills watcher resumes comparing builds. Since skills added a `skipped` stage event, the watcher skips every comparison.

## Why now
Skills PR 394 (sk-04s.3, merge 06ffe736) changed `factory/factory.yaml`: the `stageEvents` list gains `skipped`, logged when the project's settings skip a stage. The live table now hashes to 24c536dc…; the pin waiting in pull request 41 (fm-0v5.35) is efcb5f77…. While they differ the runner compares nothing and would start no new builds. This ticket only moves the pin; the runner writes no `skipped` line itself.

## Touches
factory.pin (new skills commit and digest); the regenerated lib/foreman/build_machine.ex and docs/machines/build_machine.md if the generator changes them; tests that name the pinned digest.

## Leaves alone
The runner's code; watch and tally; skills' scripts.

## How to check
mix precommit passes: the generator check is clean against the new pin with no drift warning, and the compiled digest equals the SHA-256 of the live `factory/factory.yaml` in skills. After the release is rebuilt and the watcher restarted, it prints no "factory digest changed" line.

## Risk or cost
Low: a pin and generated lines. If the watcher meets a `skipped` line in a followed build's loop.md and cannot place it, that shows up as a disagreement in the tally, not a wrong action.

## Visual change
No
