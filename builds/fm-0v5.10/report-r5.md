# fm-0v5.10 round 5

Commit `cf7646dcc2b721d3bebd787a33245a2e3826f809` on `feat/fm-0v5.10-design-question-tryit`, against `a154116c8c94da98bea0285d4307d7e7fd652c35`.

## What changed

A passing mockup review starts the pictured-question writer. Dispatch validates the draft against the reviewed report, files the question, and returns its ID. Foreman reads that question back from Docket before it runs `retire --design-round`. It waits for the owner's pick after retirement. After a pick, `prepare --from` admits the real fills and gets the `after_pick` slot that `start` redeems. Foreman does not answer the question or pick a design.

A visible product build starts the PR writer only after a successful try-it for the current head. The writer receives the presenter evidence. If the head changes after try-it, Foreman uses `routing_requires_review` and requires a new review and try-it before publish. A failed or stale result while still in `trying` launches one fix round instead. The direct-path review waiver and the exact closeout refusal for missing review use the same existing route-back row.

No changes to the generated table, pin, ticket files, answer relay, hold interpreter, or research close-out. No push, PR, or merge ran against a real repo.

## Effects and dispatch probes

The compiled skills pin is `1c66e6fbb3940e5b1cd1f5000d3ee5c1ef4de67d`. The real-script probes ran against skills main at `9f532f24e527a72b6d50d1e93d2c42bb62af9f98`, with temporary repos and stubs for external services.

| Effects | Status and evidence |
| --- | --- |
| `launch_prepare`, `start_briefer`, `launch_fill`, `launch_start`, `start_presenter_for_images`, `start_mockup_reviewer` | Wired. The release ran the initial mockup launch, presenter, and reviewer in order. No product launch preceded the pick. |
| `start_design_question_writer` | Wired. The real `LaunchTest.test_each_registered_worker_starts_with_its_tier` exercised `launch.py worker writer`. The packet names the current head, the report, the pinned image list, the verdict, and the JSON draft path. |
| `file_design_question` | Wired through `file-design-question.py T --draft DRAFT --report REPORT`, with `--supersedes ID` on a revision. The probe suite `test_file_design_question` verified ordered pins, open confirmation, refusal before filing for invalid images, and reuse of an exact draft. Foreman does not rely on reuse after an unknown attempt. |
| `retire_design_round` | Wired through `closeout.py retire T --design-round`. `FactoryStageTest.test_design_round_retire_leaves_the_stage_at_design` ran the real command in scratch. The attempt and completion are separate receipts. Completion requires exit 0, the expected retiring tip, and an absent worktree. |
| `start_build_briefer`, picked `launch_prepare`, `launch_fill`, `launch_start` | Wired. `test_prepare_real_build_preserves_design_runner_receipts_in_order`, `test_split_real_build_after_pick_takes_ranked_slot_before_prepare`, and `test_split_enforced_after_pick_redeems_at_start_not_prepare` ran the real split commands. A waiting ask did not change the loop. A granted ask permitted `design` to `build` without a second ask. Enforced slots redeemed at `start`, not `prepare`. |
| `launch_design_round`, mockup `launch_round` | Wired. A real scratch `go demo-1 --name demo-1-build --branch feat/demo-1-launch --from FILLS` with a `design_round` grant started `t9`, made no `after_pick` slot call, and logged an allowed `design` to `design` edge. `test_round_starts_after_a_finished_design_round` verified the real mockup findings round. |
| `log_review`, `start_reviewer`, `log_try_it`, `start_presenter`, `log_publish`, `start_pr_writer` | Wired. The release stub log shows the review, the try-it check, the presenter, the accepted evidence, and the PR writer in order. The real `validate_result.py --help` exposes `verdict`, `recovery`, and `answerer` only. The pictured draft uses validation inside the filing command. Foreman checks the presenter's `Outcome`, `Head`, and evidence, and the PR writer's title and body envelope, without inventing validator subcommands. |
| Try-it `launch_round`, `launch_fix_round_with_stuck_review_model_policy`, `launch_sent_back_round`, and route-back `log_review` plus `start_reviewer` | Wired. Failed and stale presentations send one round without starting a writer. The real `test_sent_back_round_returns_from_review_to_build` covered `round --sent-back`. `test_publish_stops_when_routing_errors_even_with_false_output` and `test_publish_rechecks_skipped_review_after_a_moved_base_gate_rerun` exercised the real missing-review refusal. |
| `publish_with_brief_gates`, `print_pr_line` | Wired. `FactoryStageTest.test_prototyping_visible_publish_keeps_review_and_try_it` exercised the real closeout path with external commands stubbed. The Foreman release reached `awaiting_approve` after calling the stub publisher with the recorded gate. |

