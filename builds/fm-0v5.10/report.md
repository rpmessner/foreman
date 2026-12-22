# fm-0v5.10 partial acceptance

Commit `457baf4d7275610a71ef9621a31f689a0320ef67`, based on `932d5e4827acf0b8ea86d41c6b7658d2fce43ddd`. This is the coordinator-approved narrower slice. Do not close the ticket or turn on drive for a live repo. No real agent, preview, design question, Forge request, push, or merge ran.

## What changed

- The drive runner accepts a design-round slot. Its briefer receives the exact mockup, owner-specified, or picked Design line. The runner checks those fills and selects the generated start row from the confirmed launch stage and Docket facts.
- It starts a presenter from the design pack and named PNGs, then checks the pinned paths and starts mockup review when the prototype report is ready and the build terminal has stopped. Image notices wake the poller. The runner reads the file paths from the recorded worktree instead of trusting the notice body.
- It resumes an already-retired design from Docket. An open question does not advance. A pick supplies the question ID, proposal, and option to the briefer and to `prepare`, `fill`, and `start`. A request for revision can start another design round from recorded mockup fills. The runner neither files nor answers a design question.
- A passing visible review logs try-it before starting the presenter. A failed or stale result sends a build round. A current result logs `try-it → publish`; no PR writer starts on that row. The publish adapter also checks that a visible build's accepted try-it and writer still name the current head.
- The runner records worker starts and results through `loop_record.py runner`. It reconstructs the design and try-it waits from the loop, agent receipts, files, and native Herdr status. No state file, changes to the generated rows, `factory.pin`, or `tickets/`.

## Blocking contract gaps

1. **Row 7, design retirement and question.** The pinned row runs `retire_design_round` before `start_design_question_writer`. `closeout.py:check_retire` requires verified images and an open or answered design question for each ticket before `retire --design-round`. The `writer` worker writes a pictured question draft and explicitly does not publish or file it. Both effects return the same named skills-gap refusal. No retire command runs, and the verdict still gets a result receipt. Do not use `--discard-design-branch`: it skips both proofs. The smallest safe skills change is to start the draft writer first, add a continuation that files the validated pictured question through dispatch, then retire after the filed question is confirmed. Foreman can adopt the resulting rows and script in a later round.
2. **Row 8, design findings.** The adapter calls `launch.py round T --from FILE`. `prepare_round` carries the recorded mockup line into the round brief. `start` calls `check_approval(... launching=not resuming)`, but `check_approval` recognizes `Design round: mockups only` only while `launching` is true. A read-only probe of the real `check_approval` function, with the Docket response stubbed, returned `{}` for a fresh mockup and refused the same resumed mockup with `Design: expected "None: nothing a user sees changes.", "Specified: the owner described the look" or TICKET QUESTION PROPOSAL OPTION; the owner must pick a pictured option on the design question`. The fixture exercises the correct argv and a refusal without replay. Skills needs a mockup-aware resumed-start validation path. No Elixir workaround.
3. **Rows 10–12, after retirement.** `go --from` is the scripted combined launch for a revision; a retired design with no recorded reusable mockup fills stops rather than inventing a brief. Row 11 uses the prescribed separate `prepare`, `fill`, and `start` for an already-retired worktree. Real `prepare` takes the ranked after-pick grant before preparing only under `go --from`; in the split path, `start` still asks for `after_pick` and can refuse. Real `prepare` also rewrites the loop with old stage entries but drops old `Runner:` receipts. The runner does not recreate those receipts in a second store. A restart with no confirmed launch stops rather than repeating preparation blindly. Skills should preserve the receipts and expose ranked after-pick admission to the split path.
4. **Row 22, PR writing.** Row 18 includes `start_pr_writer`, but row 22 only names `log_publish`. After `presented`, the visible build waits in `writing_pr` and takes the existing timeout row if no writer starts. Add `start_pr_writer` to the skills table row and bump the pin. Row 31's existing `install` adapter starts the close-out writer as part of installation; this change does not extend that precedent to row 22 or change row 31.
5. **Initial build naming.** The current real launcher checks `<ticket id>-<slug>` with a kebab-case slug. The base's initial launcher naming shape is unchanged here and the select-to-design stub accepts it. `fm-0v5.17` owns that correction. The picked fixture reuses the already-recorded valid build name.

