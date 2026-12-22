# fm-0v5.10 round 2: partial acceptance

Merge commit `325f0da541550cda120b3f9644915aa6c8287f6a` has parents `457baf4d7275610a71ef9621a31f689a0320ef67` and local main `135fe1d14ac00203df4a64b4695c33d0b7bba799`. That was main when the merge began; fm-0v5.9 was not yet in it. Final tip `644e00ae73922def13003b3ead3d76cc4e33491c` adds only a per-test timeout tag. No fetch, push, pull request, live drive, real agent, or owner action ran.

## Merge resolution

- `README.md` describes both the visible path and the distinction between question intake and unavailable answer relay.
- `lib/foreman/runner/drive.ex` keeps the visual observations and effects alongside main's `start_answerer`, :asked observation, and fail-closed `relay_answer`. Main's row 29 runs `approved` only. The retired `regate` effect handler did not come back.
- `lib/foreman/runner/records.ex` reconstructs the underlying design substate first, then applies main's question overlay. An answerer receipt in a design round reconstructs `asked` with `return_to: :designing`. Design observations run only when the build is not `asked`.
- Main's `Build.observe/4`, `QUESTION ignored` lines, watcher catch-up, and skills pin `7257323` remain. The merged tree has no diff from `135fe1d` in the pin, generated table, machine docs, question module, replay module, or `tickets/`. The pin and ticket differences against the original brief base all came from main.

## Questions during design

`a design question pauses captures across restart and returns to designing with a stubbed relay` drives normal intake through `Runner` in a scratch repo. The first poll starts an answerer. After a capture and report appear, the build remains `asked`. It restarts in `asked`, reconstructs `return_to: :designing`, and its call log contains exactly one worker launch, the answerer. No presenter or mockup reviewer starts. The test then injects `answered` at `Build.step/3` and stubs only `relay_answer` at the effects seam. The unchanged table returns to `designing`.

The deliberate integration mutation dropped `designing` from question reconstruction. Red, seed 296323: the restarted build tried to start the presenter and reached `:held` (`result unknown: check presenter for demo-1`) instead of `%{state: :asked, return_to: :designing}`. Green after restoring the composition, seed 389058: 1 test, 0 failures, warnings treated as errors. Production still treats a finished answerer as `no_row` and refuses relay. The test does not implement a return from a real answer.

## Rule 5 and 6 evidence

These red checks were recorded in round 1, then kept in the merged suite. The original report contains the complete test trace.

| Seam | Red check and what the test proves |
| --- | --- |
| 1. Rule 5: start and review mockups | `a granted visible ticket starts mockups, never a product build` stayed `:waiting` instead of `:briefing`. `design captures start a presenter and the stopped prototype report starts mockup review` missed the presenter argv. Green checks the design start, pinned images, then mockup review. A passing verdict records its result and stops at row 7. |
| 2. Rule 5: owner choice | `an open pictured question waits; its owner pick supplies the real brief after restart` stayed `:design_pick` instead of `:rebriefing`. `an owner request for revision launches a new mockup round, not a real brief` reached `:held` instead of `:designing`. Green checks the open wait, exact picked line, and separate mockup revision. |
| 3. Rule 5: already picked or specified | Removing fills validation made the `already picked visible work launches directly to build` and `already specified visible work launches directly to build` tests reach `:launching` on wrong fills rather than hold. The correct line starts the real build. |
| 4. Rule 6: try-it at the current head | `a visible review pass starts try-it, then only a current result logs publish` reached `:held` instead of `:trying`. The explicit `try_failed` and stale `presented` cases reached `:held` instead of `:building`. Green checks presenter launch before any writer, a current result logging publish, and failed or stale results sending one round. |
| 5. Rule 6: head changes after try-it | `a corrected head after an accepted try-it cannot use its publish receipt` failed before the runner could identify the changed head. Green checks no publish and an explicit need to review and try the new head. |
| 6. Worker receipts | Ignoring the mockup presenter receipt on restart in `design captures start a presenter…` gave `:held` rather than `:designing`. Green runs start no second worker and repeat no dispatch effect in stable design, question, picked-brief, and try-it waits. |
| 7. Fresh mode, park, coordinator | Dropping the claim-time check made the `watch`, `park`, and `coordinator observed during visual verdict validation prevents the claimed try-it step` tests reach `:held` rather than stay `:reviewing`. Green checks no effect or loop change after a route or mode change. |

