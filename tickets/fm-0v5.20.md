---
id: fm-0v5.20
title: "Bump the blueprint pin for owner resume and abandon retirement"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: ["fm-0v5.19"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-21
closed: 2026-12-22
close_reason: "PR 22 merged; mix precommit passed on the published tree; pin is skills 4ab2ad2; owner resume and abandon run from the table"
stage: "end"
---

## For you
When you stop a build and later tell it to resume, the runner continues it from where it stopped. When you abandon a build, the runner ends and retires it without asking you anything further. Both work from the table, not from adapter code.

## Why now
Skills main (294f39e) changed the blueprint after sk-xr6.46 and sk-xr6.48 merged, so the pin is stale again and the hold work in fm-0v5.9 still fails closed on exactly these steps. Changes since 07ac1ce: row 34's `retire_keep` now has a script form (`closeout.py retire T --keep REASON --abandon`, no ask, no hold, no stage write); row 36 (owner hold) lists effects `log_hold` and `instruct_stop`; new row 40 `held --owner_resume--> return_to` with guard `matching_owner_stop` and effects `instruct_resume`, `log_recovery`; a new `hold-recovery` loop event links a recovery agent's address to its hold.

## Touches
factory.pin (new skills commit and digest); the regenerated lib/foreman/build_machine.ex and docs/machines/build_machine.md; lib/foreman/build_guards.ex for `matching_owner_stop`; lib/foreman/runner/hold.ex, build.ex, records.ex and drive.ex where the owner hold moves from adapter code to row 36's effects, where a pending resume instruction becomes the `owner_resume` event, where `retire_keep` runs the new script form, and where a recovery agent's address is recorded on its hold; model/Runner.tla and lib/foreman/build_model.ex with their tests; lib/foreman/runner/replay.ex if the watcher must predict the new row.

## Leaves alone
Every other row; question intake and relay (fm-0v5.8); the design and try-it paths (fm-0v5.10); skills' scripts; how docket stores instructions and holds.

## How to check
mix precommit passes: the generator check is clean against the new pin, TLC holds the rules on the regenerated table, and the compiled digest equals the SHA-256 of the live factory/factory.yaml in skills. Runner tests in a scratch repo against stub scripts: a stop then a resume instruction returns the build to the interrupted state once, with the hold verified clear before it advances; a resume that does not match this build's completed stop moves nothing; any other instruction to a stopped build stays pending; an abandon logs end and runs the retire form exactly once, including across a restart. The scratch release smoke shows stop, resume and continue to end.

## Risk or cost
Medium. A wrong `matching_owner_stop` guard would let a build resume without the owner's instruction, so anything unverifiable must leave the build held. It touches the same files as the hold, design and skip-review builds, so it starts only after fm-0v5.9 and fm-0v5.19 have merged.

## Visual change
No

## Details
Blueprint diff: `git diff 07ac1ce..294f39e -- factory/factory.yaml` in the skills checkout. Commands and before/after rows: `~/dev/utils/skills/builds/sk-xr6.46/report.md` and `~/dev/utils/skills/builds/sk-xr6.48/report.md`. Not provided by skills yet, so still failing closed: a typed owner abandonment fact for row 34, and a question or step reference on a recovery agent's owner result (rows 38-39). This ticket carries the remainder of fm-0v5.9 that these two skills tickets unblock.

## Notes
- 2026-12-21 user: Coordinator t5cj, 2026-12-21: skills main is now b2dfd46 (sk-xr6.47 relay records, sk-xr6.50 rows 7/7a/7b with two new states, sk-xr6.52 row 11 prepare --from; sk-xr6.51 row 22 still to land). A pin is one commit, so this build pins the newest skills main at its start and takes the whole regenerated table and model. It implements the owner resume and abandon rows as written here; the other new rows' effects stay failing closed and are built by fm-0v5.8 (relay) and fm-0v5.10 (design question, relaunch, PR writer after try-it) on this pin.
- 2026-12-21 user: Coordinator t5cj, 2026-12-21: skills main is now 1183462. Added since the last note: sk-xr6.51 (row 22 effects log_publish, start_pr_writer), sk-xr6.53 (launch.py round accepts a design fix round, row 8), sk-xr6.59 (a recovery owner result must carry waits_on, a question or step id; rows 38-39 say what to verify; take the worker file and validator together), sk-xr6.57, sk-xr6.40. Open in skills: sk-xr6.64 (recovery resume_at rejects the two new design-question states), sk-xr6.65 (row 34 abandonment record, waits on docket-nwi.40). In this build: the recovery owner result's waits_on belongs with the hold code, so take it here; rows 8 and 22 stay for fm-0v5.10's follow-up.