No named effect in these single-ticket rows remains unavailable because of a skills contract. Missing proof, an unconfirmed attempt, and a script refusal still stop the path. `loop.md` records the design writer and the filing and retirement attempts, so a restart does not repeat them. The existing table and hold machinery choose the next action.

## Red and green evidence

| Seam in `test/foreman/runner_test.exs` | Observed red |
| --- | --- |
| Mockup pass starts the writer, files once, retires once, and waits across restarts | `t76n`: expected `:writing_design_question`, got `:held` with `{:not_implemented, :start_design_question_writer}`. |
| The retired round's owner pick supplies the real fills to the split launcher | `t76m`: expected `:relaunching`, got `:held`; the runtime called `prepare` without the `--from` required by the fixture. |
| Current try-it starts the writer, whose result reaches publish | Seed `239790`: expected `:writing_pr`, got `:held` with `{:not_implemented, :start_pr_writer}`. |
| A changed head after accepted try-it returns to review and demands a new try-it | `t76r`: expected `:reviewing`, got `:held`; the previous observation emitted `no_row` for the changed head. |
| Closeout's missing-review response takes the route-back row | `t76s`: expected `:reviewing`, got `:publishing`; the old adapter classified the refusal as a generic gate failure. |

`t76v`, seed `745670`: 10 focused tests, 0 failures. The focused run included both interrupted design attempt cases. Each rebuilt a durable `result-unknown` hold, started one recovery worker, and issued no filing or retirement command. The failed and stale try-it tests also assert no writer launch. Their original reds are in `report-r4.md` (held instead of returning to `building`).

## Release call log

The production release ran in Herdr terminal `t773` at the final commit. It reached `design_pick`, stayed there for a second poll, consumed a stubbed owner answer, and reached `awaiting_approve` with the stub PR. Driver: `/tmp/foreman-r5-smoke.utBJr2XJ/smoke.exs`. Full call log: `/tmp/foreman-r5-final.AxUpHRj1/scratch/calls`. Below, `$B` is `scratch/builds/smoke-1` beneath that directory and `$H` is `8f6040ec16702f2de4afb520b8f14f9b4ef7d204`.

```text
launch.py prepare smoke-1 --name smoke-1-build --branch feat/smoke-1
launch.py worker briefer smoke-1 --round 1 --packet $B/evidence/runner-briefer-1.md
launch.py fill smoke-1 --from $B/evidence/runner-briefer-1-result.md
launch.py start smoke-1
launch.py worker presenter smoke-1 --round 1 --packet $B/evidence/runner-presenter-1.md
launch.py worker reviewer smoke-1 --round 1 --packet $B/evidence/runner-reviewer-1.md
launch.py worker writer smoke-1 --round 1 --packet $B/evidence/runner-writer-1.md
file-design-question.py smoke-1 --draft $B/evidence/runner-writer-1-result.json --report $B/report.md
closeout.py retire smoke-1 --design-round
launch.py worker briefer smoke-1 --round 2 --packet $B/evidence/runner-briefer-2.md
launch.py prepare smoke-1 --name smoke-1-build --branch feat/smoke-1 --from $B/evidence/runner-briefer-2-result.md
launch.py fill smoke-1 --from $B/evidence/runner-briefer-2-result.md
launch.py start smoke-1
launch.py review-start smoke-1
launch.py worker reviewer smoke-1 --round 2 --packet $B/evidence/runner-reviewer-2.md
loop_record.py stage smoke-1 --to try-it --reason review passed; preparing try-it --evidence head $H --foreman t773 --head $H --review-result pass --review-evidence $B/review-r2.md
launch.py worker presenter smoke-1 --round 2 --packet $B/evidence/runner-presenter-2.md
loop_record.py stage smoke-1 --to publish --reason try-it presented --evidence head $H; $B/evidence/runner-presenter-2-result.md --foreman t773
launch.py worker writer smoke-1 --round 2 --packet $B/evidence/runner-writer-2.md
closeout.py publish smoke-1 --title Scratch --gate mix precommit
```