## Skills contract gaps

1. **Row 7, sk-xr6.50.** The row orders `retire_design_round` before `start_design_question_writer`. `closeout.py check_retire` requires verified image pins and an open or answered pictured design question before `retire --design-round`. `factory/workers/writer/worker.md` directs the writer to draft the question and not file it. The runner records the pass verdict then refuses both unavailable effects. `--discard-design-branch` skips the image and question checks and is not used. Skills needs to start the draft writer first, file the validated pictured question through a dispatch step after the writer result, and retire only after the filing is confirmed.
2. **Row 8, sk-xr6.53.** `launch.py round T --from FILE` preserves the recorded mockup line, but resumed `start` calls `check_approval` with `launching=false`. The validator accepts `Design round: mockups only` only when `launching=true`. The round 1 read-only call to the real validator, with Docket stubbed, accepted the fresh case and rejected the resumed mockup line. The adapter sends the prescribed argv and stops on refusal without replay. Skills needs mockup-aware validation on resumed start.
3. **Rows 10–12, sk-xr6.52.** The revision adapter uses `go --from` with the previously recorded mockup fills. Without those fills it stops. An already-retired, picked prototype takes the table's separate `prepare`, `fill`, and `start` steps. Only the combined `go --from` path takes ranked `after_pick` admission before preparing. In the split path, `start` asks for admission and may refuse. `prepare` also rewrites the loop and drops earlier `Runner:` lines. The runner does not recreate them in a second store or repeat preparation after an ambiguous launch. Skills needs to preserve those receipts and expose admission to the split path.
4. **Row 22, sk-xr6.51.** Row 18 names `start_pr_writer`; row 22 only names `log_publish`. A current try-it reaches `writing_pr`, then the existing timeout row if no writer starts. This merge does not add an implicit writer or change row 31's existing `install` adapter, which starts the close-out writer. Skills can add `start_pr_writer` to row 22 and bump the pin.
5. **fm-0v5.17, naming.** The real initial `prepare` requires `<ticket id>-<slug>`. The scratch fixture still accepts the base's initial name form. A picked relaunch reuses the recorded prototype name. No naming change is included here.

## Contracts used

- `docket ready --go --json` identifies `id`, `status`, `go` or `go_from`, `pulls_checked`, `pickup`, and `why`. `capacity --json` grants a `design_round` job. In the older capacity shape, a confirmed available slot is required. The admissible `needs_design` reasons are `missing`, `incomplete`, and `not_approved`, not a pending question. Mode, park, coordinator, and holds use existing fresh reads before effects.
- `docket ls --json` supplies `visual`, `visual_quote`, and `labels`. `question ls --json` supplies `id`, `ticket`, `kind`, `status`, and `supersedes`; `question show ID --json` confirms the current `design_approved`, 64-digit `proposal`, `approved_option`, and single `answer.pick`. A single unpictured option in `design_options` requests revision. Neither an open question nor an old pick authorizes launch.
- `launch.py prepare T --name N --branch B`, `fill T --from FILE`, and `start T` own preparation, validation, and native launch confirmation. The `## Design` fills carry the exact mockup, specified, or picked line. The `--design` option on `prepare` is for `--self`. The `design` verb edits the active build and is not used for relaunch. `go ... --from FILE` starts the next design round; `round T --from FILE` consumes a `## This round` file; `review-start T` enters product review. Launch owns slots and model choice.
- `launch.py worker WORKER T --round N --packet PATH` returns address, worker, harness, model, round, and `timeout_seconds`. The runner observes `hc get --json`, not terminal text. `[T question] ...` is routed by main's question intake; the answerer packet carries approved record paths. `[T images] ...` wakes the poller, which reads `evidence/design-pack.md` and `.pi/design/T/OPTION/FILE.png` from records. The presenter returns pinned `Image: URL` lines and is instructed to send the asset SHA to the builder. `validate_result.py verdict PATH` checks review syntax; the runner checks ticket, base, round, reviewer provenance, and current head.
- `loop_record.py runner T agent|result JSON` writes decision-23 receipts. The review exit to `try-it` records `--head`, `--review-result pass`, and `--review-evidence`; the subsequent `--to publish` records the accepted head and presenter result path in stage evidence. The try-it packet requests `Outcome: presented` or `Outcome: try_failed`, `Head: SHA`, a blank line, and evidence. No Docket or loop JSON schema changed.

