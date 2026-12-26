---
id: fm-0v5.33
title: "Bump the blueprint pin for the protected-paths change"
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
close_reason: "PR 38 merged at 2bef493; factory.pin is aa7472c/bab425ac, equal to the live skills factory.yaml sha256; mix precommit passed in the publish gate"
stage: "end"
---

## For you
The runner's table matches the skills blueprint again, so the skills watcher resumes comparing builds. Since skills merged its protected-paths change, the watcher skips every comparison.

## Why now
Skills PR 376 (sk-cmw, merge aa7472c) changed `factory/factory.yaml`: `x-house.merge-types.protectedPaths` adds `docket.toml` and `.agents/closeout.toml`. No transition, guard or effect changed. The live table now hashes to bab425ac…, the compiled digest is f409a4d5…. While they differ the runner compares nothing and would start no new builds.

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
