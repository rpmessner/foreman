# fm-0v5.7 round 2

Round 2 is verified at `0696cc8d663b327cbc5b81def92cb73f7882fecd`, on top of `51a4cd3b18721e940d41d011478325984a2c023b`. The worktree is clean. No real repo was driven and no real PR or merge was attempted.

## Changes

- `lib/foreman/runner/drive.ex` makes the launcher name kebab-case and keeps the original ticket ID in the branch. Bugs use `fix/`, chores `chore/`, and other ticket types `feat/`. `repo.ex` supplies the Docket record the runner already read; there is no additional lookup to choose the branch.
- A `publish` exit that is neither a reported gate failure nor a reported merge conflict now holds with `result-unknown` immediately. The existing writer receipt prevents a second `publish` on restart. Regate and merge code are unchanged in round 2.
- `test/fixtures/runner/dispatch.py` enforces the real `prepare --name` rule. The runner tests exercise the verdict, publish, merge, and restart cases below using scratch records and stub effect boundaries. Invalid reviewer results run the real read-only verdict validator on scratch files.

## Red → green

These are named ExUnit tests in `test/foreman/runner_test.exs`. Baseline reds are distinguished from deliberate regression checks. All the mutations were removed before verification and commit.

| Item | Test(s) | Observed red |
| --- | --- | --- |
| 1. Dotted ticket and branch type | `a dotted bug ticket keeps its branch ID and uses a launcher-safe name`; same test for `chore` and `task` | Baseline: `:held`, expected `:briefing`, with the stub enforcing the real launcher name rule (seed 657665). |
| 2. Findings and round 2 | `findings start a correction and its report starts reviewer round two` | Wrong round argv: `:held`, expected `:correcting` (seed 277579). Green checks the findings call, new report and round-2 reviewer in order. |
| 2. Sent-back | `checks-failed uses the sent-back round instead of a correction`; `conflicts uses the sent-back round instead of a correction` | Remove `--sent-back`: `:held`, expected `:building` (seed 277579). |
| 2. Malformed verdict | `a reviewer verdict with invalid yaml holds without publishing`; same test for `ticket`, `round`, `base`, and `terminal` | Misclassify validator/binding rejections: `missing-rule`, expected `agent-failed` (seed 561026). Green also checks the `invalid` result receipt and no publish or writer launch. |
| 2. Stuck-review policy | `past the stuck-review threshold the launcher still owns model selection` | Pass an explicit model: `:held`, expected `:correcting` (seed 277579). Green asserts exact argv after three completed fix rounds, without a model override. |
| 3. Known publish failures | `publish failing at gates goes back to review`; `publish failing at merge goes back to review` | Swap failure dispatches: observed `conflict` where `gate_failed` was expected and vice versa (seed 10422). Green checks reason, review log and reviewer launch. |
| 3. Unknown publish failure | `unclassified publish failure holds as result unknown without retrying across restart` | Baseline: `missing-rule`, expected `result-unknown` (seed 10422). Green also checks the next poll and the restarted runner; exactly one publish call. |
| 4 & 6. Regate outcomes | `a regate gate failure never runs a second merge`; same test for `conflict`, `refusal`, and `unclassified failure` | Treat failed regate as pass: `:merging`, expected `:reviewing` or `:held` (seed 10422). The green tests check exact approval/merge/regate call order and review effects only for diagnosed failures. |
| 4. No unique command | `approved printing 0 merge lines holds without running merge`; same test for `2` lines | Accept bad cardinality: `:merging`, expected `:held` with `no_exact_pinned_merge_line` (seed 10422). |
| 4. Approval changes | `new_head between approved and merge prevents the merge`; `revoked between approved and merge prevents the merge` | Accept any result of the fresh lookup: `:merging`, expected `:held` with `approval_no_longer_matches` (seed 10422). Green asserts fetch → approved → fresh fetch, with no merge. |
| 5. Restart | `restart reattaches the same live reviewer and consumes its eventual verdict` | Read the result while its agent is still working: `:held`, expected `:reviewing` (seed 561026). Green kills the runner process, verifies its replacement reads the same terminal and unchanged loop, and consumes the verdict only after `done`. No second agent start. The existing select-to-end test still restarts at merge-approval and asserts no mechanical calls repeat. |

Focused green run: 24 tests, 0 failures (seed 578568). The final `mix precommit` also ran the full suite. `git diff --check` passed and offline `docket check` returned `valid: true`, no errors.

For the regate diagnostics, ran the real `closeout.py regate` via the four skills `CloseoutTest` scratch cases: `test_regate_conflict`, `test_regate_failure`, `test_regate_failed_checkout`, and `test_regate_changed_head`. All four passed. Captured the actual `CONFLICT (content): Merge conflict in code`, `log: …/gate-fail-1.log`, `refused at check_regate …: invalid gates or changed head; review and publish again, then get fresh approval`, and failed trial-worktree strings. The runner stubs use those diagnostics with fixture IDs, SHAs and paths. Source: `skills/dispatch/scripts/test_closeout.py:2409–2437` and `closeout.py:876,2410–2419`.