## Failing tests and what they protect

These are runner tests in `test/foreman/runner_test.exs`. The command was `mix test test/foreman/runner_test.exs:<test line> --max-cases N` with the skills checkout and checker set. A mutation here is a deliberate removal of a check, not a failure on the original base.

| Seam | Test and observed red | Green check |
| --- | --- | --- |
| 1. Rule 5, select and review mockups | `a granted visible ticket starts mockups, never a product build`: `:waiting`, expected `:briefing`. `design captures start a presenter and the stopped prototype report starts mockup review`: presenter argv missing. | The start logs design, not build. Image presentation precedes mockup review; a pass records the verdict then stops at row 7. `mockup findings call the real round form and an explicit launcher refusal stops` checks findings argv and no replay on refusal. |
| 2. Rule 5, owner's decision | `an open pictured question waits; its owner pick supplies the real brief after restart`: `:design_pick`, expected `:rebriefing`. `an owner request for revision launches a new mockup round, not a real brief`: `:held`, expected `:designing`. | Restart while open runs no effect. The pick is copied verbatim, the briefer isn't duplicated, and the split launch runs once. An unpictured owner option starts a new mockup round instead. |
| 3. Rule 5, already picked or specified | `already picked visible work launches directly to build` and `already specified visible work launches directly to build`: with fills validation weakened, mismatched mockup fills reached `:launching` instead of `:held` with `agent-failed`. | Wrong fills cannot run `start`; the exact picked or specified line reaches `building`. |
| 4. Rule 6, current try-it | `a visible review pass starts try-it, then only a current result logs publish`: `:held`, expected `:trying`. `try_failed without try-it proof for the current head sends one round` and `presented without try-it proof for the current head sends one round`: `:held`, expected `:building`. | Working presenter results are ignored until the turn ends. Only a current result logs publish, never a writer start. Older or failed proof sends one round. The clock test reaches the table's timeout. |
| 5. Rule 6, correction after acceptance | `a corrected head after an accepted try-it cannot use its publish receipt`: the old code reported the missing hold effect instead of identifying the changed head. | The new head cannot use the previous try-it. The runner names the need to review and try the current head. The pinned table has no automatic `writing_pr → review` correction row. |
| 6. Durable agent receipts | In `design captures start a presenter…`, ignoring the presenter receipt on restart moved to `:held` instead of staying `:designing`. | No duplicate mechanical calls across restart while the presenter is live, while the design question is open, after the briefer starts, or while try-it is active. Polling necessarily repeats read-only observations. New worker starts and consumed results have runner receipts. There is no visible writer start or result to record on the blocked rows. |
| 7. Fresh mode, park, coordinator | `watch`, `park`, and `coordinator observed during visual verdict validation prevents the claimed try-it step`: skipping the claim-time route check gave `:held` instead of `:reviewing`. | Each fixture changes the route or mode during verdict validation. The claim does not alter the loop or call a dispatch effect. Each may-act command also uses the existing `Drive.clear` check. |

Focused clean run `t5kw`: 14 tests, 0 failures, seed 365553, with warnings treated as errors. The earlier 14-case run `t5k5` had no assertion failures but exited 1 on test-only typing warnings. The clean run superseded it. The proof-strength mutations ran in `t5ks` (seed 264901) and were removed before commit.

## Two release checkpoints

The real Foreman release ran in scratch Herdr terminals using stub dispatch, Docket, and terminal observations. Neither run makes a real image, preview, or recording. The design run stops at row 7. The picked run starts from a separate scratch record of an already-retired prototype and an owner answer; it does not bypass the stop on the first run.

```text
17:21:23 scratch smoke-1 start → select (go_ready)
17:21:23 scratch smoke-1 select → prepare (go_ready)
17:21:37 scratch smoke-1 prepare → design (started)
17:21:46 scratch smoke-1 AGENT presenter fake-presenter
17:21:57 scratch smoke-1 AGENT reviewer fake-reviewer
17:22:03 scratch smoke-1 HOLD missing-rule: skills gap: retire --design-round requires an open or answered design question; the table retires first and the writer only drafts
```

