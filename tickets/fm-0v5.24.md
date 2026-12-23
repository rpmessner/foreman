---
id: fm-0v5.24
title: "Bump the blueprint pin for the research send-back row"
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
close_reason: "PR 28 merged: pin a9b4954 (digest 7aac0ec7, equal to the live skills factory.yaml), research send-back row tabled and driven; mix precommit ok, 308 tests serial. Not exercised with a real owner Send back or builder launch."
stage: "end"
---

## For you
The runner's table matches the blueprint again, including the new research step: when you send research results back after the earlier build was retired, the runner prepares a fresh build. With the table current, the skills watcher can run without filing false disagreement bugs.

## Why now
Skills main changed the blueprint after the last pin (1c66e6f): sk-xr6.26 (commit 095db4a) adds a research-only edge from review to prepare and a runner row `reviewing --research_sent_back--> briefing` with guards `research_ticket` and `research_resources_retired` and effects `launch_prepare`, `start_briefer`. The live factory.yaml hashes to 7aac0ec7…, the compiled digest is 4abb15f3…. A watcher started on 2026-12-23 therefore disagreed on every select and filed two false bugs in skills (sk-7r6, sk-s68) before it was stopped. fm-0v5.11's Phase W count cannot begin until this lands.

## Touches
factory.pin (new skills commit and digest); the regenerated lib/foreman/build_machine.ex and docs/machines/build_machine.md; lib/foreman/build_guards.ex for `research_resources_retired`; lib/foreman/runner/drive.ex, records.ex and repo_facts.ex for reading docket's Send back on a research review and the retired state of the earlier build; model/Runner.tla and lib/foreman/build_model.ex with their tests; lib/foreman/runner/replay.ex so the watcher agrees with a coordinator's review to prepare move on a sent-back research ticket.

## Leaves alone
Every other row; the research accept path; code builds; holds, questions, design and try-it; skills' scripts; how docket records a research review.

## How to check
mix precommit passes: the generator check is clean against the new pin, TLC holds the rules on the regenerated table, and the compiled digest equals the SHA-256 of the live factory/factory.yaml in skills. Runner tests in a scratch repo: a research ticket whose latest docket review is Send back and whose earlier build is retired gets one prepare and one briefer, including across a restart; an Accept, an open review, a build whose resources are still present, or a code ticket does not take the row. A watch replay of a normal start to select to prepare agrees when the digest matches.

## Risk or cost
Low to medium. A wrong guard could relaunch a research build whose worktree still exists, or relaunch twice; the attempt must be recorded before launch like the other launches. If skills' scripts cannot run the row as written, the effect stays refusing and the gap is reported as skills work.

## Visual change
No

## Details
Blueprint diff: `git diff 1c66e6f..main -- factory/factory.yaml` in the skills checkout (commit 095db4a, sk-xr6.26). Contract and evidence: `~/dev/utils/skills/builds/sk-xr6.26/`. Previous pin bumps for the pattern: fm-0v5.19 (PR 17), fm-0v5.20 (PR 22), fm-0v5.21 (PR 24). If skills main has moved again when the build starts, pin the newest commit whose runner rows the build can table completely and report what else changed. Also worth reporting, not fixing here: `mix foreman.factory.generate --check` passes while the live table differs from the pin, so nothing warns before a watcher is started on a stale release.
