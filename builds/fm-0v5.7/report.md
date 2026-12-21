# fm-0v5.7 build report — partial acceptance

Commit `51a4cd3b18721e940d41d011478325984a2c023b` on `feat/fm-0v5.7-drive`, against brief base `75905fc7a14b8b25b6a8370908a893f929991f61`. The worktree is clean. The nonvisual path runs from select to end in the scratch release. The final gate passes, but the negative-path and restart coverage below is not complete. Do not close the ticket on this report alone or enable drive in a live repo.

## What changed

- `lib/foreman/runner/drive.ex` interprets the nonvisual build effects through guarded dispatch commands. `agent_result.ex`, `packet.ex`, and `records.ex` use the loop, native terminal state, and result files. Successful agent results are recorded before their packets are discarded. A stale verdict starts one fresh reviewer; a second stale verdict holds. Fix rounds delegate model policy to `launch.py round`.
- `integration.ex` repeats the live approval check before running the exact `approved` line, alone, through `Foreman.Command`. A mismatched or missing line does not run. A known failed merge runs one regate probe; a refusal or an unclassified result holds rather than retrying a merge.
- No change to `factory.pin`, the generated machine, ticket files, watcher policy, or skills source. No real repo was driven, and no real PR or merge was attempted.

## Gate and tests

- `ERL_FLAGS='+S 4:4' FOREMAN_SKILLS_CHECKOUT=~/dev/utils/skills HOUSE_GUARD_CHECK_FILE=~/dev/utils/skills/pi/house-guard/check-file.py nice -n 19 mix test --max-cases 4 --warnings-as-errors`: 120 tests, 0 failures.
- Final recorded gate, run from the main checkout in `t589` with `ERL_FLAGS='+S 2:2'`, `FOREMAN_SKILLS_CHECKOUT=~/dev/utils/skills` and `HOUSE_GUARD_CHECK_FILE=~/dev/utils/skills/pi/house-guard/check-file.py`: `nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.7 --gate 'mix precommit'`. Exact gate list: `mix precommit`. Terminal exited 0: `check_gate fm-0v5.7: ok` and `gates feat/fm-0v5.7-drive: ok`. `builds/fm-0v5.7/gates.json` pins the passing tip to `51a4cd3b18721e940d41d011478325984a2c023b`.
- Same direct suite with `--max-cases 1`: 120 tests, 0 failures. `docket check` in main: `valid: true`, no errors. `git diff --check` passed.
- Six skills-side tests passed against the real launcher with its scratch fixture: bad fills, idle startup, native turn confirmation, sent-back round, stuck-review model selection, and worker model-only argv change. Run: `python3 -B -m unittest test_launch.LaunchTest.test_fill_refuses_bad_sections_without_writing test_launch.LaunchTest.test_idle_does_not_confirm test_launch.LaunchTest.test_turn_confirms_without_status test_launch.LaunchTest.test_sent_back_round_returns_from_review_to_build test_launch.LaunchTest.test_stuck_review_round_launches_newest_fable test_launch.LaunchTest.test_worker_model_edit_changes_only_model_argv` from the skills dispatch scripts directory.

### Runner seams and red evidence

Tests are in `test/foreman/runner_test.exs`. The listed red messages were observed in focused `mix test` runs, not inferred.

| Seam | Observed red | Passing evidence and remaining coverage |
| --- | --- | --- |
| 1. Select to end | `a driving runner prepares the selected Go ticket and starts a recorded briefer`: expected `:briefing`, got `:held` | Tracer passed; `script-backed scratch build goes from select to end once` checks the ordered calls, foreman attribution, terminal transitions, and one end. The full test itself first ran after the tracer went green. |
| 2. Briefer | `an ended briefer without fills holds rather than launching`: expected `:held` / `agent-failed`, got `:briefing` | Missing fills and valid fills pass at the runner seam. Invalid sections are covered by the real launcher fixture, not separately by ExUnit. |
| 3. Start | `a restarted runner does not repeat a launch whose native start was unconfirmed`: expected `:held` / `launch-failed`, got `:launching` | Confirmed start in the full test; recorded unconfirmed start does not relaunch. The launcher's real 60-second check is delegated, not replaced; ExUnit does not inject its clock. |
| 4. Reviewer | `a finished reviewer without a verdict holds that build`: expected `:held` / `agent-failed`, got `:reviewing` | Pass, missing result and two stale verdicts exercised through the runner. Findings, malformed YAML, both sent-back reasons and the stuck-review threshold are not separately exercised through the runner. |
| 5. Writer/publish | `PR writer result reaches closeout publish with the brief gate`: expected `:publishing`, got `:writing_pr` | PR title, body and exact gate args exercised. Publish gate-failure and conflict recovery are not separately exercised. |
| 6. Approval/merge | `approval never runs a merge line pinned to another head`: expected `:held`, got `:awaiting_approve` | Full test waits before approval, then runs the exact line. `a failed merge regates once before retrying the guarded line` checks the retry order and one regate call. The regate-refusal/fails and empty-line cases need their own tests. |
| 7. Close-out | `evidence writer supplies retire before a fresh follow-up`: expected retire then follow-up calls, got `[]` | Full test reads the follow-up result and logs end once. Epic records publication and its later per-repo merge job are not exercised. |
| 8. Agent records/restart | No new red-first end-to-end restart of a live reviewer | The full test restarts at merge-approval and compares mechanical calls before and after. It checks five agent and five result lines. Existing restart test also reconstructs review and merge-approval without effects. An interruption between command and receipt is not proven resumable; ambiguous integration and publication stop as `result-unknown` rather than replaying. |
| 9. Fresh read | No new red-first test | Existing mode-between-poll-and-step, park and coordinator-switch tests pass. Guarded drive scripts also reread route, mode and owner holds. A switch during a multi-effect row is fail-closed; resuming the unfinished effects automatically is unverified. |

