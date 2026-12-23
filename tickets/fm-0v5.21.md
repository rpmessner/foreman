---
id: fm-0v5.21
title: "Bump the blueprint pin for the research close-out row"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-22
closed: 2026-12-22
close_reason: "PR 24 merged (b0f099e); mix precommit passed on the published tree; pin is skills 1c66e6f and matches the live blueprint digest; research close-out row tabled"
stage: "end"
---

## For you
The runner's table matches the blueprint again, including the new way a research build ends: when you accept its results, it goes from review straight to close-out and is retired, with no pull request.

## Why now
Skills main changed the blueprint after the last pin (4ab2ad2): sk-xr6.21 adds a research-only edge from review to close-out and a runner row `reviewing --research_accepted--> closing` with guard `research_ticket` and effect `retire_research`. The live digest (4abb15f3…) differs from the compiled one (0d214acd…), so a release built from this repo selects no new build and watch lines carry an old digest.

## Touches
factory.pin (new skills commit and digest); the regenerated lib/foreman/build_machine.ex and docs/machines/build_machine.md; lib/foreman/build_guards.ex for `research_ticket`; lib/foreman/runner/drive.ex, records.ex and repo_facts.ex for reading docket's research review and running `closeout.py retire T --review` as `retire_research`; model/Runner.tla and lib/foreman/build_model.ex with their tests; lib/foreman/runner/replay.ex so the watcher agrees with a coordinator's review to close-out move on a research ticket and disagrees on a code ticket.

## Leaves alone
Every other row; code builds' review, publish and merge path; holds, questions, design and try-it; skills' scripts; how docket records a research review.

## How to check
mix precommit passes: the generator check is clean against the new pin, TLC holds the rules on the regenerated table, and the compiled digest equals the SHA-256 of the live factory/factory.yaml in skills. Runner tests in a scratch repo: a research ticket whose latest docket review is Accept and whose ticket is closed is retired once from review, including across a restart; an open review, a Send back after an earlier Accept, or a code ticket moves nothing. A watch replay of the research move agrees; the same move on a code ticket disagrees.

## Risk or cost
Low to medium. A wrong `research_ticket` guard would let a code build end without publish or merge, so the guard must be true only for a research-labelled ticket and the model must show a code build cannot take the edge. Small diff; it touches files the relay and design builds also edit.

## Visual change
No

## Details
Blueprint diff: `git diff 4ab2ad2..main -- factory/factory.yaml` in the skills checkout (commit b6b61c6, sk-xr6.21). Contract and evidence: `~/dev/utils/skills/builds/sk-xr6.21/report.md`. Previous pin bumps for the pattern: fm-0v5.19 (PR 17), fm-0v5.20 (PR 22). If skills main has moved again when the build starts, pin the newest commit whose runner rows the build can table completely and report what else changed.