## Review findings

- **Standards.** Resolved the three conflicts without adding a state, transition, effect, or new contract. Main's unanswered and ignored-question paths are intact. The two round 1 minor notes still apply: the `inputs` list carries a job tag, and capture freshness uses modification times. Neither fell out of the merge, so neither was changed. `git diff --check 135fe1d...HEAD` passed; the only whitespace finding when comparing the merge index to its first parent was in the imported fm-0v5.8 report, which is unchanged from main.
- **Spec.** The real intake and restart test shows an active question blocks both visual observations. Its return is a stub-only table proof. The supported visible path and the four skills blockers remain the same. No new user-facing design or browser check applies.
- **Risk.** Load-bearing checks are stable-record question reconstruction, exact current pick verification, and try-it acceptance bound to the reviewed head. The new mutation demonstrated the lost question overlay would attempt a presenter launch; the restored code prevents it. Rule 5 and 6 assertions and scratch release checkpoints cover the other boundaries. No Important or Critical finding remains in the resolution.

## Remaining unavailable effects and guards

- `fm-0v5.10` and skills: `retire_design_round` and `start_design_question_writer`. `start_pr_writer` exists for row 18 but row 22 still does not schedule it.
- `fm-0v5.8`: `start_answerer` is available; `relay_answer` and validated answerer outcome handling are not. No production response is sent.
- `fm-0v5.9`: `log_end`, `retire_keep`, `log_hold`, `docket_hold`, `start_recovery`, `docket_release`, `log_recovery`, `wait`. Main at merge start still only prints the local hold for this slice.
- No pure guard is newly unavailable. Visible, picked, and specified facts feed the existing guards. The `return_to_only` guard still depends on recovery data owned by fm-0v5.9.

## Suite timing

The first merged run in `t5q3` (seed 369812) hit the default 60-second ExUnit wrapper in `script-backed scratch build goes from select to end once`, during the merge snapshot. The other 177 tests passed. A timed focused rerun in `t5qw`, with `--timeout 180000 --slowest 1`, passed all the existing stage assertions through end in 66.407 seconds. It did not need a transition or command change. The coordinator reported fm-0v5.9 reproduced 65–83 second runs on plain main with identical stub-call counts and no stalled step. As directed, `644e00a` adds `@tag timeout: 150_000` directly above this test, matching the sibling changes. No runtime timeout or assertion changed.

## Release evidence and final gate

Final tip `644e00ae73922def13003b3ead3d76cc4e33491c`. The three `t5qy` suites exited 0 with warnings treated as errors:

```text
mix test --max-cases 4 --warnings-as-errors   # seed 90083: 178 tests, 0 failures
mix test --max-cases 4 --warnings-as-errors   # seed 813247: 178 tests, 0 failures
mix test --max-cases 1 --warnings-as-errors   # seed 328752: 178 tests, 0 failures
```

`MIX_ENV=prod mix release foreman --overwrite` passed in `t5rw`. Both checkpoints ran the built release in scratch Herdr terminals with stub Docket and dispatch commands. The picked run starts from a separate already-retired prototype record; it does not continue the first run past its hold.

