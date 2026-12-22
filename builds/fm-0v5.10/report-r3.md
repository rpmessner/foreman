# fm-0v5.10 round 3: partial acceptance

First merged local main `1d127017cd49ffae9c4a51c5220810bb3901835e` (fm-0v5.19) into `644e00ae73922def13003b3ead3d76cc4e33491c` as `16c8adb229a874e66d97207633d82a8a565b4875`. After the three suites, merged local main `89724b677a06f1942ec31b8dbc768cd9a71e3340` (also fm-0v5.17 and fm-0v5.15). Final tip: `53589ca91b59b55a85951bf194a1db42e7fe77a8`. Neither main ref contained fm-0v5.9. This round did not fetch, push, open a pull request, drive a live repo, or start a real agent.

## What changed

- `Drive.reported/3` still uses main's two reported-build rows. A successful no-review lookup needs explicit `visible: false` to start the direct-path writer. A visible ticket takes the review row even when routing says no review. A passing visible review starts the try-it presenter, not a PR writer.
- `Records` reconstructs the stock stage and design substate first, applies main's `internal_state/3` second, then reads facts for the resulting state. `internal_state/3` recognizes a publish-writer receipt during `build` as the direct path. Otherwise it applies the question overlay to eligible states, keeping `asked` and `return_to: :designing` across restart. `try-it` and `try-it → publish` are separate records; neither is treated as the direct path.
- Main's shared PR-writer helper takes no review document on the direct path. The reviewed path passes the reviewer result. The direct path checks fresh routing and visibility when the writer finishes and emits `no_row` if it can no longer skip. The visible path separately requires a current-head try-it receipt to publish.
- The merge exposed a real Docket shape bug in this ticket. `Design.ticket/3` now verifies `docket show T --json` against the requested ID and accepts only `no`, `yes`, or `specified`. Initial design, completed product review, and publication use that contract. A missing, null, or unknown classification cannot authorize launch or publish. Initial `specified` also requires an owner quote. The briefer packet reuses the verified show record rather than issuing a second lookup just to quote it.
- The generated table, model, replay, tally, and skills pin `07ac1ce` match final merged main. No ticket or generated file differs from `89724b6`. Main's `Drive.build_slug/1` and strict stub launcher are unchanged. The one `@tag timeout: 150_000` on the existing select-to-end test remains.

## Observed Docket records

Read-only projections from the real main checkout. `docket ls --json` does not carry either visibility field; `docket show fm-0v5.10 --json` does:

```json
{"id":"fm-0v5.10","status":"in_progress","labels":[],"has_visual":false,"has_visual_quote":false}
{"id":"fm-0v5.10","status":"in_progress","labels":[],"visual":"no","visual_quote":null}
```

The first line uses `has(...)` to distinguish an absent key from a null value. The fixtures now omit both fields on `ls` rows. They supply `show` separately, including the classified-visible and absent-classification cases.

## Red and green

Focused red `t5tk`, seed 393869: 5 tests, 5 failures. The focused green run in `t5tm`, seed 533140, passed all 8 tests with warnings treated as errors.

| Check | Red result | Green result |
| --- | --- | --- |
| `a granted visible ticket starts mockups, never a product build` | With a real-shaped `ls` row, the briefer packet lacked `Design round: mockups only`. | Verified show supplies `yes`; the confirmed launch reaches `designing`, not `building`. |
| `a prepared brief cannot launch a product build without a Docket visibility classification` | With an absent `visual` field on `show`, the runner reached `:launching`. | It holds and never calls `fill` or `start`. |
| `a visible reported build reviews and enters try-it even when routing says no review` | It selected review, but the pass reached `:held` instead of `:trying` because the old verdict path read `ls`. | It starts reviewer then presenter. No PR writer starts. |
| `a visible ticket cannot publish from a writer result without a matching try-it` | The old writer check reached `:publishing` instead of holding. | Fresh show returns visible; no `closeout.py publish` runs. |
| `restart keeps the nonvisible skip-path writer distinct from a try-it publish` | A deliberate reconstruction mutation reached `:held`, not `:writing_pr`. | The runner reattaches to the direct-path writer, rechecks permission, and publishes once without launching a reviewer or presenter. |

The round 1 rule 5 and 6 tests remain in the suite. Earlier observed reds: missing presenter launch on mockup captures; `:design_pick` instead of `:rebriefing` on a valid pick; `:held` instead of `:designing` on a revision request; wrong picked or specified fills reached launch when the guard was removed; `:held` instead of `:trying` on a visible pass or instead of `:building` after a failed or stale try-it; publication did not name a corrected head; dropping a presenter receipt lost the design wait on restart; dropping the fresh mode, park, or coordinator check entered a hold rather than leaving the review untouched. Round 2's `a design question pauses captures across restart and returns to designing with a stubbed relay` remains green in the focused run. Its real intake reaches `asked`; only the test stub relays an injected answer.

## Remaining dispatch and table gaps

These describe the compiled graph and the runner adapters in this round. Skills `b2dfd46` and fm-0v5.20 are out of scope here.