## Review findings

- **Standards.** No open findings. I removed a duplicate writer-receipt matcher during review. The state-machine skeleton is unchanged: the adapter reads receipts, emits events, and runs the table's effects in order. The closeout routing refusal returns to the table rather than setting the next state in the adapter.
- **Spec.** No open findings for the ticket. The split launcher supplies the picked fills before slot admission. The owner-question effect cannot retire before the verified Docket readback. The visible flow cannot publish without the current try-it receipt. Grouped design and live owner interaction were outside the scratch run.
- **Risk.** No open Critical or Important findings. The load-bearing facts are that an attempted filing or retirement cannot authorize a second call, and prior try-it evidence cannot authorize publishing a new head. The restart and route-back tests exercise both facts through the runner. This does not prove crash atomicity across external services.

## Final verification

- Parallel `nice -n 19 mix test --max-cases 4 --warnings-as-errors`, `t76y`, seed `47960`: 288 tests, 0 failures. The tested tree is the committed tree; no files changed between the run and commit.
- Parallel suite inside `mix precommit`, `t770`: pass. `ERL_FLAGS='+S 2:2'` bounds the default ExUnit concurrency. The alias also checked formatting, compilation with warnings as errors, the generated table, and the model.
- Serial `nice -n 19 mix test --max-cases 1 --warnings-as-errors`, `t771`, seed `243994`: 288 tests, 0 failures.
- `MIX_ENV=prod nice -n 19 mix release foreman --overwrite`, `t772`: pass. The final release scratch run, `t773`, exited 0.
- Main-checkout `docket check --json`: `valid: true`, no errors. `git diff --check` against the brief base passed and the worktree is clean.

The recorded gate list is `mix precommit`. In `t770`, from `~/dev/utils/foreman`:

```bash
ERL_FLAGS='+S 2:2' FOREMAN_SKILLS_CHECKOUT="$HOME/dev/utils/skills" \
  HOUSE_GUARD_CHECK_FILE="$HOME/dev/utils/skills/pi/house-guard/check-file.py" \
  nice -n 19 python3 "$HOME/dev/utils/skills/skills/dispatch/scripts/closeout.py" \
  gate fm-0v5.10 --gate 'mix precommit'
```

```text
check_gate fm-0v5.10: ok
gates feat/fm-0v5.10-design-question-tryit: ok
```

`builds/fm-0v5.10/gates.json` records exit 0 for base `a154116c8c94da98bea0285d4307d7e7fd652c35` and head `cf7646dcc2b721d3bebd787a33245a2e3826f809`.

Finished Herdr terminals for coordinator close-out: `t76m`, `t76n`, `t76p`, `t76q`, `t76r`, `t76s`, `t76v`, `t76w`, `t76x`, `t76y`, `t770`, `t771`, `t772`, and `t773`. No live preview or agent session was started.

## Not verified

No live owner question or pick, real `pr-assets` publication, browser preview or recording, or real PR publication. The real dispatch probes used scratch repositories and stubbed outside services; the end-to-end release run used stub dispatch scripts. Power-loss behavior and concurrent manual edits to dispatch records were not tested.