## Dotted-ticket release smoke

Built `MIX_ENV=prod mix release foreman --overwrite` from the final production sources and ran the release in scratch terminal `t59z`. The fixture used a Docket bug `smoke-1.7` and required the exact call `launch.py prepare smoke-1.7 --name smoke-1-7 --branch fix/smoke-1.7`. Docket, worker observations, dispatch effects and `gh` were stubs. The release exited 0:

```text
02:20:47 scratch smoke-1.7 start → select (go_ready)
02:20:47 scratch smoke-1.7 select → prepare (go_ready)
02:20:53 scratch smoke-1.7 prepare → build (started)
02:20:57 scratch smoke-1.7 build → review (reported)
02:21:02 scratch smoke-1.7 review → publish (verdict_pass)
02:21:07 scratch smoke-1.7 publish → merge-approval (published)
02:21:12 scratch smoke-1.7 merge-approval → integrate (approved)
02:21:16 scratch smoke-1.7 integrate → close-out (merge_verified)
02:21:23 scratch smoke-1.7 close-out → end (end)
```

All nine stage records name `t59z`; `end` appears once. Full call log: `/tmp/foreman-drive-r2.wpuYVx/calls`. Records: `/tmp/foreman-drive-r2.wpuYVx/scratch/builds/smoke-1.7/loop.md`. `t59z` was killed and removed after reading its output. The one permitted real reviewer argv check remains in `report.md`; no reviewer was launched for this round. Acceptance 15’s real owner gates and reviewer token measurements remain for the live rollout.

## Interruptions and remaining scope

- Verified `result-unknown` on unclassified `publish_with_brief_gates` failure immediately and after restart with its `pr-written` receipt. An interrupted `approved`/`run_guarded_merge` after the integrate stage is recorded also stops as `result-unknown` if the runner has no in-memory merge outcome. This conservatively includes interruption before/during `sync_main` or `install` while the durable stage is still integrate. It is not a claim that the merge ran or that nothing happened.
- At the command boundary, an uncertain may-act reply (timeout/lost command result) stops rather than replaying: `launch_prepare`, `launch_fill`, `launch_start`, `start_briefer`, `log_review`, `start_reviewer`, `start_reviewer_with_log`, `launch_fix_round_with_stuck_review_model_policy`, `launch_sent_back_round`, `log_publish`, `start_pr_writer`, `publish_with_brief_gates`, `approved`, `run_guarded_merge`, the `regate` probe, `sync_main`, `install` (including its writer launch), `retire_close`, `start_follow_up`, and `publish_records_pr`. The same command contract covers uncertainty while appending runner receipts. This list describes the fail-closed command result, not a durable all-effect rollback or a promise to recover at any arbitrary kill point. Recovery is fm-0v5.9.
- No changes to the effect/guard ownership in `report.md`: fm-0v5.8 owns questions; fm-0v5.9 owns holds, abandon, and recovery; fm-0v5.10 owns design, picked-design relaunch and try-it. The per-repo records-only merge job and nested-gate cancellation probe remain out of this round. No changes to `factory.pin`, generated rows or `tickets/`.

## Review findings

- **Standards:** Fixed launcher naming using the already observed ticket type. The test launcher refuses non-kebab-case names; no new dispatcher, state machine, or Docket lookup. No remaining Important finding in the round-2 diff.
- **Spec:** Fixed unknown publish failure classification and verified the round’s reviewer, publish, merge and restart cases. Delegated model policy and row 29/30 ordering remain unchanged. The staged release proves the dotted ID survives select to end. Out-of-scope cases are listed above.
- **Risk:** The load-bearing merge proof is at the runner boundary: no command reaches even the stub executable on an ambiguous pinned line or on a head/approval change after `approved`; an unsuccessful regate never triggers a second merge. The release also exercises the allowed pinned command against the stub. These are scratch proofs, not a real Forge or real house-hook approval. The nested gate process-group concern remains with skills as requested.

## Final gate

Exact gate list: `mix precommit`. Gate ran in `t5b3` (finished; retained for coordinator close-out) via `python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.7 --gate 'mix precommit'` from `~/dev/utils/foreman`, under `nice -n 19`, with `ERL_FLAGS='+S 2:2'`, `FOREMAN_SKILLS_CHECKOUT` pointing at the skills checkout and `HOUSE_GUARD_CHECK_FILE` at its `pi/house-guard/check-file.py`. Output:

```text
check_gate fm-0v5.7: ok
gates feat/fm-0v5.7-drive: ok
```

Exit 0; `builds/fm-0v5.7/gates.json` records `mix precommit`, exit 0, at `0696cc8d663b327cbc5b81def92cb73f7882fecd`.
