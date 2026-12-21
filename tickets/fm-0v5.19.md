---
id: fm-0v5.19
title: "Bump the blueprint pin for the skip-review row"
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
close_reason: "PR 17 merged; mix precommit passed on the merged tree before publish; pin is skills 07ac1ce"
stage: "end"
---

## For you
The runner's table matches the blueprint again, including the new path where an eligible prototyping build skips review and goes straight to its pull request.

## Why now
Skills main (07ac1ce) changed the blueprint after the last pin (7257323): sk-zss.4 splits the build stage's exit, so `building --reported-->` now has two rows. With guard `review_required_or_visible` it goes to reviewing as before; with guard `review_not_required_and_non_visible` it goes to writing_pr with effect `start_pr_writer`. The live digest (44f709c8…) differs from the compiled one, so the runner would select nothing and watch lines carry an old digest.

## Touches
factory.pin (new skills commit and digest); the regenerated lib/foreman/build_machine.ex and docs/machines/build_machine.md; the two new guards in lib/foreman/build_guards.ex and the fact behind them (docket's review routing for the ticket, with unknown routing meaning review is required); the drive code where a report now picks between the two rows; model/Runner.tla and lib/foreman/build_model.ex with their tests, including whichever of the six rules the skip must still satisfy; lib/foreman/runner/replay.ex so the watcher predicts build to publish for a skipped review instead of disagreeing.

## Leaves alone
Every other row; the question, hold and design paths; skills' scripts; how docket decides review routing.

## How to check
mix precommit passes: the generator check is clean against the new pin, TLC holds the rules on the regenerated table, and the compiled digest equals the SHA-256 of the live factory/factory.yaml in skills. Runner tests: a non-visible build whose routing says no review goes from building to the PR writer with no reviewer started; unknown routing, a visible change, or review required still starts the reviewer. A watch replay of a coordinator's build to publish move agrees.

## Risk or cost
Medium. A wrong guard would let a build skip review, so unknown routing must fall to review, and the model check has to cover the new row. It touches files the hold and design builds also edit.

## Visual change
No

## Details
Blueprint diff: `git diff 7257323..07ac1ce -- factory/factory.yaml` in the skills checkout (commit f5fa016, sk-zss.4). Previous pin bumps for comparison: fm-0v5.14 (PR 12), fm-0v5.18 (PR 16). If skills main has moved again when the build starts, pin the newest commit whose runner rows the build can fully implement and report the rest.