- **Row 7, sk-xr6.50.** The pinned row retires the prototype before starting the pictured-question writer. `closeout.py check_retire` requires verified pins and an open or answered pictured question for each ticket. The writer drafts the question but does not file it. The runner records the pass and stops without retiring or calling `--discard-design-branch`. The later three-step row and its filing adapter are not enabled here.
- **Row 8, sk-xr6.53.** `launch.py round T --from FILE` carries the mockup Design line into the round. The resumed `start` calls `check_approval` with `launching=false`, which refused `Design round: mockups only` in the round 1 read-only validator probe. This runner uses the prescribed command and stops on refusal. No Elixir workaround.
- **Rows 10–12, sk-xr6.52.** A revision uses `go --from` with recorded mockup fills. The split picked-build path uses `prepare`, `fill`, and `start` after retirement. In the old contract, only combined `go --from` takes ranked after-pick admission before preparation, while split `start` may refuse admission. `prepare` also drops earlier runner receipts when it rewrites the loop. The runner neither invents missing fills nor repeats ambiguous preparation. The later `prepare --from` is not wired in this round.
- **Row 22, sk-xr6.51.** Row 18 starts the PR writer. Row 22 only logs publish, so a successful visible try-it waits in `writing_pr` until the existing timeout. No hidden writer start was added. Row 31's preexisting installation adapter starts the close-out writer and was not changed.
- **Naming is no longer a gap.** The second merge includes fm-0v5.17. Initial preparation uses `<ticket id>-<slug>` from `Drive.build_slug/1`; the strict launcher stub checks it. The merged visible fixture expects `demo-1-mockup-layout`, and the release uses `smoke-1-build`. The picked relaunch still reuses the recorded valid name.

## Script and record contracts

- `docket ready --go --json` identifies the ticket, Go, `pickup`, and `why`, and reports `pulls_checked`. `capacity --json` can grant `design_round`; on the older capacity shape the runner requires a confirmed available slot. Allowed `needs_design` reasons are `missing`, `incomplete`, and `not_approved`; pending questions do not qualify. `docket repo review-routing --json` returns `needs_review` as a boolean. A skip needs a known `false` for both review routing and visibility.
- `docket ls --json` is the ticket roster. `docket show T --json` carries `id`, `visual`, `visual_quote`, and `labels`. `question ls --json` carries `id`, `ticket`, `kind`, `status`, and `supersedes`. `question show ID --json` confirms `design_approved`, the 64-digit `proposal`, and `approved_option` matching the single `answer.pick`. A single unpictured pick in `design_options` requests revision. The runner never supplies an owner choice.
- `launch.py prepare T --name N --branch B`, `fill T --from FILE`, and `start T` own preparation, fills validation, and native launch confirmation. The fills carry the exact `## Design` line. `prepare --design` is for `--self`; `launch.py design` is not used to relaunch. `go --from` starts the next mockup round, `round --from` consumes a `## This round` file, and `review-start T` enters product review. Launch owns slots and model selection.
- `launch.py worker WORKER T --round N --packet PATH` returns worker, address, harness, model, round, and timeout. The runner reads native `hc get --json` status and consumes results after the turn ends. `[T question] ...` feeds question intake. `[T images] ...` wakes the reader; the pack and captures come from `evidence/design-pack.md` and `.pi/design/T/OPTION/FILE.png`. The image presenter writes pinned `Image: URL` lines and is asked to return the asset SHA to the builder. `validate_result.py verdict PATH` validates review syntax; the runner checks ticket, base, round, reviewer, and current head.
- `loop_record.py runner T agent|result JSON` keeps starts and outcomes. Review exit to `try-it` has `--head`, `--review-result pass`, and `--review-evidence`. The try-it result has `Outcome: presented` or `Outcome: try_failed`, `Head: SHA`, a blank line, and evidence. A successful `--to publish` stage entry names that head and the presenter result path. The direct path has a publish-writer receipt in `build` and no try-it result to restore. There is no new Docket or loop schema.

## Review findings

- **Standards:** The existing generated table owns the routing and state transitions. The merge keeps the staged writer and reconstruction helpers. Verified visibility comes from one decoder rather than multiple defaults. No changes to the generated files, pin, model, replay, or tickets beyond their import from main. No Important finding remains in the resolved diff.
- **Spec:** Fixed the real roster-versus-show defect for selection into design, review exit, and publish authorization. Visible and nonvisible report tests check both sides of the new routing boundary. The question test still proves the pause in real scratch intake and uses a stub only for the answer. The round 1 minor job-tag and capture-mtime choices were not changed.
- **Risk:** The previous fallback could treat absence as nonvisual at launch or accept a visible PR without try-it. The real-shaped red tests caught both, and green checks no effect reaches the relevant stub. The mixed restart test rejects a direct writer interpreted as try-it. Live scripts, arbitrary interruption between effects and receipts, and real relay remain unproved.

## Unavailable effects and guards

