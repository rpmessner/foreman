---
id: fm-0v5.38
title: "Update the runner once for the skills settings work"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: ["sk-04s.13","sk-0kq.14"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-27
closed: 2026-12-27
close_reason: "Replaced by fm-2hj before publish (instruction 29cf143af4d8). Unmerged work kept on branch feat/fm-0v5.38-settings-guards at 8a89e12; report in builds/fm-0v5.38/report.md. No passing full gate at that head; not reviewed, not published."
stage: "build"
---

## For you
The runner follows the skills table as it stands after the settings work: it skips design, review or try-it where a project's settings say so, and it watches skills builds again.

## Why now
You asked for one runner update after the skills settings work lands, then the second try at skills on the runner (instruction 80bf513dfa05, fm-0v5.11). The table has moved since the runner's pin, so the watcher compares nothing until this merges.

## Touches
`factory.pin` and the regenerated `lib/foreman/build_machine.ex`; `lib/foreman/build_guards.ex` (six new guards: `review_in_effect`, `review_skipped`, `try_it_applies`, `try_it_skipped`, `design_applies`, `design_skipped`); `lib/foreman/runner/repo_facts.ex` (a read of `docket repo rules <ticket> --json`); `model/Runner.tla` and the TLC mutants in `test/foreman/build_model_tlc_test.exs`; runner tests; `lib/foreman/runner/drive.ex` where the writer's inputs are listed (leave `install.json` out when install was skipped by settings).

## Leaves alone
What the runner does when a project's settings differ from its template (fm-0v5.31) and the follows marker (fm-40e); the dispatch scripts; any skills file.

## How to check
`mix precommit` passes, with `mix foreman.factory.generate --check` and `mix foreman.model.check` clean against the new pin. New runner tests: a visible build with review skipped goes to try-it; with review and try-it both skipped it goes straight to the pull request; a visible build with design skipped starts building; review passed with try-it skipped goes to the pull request; a missing or failed rules answer runs review and try-it. The digest in `factory.pin` equals `sha256sum` of skills `factory/factory.yaml`. After the release is rebuilt and the watcher restarted it prints no "factory digest changed" line.

## Risk or cost
High for a pin bump: new guards decide whether review or try-it runs. A wrong read could publish an unreviewed visible change; every guard fails closed (no answer means review and try-it run) and the model's invariants are tightened to match.

## Visual change
No

## Details
Skills merges covered (from the skills coordinator, 2026-12-27): sk-04s.4 PR 396, .7 PR 403, .5 PR 405, .8 PR 406, .10 PR 408, .11 PR 409, .14 PR 411, .9 PR 407, .12 PR 410, .15 PR 412; sk-xr6.117 PR 418 (`stageEvents` gains `check-start`). Still to land before this starts: sk-04s.13 and sk-0kq.14 (model fallback list in the table).

Guards, all from `docket repo rules <ticket> --json`, `answer.stages[]` (`applies`, `why.value` never or risky): `review_skipped` is stage review applies false; `review_in_effect` is its negation; `try_it_skipped` and `try_it_applies` likewise for try-it; `design_skipped` and `design_applies` for design. "Review required" uses the rules answer when it has a review row, otherwise `docket repo review-routing --json` with `needs_review` literally false.

Model: skip flags fixed at Init. `VisibleDesignFirst` accepts picked or designSkipped. `VisibleTriedBeforePublish` accepts tried or tryItSkipped. `PublishOnlyReviewedHead` allows a visible unreviewed head only after a review skip plus try-it, or with review and try-it both skipped. The Runner.tla notes are on skills ticket sk-04s.9.

Non-stage event rows (`skipped`, `check-start`) are already ignored by the watcher's replay.