```text
17:21:28 scratch smoke-1 AGENT briefer fake-briefer
17:21:44 scratch smoke-1 design → build (started)
17:21:55 scratch smoke-1 build → review (reported)
17:22:06 scratch smoke-1 AGENT presenter fake-presenter
17:22:06 scratch smoke-1 review → try-it (verdict_pass)
17:22:12 scratch smoke-1 try-it → publish (presented)
checkpoint: writing_pr
```

Mechanical stub log excerpts (packet paths, repeated read commands, and JSON payload details omitted):

```text
# Design checkpoint
launch.py prepare smoke-1 --name smoke-1 --branch feat/smoke-1
launch.py worker briefer smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 agent {briefer}
loop_record.py runner smoke-1 result {briefer, written}
launch.py fill smoke-1 --from …
launch.py start smoke-1
launch.py worker presenter smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 agent {presenter}
loop_record.py runner smoke-1 result {presenter, images-published}
launch.py worker reviewer smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 agent {reviewer}
validate_result.py verdict …/review.md
loop_record.py runner smoke-1 result {reviewer, pass}

# Picked checkpoint
docket question show smoke-q-pick --json
launch.py worker briefer smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 agent {briefer}
loop_record.py runner smoke-1 result {briefer, written}
launch.py prepare smoke-1 --name smoke-1-build --branch feat/smoke-1
launch.py fill smoke-1 --from …
launch.py start smoke-1
launch.py review-start smoke-1
launch.py worker reviewer smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 agent {reviewer}
validate_result.py verdict …/review.md
loop_record.py runner smoke-1 result {reviewer, pass}
loop_record.py stage smoke-1 --to try-it … --review-result pass --review-evidence …/review.md
launch.py worker presenter smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 agent {presenter}
loop_record.py runner smoke-1 result {presenter, presented}
loop_record.py stage smoke-1 --to publish …
```

The final production release built in `t5n4` with `MIX_ENV=prod mix release foreman --overwrite`. Both scratch runs exited 0. Terminals `t5n5` (design) and `t5n6` (pick), and the earlier smoke terminals `t5kn` and `t5kp`, were killed and removed. Script and full logs: `/tmp/foreman-visual-smoke.zWiuHsZ0/smoke.exs` and the `design-final/scratch/calls` and `picked-final/scratch/calls` files under that folder.

## Contracts used by the runner

- `docket ready --go --json`: ticket `id`, `status`, `go` or `go_from`, `pulls_checked`, `pickup`, and `why`. A design-round grant comes from `capacity --json` as `granted[].job: "design_round"`. `needs_design` is admissible only for `missing`, `incomplete`, or `not_approved` with a confirmed slot. Pending questions do not grant a round. Repo mode, park, coordinator, and owner holds use the existing fresh-read dispatch and Docket boundary.
- `docket ls --json` supplies `visual`, `visual_quote`, and `labels`. `docket question ls --json` supplies `id`, `ticket`, `kind`, `status`, and `supersedes`. `question show ID --json` supplies `design_approved`, the 64-digit `proposal`, `approved_option`, and `answer.pick`. A single unpictured option in `design_options` is a request for another mockup round. The runner does not treat a typed guess or old superseded pick as approval.
- `launch.py prepare T --name N --branch B`, `fill T --from FILE`, and `start T` own preparation, fills validation, and native launch confirmation. For visible work the `## Design` fills carry the exact prescribed mockup, specified, or picked line; `--design` on `prepare` is for `--self`. `launch.py design` edits an active build's record and is not used to relaunch. `go T --name N --branch B --from FILE` combines the steps for revision. The `round T --from FILE` input uses `## This round`; `review-start T` enters product review. Dispatch keeps the stage log and owns slot requests, native startup, and model choice.
- `launch.py worker WORKER T --round N --packet PATH` returns `address`, `worker`, `harness`, `model`, `round`, and `timeout_seconds`. The runner reads `hc get --json` and agent deadlines, not terminal text. `[T images] <folder and option/change names>` wakes the read; the discoverable files are `evidence/design-pack.md` and `.pi/design/T/OPTION/FILE.png`. The image presenter returns pinned `Image: URL` lines and is instructed to send the SHA back to the prototype builder. `validate_result.py verdict PATH` parses the review, which the runner binds to ticket, round, base, reviewer, and current head.
- `loop_record.py runner T agent|result JSON` appends decision-23 fields. `loop_record.py stage T --to try-it ... --head SHA --review-result pass --review-evidence PATH` records review exit. The subsequent `--to publish` uses stage evidence with the accepted head and presenter result path. The packet tells the try-it presenter to return `Outcome: presented` or `Outcome: try_failed`, `Head: SHA`, a blank line, and evidence. These are packet instructions, not a change to Docket or the loop JSON schema.

