---
id: fm-0v5.34
title: "Bump the blueprint pin for the second protected-paths change"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-25
closed: 2026-12-25
close_reason: "PR 40 merged; factory.pin is 27e451b/b8c9feec, equal to the live skills factory.yaml sha256; mix precommit passed in the publish gate"
stage: "end"
---

## For you
The runner's table matches the skills blueprint again, so the skills watcher resumes comparing builds. Since skills merged another protected-paths change, the watcher skips every comparison.

## Why now
Skills PR 382 (sk-04s.1, merge 27e451b) changed `factory/factory.yaml`: `x-house.merge-types.protectedPaths` adds `crates/docket-core/src/pull/`, `crates/docket-core/src/pull.rs`, `skills/dispatch/scripts/closeout.py`, `skills/dispatch/scripts/loop_record.py` and `agents/claude-hooks.json`. No transition, guard or effect changed. The live table now hashes to b8c9feec…, the compiled digest is bab425ac…. While they differ the runner compares nothing and would start no new builds.

## Touches
factory.pin (new skills commit and digest); the pin and digest lines of the regenerated lib/foreman/build_machine.ex; docs/machines/build_machine.md if the generator changes it; tests that name the pinned digest.

## Leaves alone
Every transition row, guard and effect; the runner's code; watch and tally; skills' scripts.

## How to check
mix precommit passes: the generator check is clean against the new pin with no drift warning, and the compiled digest equals the SHA-256 of the live `factory/factory.yaml` in skills. `git diff` of the generated machine shows no transition change. After the release is rebuilt and the watcher restarted, it prints no "factory digest changed" line.

## Risk or cost
Low: a pin and generated lines.

## Visual change
No