```text
18:45:46 scratch smoke-1 start → select (go_ready)
18:45:46 scratch smoke-1 select → prepare (go_ready)
18:45:54 scratch smoke-1 prepare → design (started)
18:45:58 scratch smoke-1 AGENT presenter fake-presenter
18:46:03 scratch smoke-1 AGENT reviewer fake-reviewer
18:46:07 scratch smoke-1 HOLD missing-rule: skills gap: retire --design-round requires an open or answered design question; the table retires first and the writer only drafts
checkpoint: held
```

```text
18:45:52 scratch smoke-1 AGENT briefer fake-briefer
18:46:00 scratch smoke-1 design → build (started)
18:46:05 scratch smoke-1 build → review (reported)
18:46:12 scratch smoke-1 review → try-it (verdict_pass)
18:46:17 scratch smoke-1 try-it → publish (presented)
checkpoint: writing_pr
```

The stub call logs show the following order. The excerpts omit worker packet paths and most receipt fields. Full logs are `/tmp/foreman-visual-smoke.zWiuHsZ0/design-r2/scratch/calls` and `/tmp/foreman-visual-smoke.zWiuHsZ0/picked-r2/scratch/calls`.

```text
# Design to the row 7 stop
launch.py prepare smoke-1 --name smoke-1 --branch feat/smoke-1
launch.py worker briefer smoke-1 --round 1 --packet …
launch.py fill smoke-1 --from …
launch.py start smoke-1
launch.py worker presenter smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 result {presenter, images-published}
launch.py worker reviewer smoke-1 --round 1 --packet …
validate_result.py verdict …/review.md
loop_record.py runner smoke-1 result {reviewer, pass}

# Picked record to row 22
docket question show smoke-q-pick --json
launch.py worker briefer smoke-1 --round 1 --packet …
launch.py prepare smoke-1 --name smoke-1-build --branch feat/smoke-1
launch.py fill smoke-1 --from …
launch.py start smoke-1
launch.py review-start smoke-1
launch.py worker reviewer smoke-1 --round 1 --packet …
loop_record.py stage smoke-1 --to try-it … --head 6eddbe622e3947f08b2e7745921cb1e41deff465 --review-result pass …
launch.py worker presenter smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 result {presenter, presented}
loop_record.py stage smoke-1 --to publish … --evidence head 6eddbe622e3947f08b2e7745921cb1e41deff465; …
```

Both checkpoints exited 0, and `t5rx` and `t5ry` were killed and removed. `docket check` in the main checkout returned `valid: true`, no errors.

The recorded gate in `t5rz` exited 0. Exact gate list: `mix precommit`. The terminal ran `python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.10 --gate 'mix precommit'` from the main checkout, under `nice -n 19` with `ERL_FLAGS='+S 2:2'`, `FOREMAN_SKILLS_CHECKOUT` set to the skills checkout, and `HOUSE_GUARD_CHECK_FILE` set to its pi checker. `builds/fm-0v5.10/gates.json` records base `135fe1d14ac00203df4a64b4695c33d0b7bba799`, tip `644e00ae73922def13003b3ead3d76cc4e33491c`, and exit 0. The worktree is clean.

```text
check_gate fm-0v5.10: ok
gates feat/fm-0v5.10-design-tryit: ok
```

Finished terminals retained for coordinator close-out: `t5q3`, `t5qw`, `t5qy`, `t5rw`, and `t5rz`. No real agent terminal started.

## Not verified

- A real answer has never returned a design round to `designing`. The new test stubs the relay and injects the answer event; production does neither.
- A real owner seeing pinned images, a live preview and recording, a real pictured question and pick, or a visible build through publish and end. The checkpoints stop at the known table gaps.
- Real resumed mockup launch and ranked split `after_pick` admission were not exercised. The known script conditions remain with skills.
- Arbitrary interruption between a command effect and its receipt, and automatic recovery after partial retirement or lost receipts. Stable-record restart safety is not a claim of rollback.