## Review notes

- **Standards.** The generated machine still decides transitions, and the adapters run guarded scripts. Found and fixed path-type checks on reconstructed records, round-file collisions after prepare drops receipts, and Elixir test warnings. The new effect handlers share the existing command and receipt code. No generated changes or unrelated refactors.
- **Spec.** Rules 5 and 6 have scratch tests. Row 7 keeps its two effects unavailable; row 8 delegates and stops on refusal; row 22 does not invent a writer start. The two release checkpoints reflect those limits. Scope excludes browser checks, real owner actions, build naming, questions, holds, and recovery.
- **Risk.** A wrong or stale design line cannot authorize `start`. A stale try-it cannot authorize publish. Runner tests showed both failures with exact scratch argv, and the release confirmed order at the available checkpoints. No end-to-end proof exists for the live dispatch contracts or arbitrary interruption between a script's effect and receipt. The runner stops on known ambiguity instead of replaying. Main moved to `135fe1d` while this build was in progress. The build stays on its brief base; packet and effect changes still need merge-round review where they meet fm-0v5.8 and the newer pin. No changes assume a new `Build.observe` arity.

## Remaining unavailable effects and guards

- `fm-0v5.10` and skills: `retire_design_round`, `start_design_question_writer`. `start_pr_writer` is implemented for row 18, but the pinned row 22 does not schedule it.
- `fm-0v5.8` on this base: `start_answerer`, `relay_answer`.
- `fm-0v5.9`: `log_end`, `retire_keep`, `log_hold`, `docket_hold`, `start_recovery`, `docket_release`, `log_recovery`, `wait`. Until that work lands, Foreman prints its local hold and stops; it does not create a Docket hold or recovery agent.
- No unimplemented pure guard was added. The visible, picked, and specified guards have observed facts behind them. `return_to_only` exists; recovery facts belong to fm-0v5.9.

## Final gate

`t5mb` exited 0. The exact gate list was `mix precommit`. From the main checkout, the terminal ran `python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.10 --gate 'mix precommit'` under `nice -n 19` with `ERL_FLAGS='+S 2:2'`, `FOREMAN_SKILLS_CHECKOUT`, and `HOUSE_GUARD_CHECK_FILE` pointing at the skills checkout and its pi checker. The gate ran against the worktree tip `457baf4d7275610a71ef9621a31f689a0320ef67`; `builds/fm-0v5.10/gates.json` records exit 0 on that tip. Its `base` field names the newer local tracking ref, not a merge into this branch.

```text
check_gate fm-0v5.10: ok
gates feat/fm-0v5.10-design-tryit: ok
```

Offline `docket check` returned `valid: true` and no errors. `git diff --check` passed. `factory.pin`, the generated table and machine docs, and `tickets/` have no diff against the brief base. The separate suite rechecks in `t5nc` both passed, after `mix precommit`:

```text
mix test --max-cases 4 --warnings-as-errors   # seed 679012: 159 tests, 0 failures
mix test --max-cases 1 --warnings-as-errors   # seed 761384: 159 tests, 0 failures
```

Finished terminals retained for coordinator close-out: `t5hy`, `t5k5`, `t5km`, `t5ks`, `t5kw`, `t5mb`, `t5n4`, and `t5nc`. No real agent terminals were started.

## Not verified

- A complete visible build through end, real images in front of the owner, a live preview and recording, and a real pictured question, owner pick, or published PR. The two table gaps prevent the end-to-end path, and the brief excludes real effects.
- A real resumed design fix round or a real split `after_pick` slot admission. The known script conditions above need skills work or a later scratch probe.
- Arbitrary process death between a may-act command and its receipt, especially partial dispatch retirement and the launcher dropping earlier receipts. Stable-record restarts and fail-closed behavior are tested; these windows are not a promise of automatic recovery.