## Release and acceptance 15–16

Built the production release at the final commit (`MIX_ENV=prod mix release foreman --overwrite`). Started it with `bin/foreman eval` and the scratch boot file `/tmp/foreman-drive-smoke.WHk3Ey/smoke.exs`. The discovery root, Docket, Herdr observations and every dispatch effect were scratch stubs, including the `gh` executable. The stub Forge was never contacted. Final Herdr terminal `t58v` exited 0:

```text
foreman 0.1.0 started
01:54:58 scratch smoke-1 AGENT briefer t31
01:54:59 scratch smoke-1 start → select (go_ready)
01:54:59 scratch smoke-1 select → prepare (go_ready)
01:55:04 scratch smoke-1 prepare → build (started)
01:55:08 scratch smoke-1 AGENT reviewer t32
01:55:08 scratch smoke-1 build → review (reported)
01:55:14 scratch smoke-1 AGENT writer t33
01:55:14 scratch smoke-1 review → publish (verdict_pass)
01:55:20 scratch smoke-1 PR https://github.com/example/foreman-smoke/pull/7
01:55:20 scratch smoke-1 publish → merge-approval (published)
01:55:26 scratch smoke-1 merge-approval → integrate (approved)
01:55:31 scratch smoke-1 AGENT writer t34
01:55:31 scratch smoke-1 integrate → close-out (merge_verified)
01:55:39 scratch smoke-1 AGENT follow-up t35
01:55:42 scratch smoke-1 close-out → end (end)
```

The mechanical stub call log below is abbreviated only for packet/result paths and JSON payloads. Full log: `/tmp/foreman-drive-smoke.WHk3Ey/calls`; records: `/tmp/foreman-drive-smoke.WHk3Ey/scratch/builds/smoke-1/loop.md`.

```text
launch.py prepare smoke-1 --name smoke-1 --branch feat/smoke-1
launch.py worker briefer smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 agent {briefer, pi, fixture/model, t31}
loop_record.py runner smoke-1 result {briefer, written}
launch.py fill smoke-1 --from …
launch.py start smoke-1
launch.py review-start smoke-1
launch.py worker reviewer smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 agent {reviewer, pi, fixture/model, t32}
validate_result.py verdict …/review.md
loop_record.py runner smoke-1 result {reviewer, pass}
loop_record.py stage smoke-1 --to publish … --foreman t58v … --review-result pass …
launch.py worker writer smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 agent {writer, pi, fixture/model, t33}
loop_record.py runner smoke-1 result {writer, pr-written}
closeout.py publish smoke-1 --title Smoke --gate mix precommit
closeout.py approved smoke-1
gh pr merge 7 --merge --repo example/foreman-smoke --match-head-commit f07cafdff2c59f630393975a0764c7f2c8ec9d34
sync-main.py .
closeout.py install smoke-1
launch.py worker writer smoke-1 --round 2 --packet …
loop_record.py runner smoke-1 agent {writer, pi, fixture/model, t34}
loop_record.py runner smoke-1 result {writer, evidence-written}
closeout.py retire smoke-1 --close Scratch evidence verified.
launch.py worker follow-up smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 agent {follow-up, pi, fixture/model, t35}
loop_record.py runner smoke-1 result {follow-up, complete}
```

All nine stage records name `t58v` and `end` appears once. This and the full runner test show the scratch portion of acceptance 15. Real Go and Approve, the owner's gates on a real build, the production reviewer's token usage, and production worker fallback selection remain unverified.

For acceptance 16, changed only `harness.model` in a scratch copy of `factory/workers/reviewer/worker.md` from `anthropic/claude-opus-5-5` to `openai-codex/gpt-6.2-sol`. Ran the real `launch.py worker reviewer fm-0v5.7` once, without a packet. The receipt identified `t579`, Pi, the edited model, round 1, and a 1800-second timeout. `hc get t579 --json` showed `env pi --model openai-codex/gpt-6.2-sol --thinking high -e …`, parent `t56j`, `runner.worker=reviewer`, `runner.round=1`, and `scratch=1`. The scratch-local wrapper only prepended `--label scratch=1` to `hc run`; `launch.py worker` cannot add that label itself. The wrapper was on PATH only for that call.

Probe `t579` and scratch release runs `t57g` and `t58v` were killed and removed. Gate `t589` is finished and retained for coordinator close-out. No other agents were started.