- `fm-0v5.10` and skills: `retire_design_round`, `start_design_question_writer`. Row 22 does not schedule the otherwise implemented `start_pr_writer`.
- `fm-0v5.8`: `relay_answer` and validated finished-answerer outcomes. `start_answerer` and question intake are available. A real answer still stops without relay.
- `fm-0v5.9`: `log_end`, `retire_keep`, `log_hold`, `docket_hold`, `start_recovery`, `docket_release`, `log_recovery`, and `wait`. Those durable effects were not in the main commit merged here.
- No new pure guard is unavailable. Visibility and picked facts are verified. Recovery data for `return_to_only` remains fm-0v5.9 work.

## Final verification

The three full runs in `t5tp` passed on `16c8adb` before the follow-up naming merge, all with `--warnings-as-errors`:

```text
mix test --max-cases 4   # seed 793097: 198 tests, 0 failures
mix test --max-cases 4   # seed 635628: 198 tests, 0 failures
mix test --max-cases 1   # seed 5085: 198 tests, 0 failures
```

After merging `89724b6`, the focused naming and visual-routing checks passed in `t5wc`: 9 tests, 0 failures, seed 491700. The production release built from `53589ca` in `t5wm`. The smoke and final recorded gate use that final tip.

The two scratch release checkpoints exited 0. The first ran from selection to the row 7 hold. The second began from a separate already-retired prototype with a stub owner pick. Its review-routing response explicitly said `needs_review: false`; its Docket show response said `visual: yes`. It reached review and try-it, then waited in `writing_pr` without starting a writer.

```text
20:25:48 scratch smoke-1 start → select (go_ready)
20:25:48 scratch smoke-1 select → prepare (go_ready)
20:25:58 scratch smoke-1 prepare → design (started)
20:26:04 scratch smoke-1 AGENT presenter fake-presenter
20:26:12 scratch smoke-1 AGENT reviewer fake-reviewer
20:26:16 scratch smoke-1 HOLD missing-rule: skills gap: retire --design-round requires an open or answered design question; the table retires first and the writer only drafts
```

```text
20:25:52 scratch smoke-1 AGENT briefer fake-briefer
20:26:03 scratch smoke-1 design → build (started)
20:26:11 scratch smoke-1 build → review (reported)
20:26:19 scratch smoke-1 review → try-it (verdict_pass)
20:26:23 scratch smoke-1 try-it → publish (presented)
checkpoint: writing_pr
```

The command order below omits repeated reads, packet paths, and receipt JSON details. Full call logs: `/tmp/foreman-visual-smoke.zWiuHsZ0/design-r3/scratch/calls` and `/tmp/foreman-visual-smoke.zWiuHsZ0/picked-r3/scratch/calls`.

```text
# Design checkpoint
launch.py prepare smoke-1 --name smoke-1-build --branch feat/smoke-1
docket show smoke-1 --json
launch.py worker briefer smoke-1 --round 1 --packet …
launch.py fill smoke-1 --from …
launch.py start smoke-1
launch.py worker presenter smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 result {presenter, images-published}
launch.py worker reviewer smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 result {reviewer, pass}

# Picked checkpoint
docket question show smoke-q-pick --json
launch.py worker briefer smoke-1 --round 1 --packet …
launch.py prepare smoke-1 --name smoke-1-build --branch feat/smoke-1
launch.py fill smoke-1 --from …
launch.py start smoke-1
docket repo review-routing --json
docket show smoke-1 --json
launch.py review-start smoke-1
launch.py worker reviewer smoke-1 --round 1 --packet …
loop_record.py stage smoke-1 --to try-it … --head f6924f942b20fbcf6de012913126e091658de733 --review-result pass …
launch.py worker presenter smoke-1 --round 1 --packet …
loop_record.py stage smoke-1 --to publish … --evidence head f6924f942b20fbcf6de012913126e091658de733; …
```

Scratch terminals `t5wn` and `t5wp` were killed and removed. Offline `docket check` in the main checkout returned `valid: true`, no errors. `git diff --check 89724b6...HEAD` passed and the worktree is clean.

The final gate terminal `t5wq` exited 0. Exact gate list: `mix precommit`. The terminal ran `python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.10 --gate 'mix precommit'` from the main checkout, under `nice -n 19` with `ERL_FLAGS='+S 2:2'`, `FOREMAN_SKILLS_CHECKOUT` pointing to the skills checkout, and `HOUSE_GUARD_CHECK_FILE` pointing to its pi checker. `builds/fm-0v5.10/gates.json` records exit 0 at base `89724b677a06f1942ec31b8dbc768cd9a71e3340` and tip `53589ca91b59b55a85951bf194a1db42e7fe77a8`.

```text
check_gate fm-0v5.10: ok
gates feat/fm-0v5.10-design-tryit: ok
```

Finished terminals retained for coordinator close-out: `t5tk`, `t5tm`, `t5tp`, `t5wc`, `t5wm`, and `t5wq`.

## Not verified

- Real pinned images in front of the owner, an actual preview and recording, a real pictured question or owner pick, or a visible build through end. The pinned stops remain.
- A real answer returning a design round to `designing`. Only the test effects seam relays an injected answer.
- Real resumed mockup launch, ranked after-pick admission in the split path, or live drive. The known skills contract gaps and later pin bump are outside this merge.
- Automatic recovery from arbitrary command or process failure between an effect and its receipt. Stable-record restart checks do not establish rollback.