## Script contracts and gaps

- `launch.py prepare T --name N --branch B` creates the loop, branch, worktree and brief; `fill T --from PATH` validates every fill before writing; `start T` returns a terminal only after native startup, with exit 1 for an unconfirmed attempt and exit 2 for refusal. `go` combines the operations and is not used. `review-start T` logs review before the reviewer. `round T --from PATH [--sent-back]` owns the next builder round and the `stuckReview` model policy.
- `launch.py worker WORKER T --round N --packet PATH` returns `address`, `worker`, `harness`, `model`, `round`, and `timeout_seconds`. Reasoning comes from the worker file and is proved by `hc get`, not a decision-23 field.
- `loop_record.py runner T agent|result JSON` writes the exact decision-23 schema. `loop_record.py stage T --to publish --reason R --evidence E --foreman ADDRESS --head SHA --review-result pass --review-evidence PATH` records review-to-publish. Scratch probe of `loop_record.py update demo-1 --coordinator t76`: fill under the new address first refused with `ticket or coordinator mismatch`; update returned 0 and appended `Switch coordinator: t76`; fill and start then succeeded, printing `t9`, with no second prepare.
- `validate_result.py verdict PATH` prints validated verdict JSON. Foreman checks ticket, base, round and reviewer identity, then compares the reviewed SHA with the current branch and the reviewer input SHA.
- `closeout.py publish T --title TITLE --gate CMD` reads canonical `pr.md`, accepts repeated gates, and logs merge-approval when the PR is open. Failure classification uses `failed at gates` and `failed at merge` diagnostics; these are not a typed error protocol. `approved T` prints an approval line and one pinned merge command. `regate T --gate CMD` trial-merges without moving the PR head; a successful command is pass, and a failed trial with a gate log or conflict is fail. Unknown and refused outputs do not authorize retry.
- `sync-main.py .`, then `closeout.py install T` verify the real merged checkout and run the declared installer if present. `retire T --close EVIDENCE` verifies the merge, logs close-out and end, and may emit `finished_epic ID: …`. `records --ticket ID --title TITLE` publishes records for that epic. The separate records-only approval/integration job is not implemented or verified by this build.
- Row 29, `merging + merge_failed [clear and regate_passes] → merging / regate(), approved()`, schedules regate after its own result is needed. Row 30, `merging + merge_failed [clear and regate_fails] → reviewing / log_review(), start_reviewer()`, has no regate effect. Per coordinator decision, one guarded probe supplies the fact and satisfies row 29's `regate()` when selected. The generated rows are unchanged. The exact-order regate test checks no second probe.

## Unavailable effects and guards

- `fm-0v5.8`: `start_answerer`, `relay_answer`.
- `fm-0v5.9`: `log_end`, `retire_keep`, `log_hold`, `docket_hold`, `start_recovery`, `docket_release`, `log_recovery`, `wait`. The runner prints a local HOLD and stops; it does not claim a Docket hold or launch recovery.
- `fm-0v5.10`: `start_presenter_for_images`, `start_mockup_reviewer`, `retire_design_round`, `start_design_question_writer`, `launch_round` (design/try-it), `start_build_briefer`, `launch_design_round`, `log_try_it`, `start_presenter`, design variants of `launch_prepare`, `launch_fill`, `launch_start`, and the try-it variant of `log_publish`.
- There is no new unimplemented pure guard. Pick/design facts for `visible_and_not_picked` and `not_visible_or_picked_or_specified`, and recovery target facts for `return_to_or_edge`/its replacement, depend on fm-0v5.10 and fm-0v5.9 respectively.

## Review findings

- **Standards:** No generated rows changed. Effect results and stale-review continuations go through the runner; branch transitions still go through the table. Fixed a replay bug in which a reviewer receipt from the previous stage could satisfy a later review. `drive.ex` is large; the integration and packet responsibilities are separated, but further changes should split by job rather than add another generic executor. No remaining formatting or warning findings.
- **Spec:** The scratch nonvisual flow and final gate pass. The seam table lists what still lacks red or variant coverage. Restart is demonstrated at review/merge-approval and at a recorded failed launch, not for every interruption between a script's side effect and its receipt. The production rollout and typed records-only merge job remain unverified/outside this slice. Verdict: not ready to close the ticket.
- **Risk:** The safety fact is that Forge merge is called only with the printed line for the current approved head, after a fresh approval read and through `Foreman.Command`. Proof level 5 against the stub Forge (release smoke) and level 4 for rejecting a different pin and for one regate per failed merge (runner tests). The real Forge and owner gates were not exercised. Important skills follow-up: `closeout.py:56–75` launches gates in a new OS session, so a hard timeout killing the *outer* `Foreman.Command` process group does not prove that the inner gate group stopped. Normal gate timeouts are owned by `closeout.py`; the runner treats an outer timeout as `result-unknown` and does not replay. Before a live rollout, probe outer cancellation of a hanging nested gate in a scratch checkout and resolve any surviving process. Also add scratch-release tests for mid-effect restart and the failure cases listed above. No product-design or browser behavior was reviewed.
