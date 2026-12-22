# fm-0v5.10 round 4: partial acceptance

Merged local main `8d79ab58dcb5431b10b915c93174f9ec66542a67` (fm-0v5.9) into `53589ca91b59b55a85951bf194a1db42e7fe77a8`. Merge tip `b3623142d171a73f0df9cb94638fed5db0f63b78`. No fetch, push, PR, real agent, live drive, or real owner effect ran.

## What changed

- `Drive` keeps main's usage-limit observation and hold interpreter alongside the design, pick, and try-it adapters. `Build` still admits owner stops and instructions before ordinary observations, ignores questions and visual events while held, and delegates the chosen recovery row to `Hold`. No `Hold` code or generated row changed in this merge.
- `Records` reconstructs the logged stage and design substate first. It then applies `internal_state/3`: a publish writer during `build` reconstructs the direct path; otherwise the question overlay can reconstruct `asked`. The durable recovery record is applied after those overlays. The active hold supplies `return_to` and suppresses ordinary stage facts; a held build observes recovery or owner release, not a visual step.
- Failures in the visual path now go through the hold row. The unavailable retirement and question-writer pair stops at the first effect; the refusal records `design_review`. A refused mockup findings round also records `design_review`. A refused split relaunch records `rebriefing`. After a successful try-it, the missing writer times out in `writing_pr`, so that is its recorded interrupted state. Each records a Docket hold and one recovery start in scratch. The writer is still not started implicitly after try-it.
- `Hold.return_to/1` maps the record's state name through the generated machine. The recovery packet includes the loop, cause, exact `return_to`, triggering fact, and reason. For an ordinary instruction it also includes the instruction and `instruct.py outcome T ID` guidance. A stopped terminal's screen, if available, is evidence only. The recovery worker is told to investigate, validate its JSON result, and never release the hold itself or take an owner gate. Foreman accepts `resume_at` only when it matches the recorded target. A read-only probe of the real recovery validator accepted `designing`, `trying`, `design_review`, `rebriefing`, and `writing_pr` as declared state names.

## Rule 5 and 6 evidence

| Runner test | Observed red and green proof |
| --- | --- |
| `a granted visible ticket starts mockups, never a product build`; `design captures start a presenter and the stopped prototype report starts mockup review` | `:waiting` instead of `:briefing`, then missing presenter argv in the first round. With real-shaped `ls`, the old packet also lacked the mockup line. Now verified `show` supplies the Design line; the report starts review, not the product build. |
| `an open pictured question waits; its owner pick supplies the real brief after restart`; `an owner request for revision launches a new mockup round, not a real brief` | `:design_pick` instead of `:rebriefing`, then `:held` rather than `:designing` for revise. Tests verify no effect during the open wait, exact Docket pick lines, and a fresh mockup round on revise. |
| `already picked visible work launches directly to build`; `already specified visible work launches directly to build`; `a prepared brief cannot launch a product build without a Docket visibility classification` | Incorrect fills or missing classification reached `:launching` when checks were absent. Exact picked or specified fills pass. Unknown visibility never starts a product build. |
| `a visible review pass starts try-it, then only a current result logs publish`; `a visible reported build reviews and enters try-it even when routing says no review`; `try_failed without try-it proof for the current head sends one round`; `presented without try-it proof for the current head sends one round` | Without the adapters, visible passes or stale/failed results reached `:held`, rather than `:trying` or `:building`. A visible report cannot take the direct path. A current presenter result is the only route to try-it publish; a failed or stale result sends one round. |
| `a corrected head after an accepted try-it cannot use its publish receipt`; `a visible ticket cannot publish from a writer result without a matching try-it` | The old runner did not diagnose the corrected head and could enter `:publishing` with no try-it receipt. Both now refuse publish. |
| `design captures start a presenter and the stopped prototype report starts mockup review`; `restart keeps the nonvisible skip-path writer distinct from a try-it publish`; `a design question pauses captures across restart and returns to designing with a stubbed relay` | Dropping the image or question overlay tried to launch a presenter again; rebuilding the direct writer as try-it held instead of reattaching. The tests check no duplicate worker, distinct writer state, and pause with a rebuilt `return_to`. The question relay is stubbed only. |
| `watch`, `park`, and `coordinator observed during visual verdict validation prevents the claimed try-it step` | With the fresh claim-time check removed, each reached `:held` instead of staying `:reviewing`. Fresh reads prevent an effect after a mode or route change. |

### Holds in this round

`an instruction holds designing, starts one recovery, and resumes there after restart`, the counterpart for `trying`, and `owner stop during try-it records trying and starts no recovery worker` ran red against a deliberate `Hold.return_to` mutation. All three rebuilt `return_to: :building` rather than their actual phase (`t6ft`, seed 270099). Restoring main's lookup fixed the restarts. The red run also showed an Elixir type warning in the test helper; the helper now dispatches by phase and the clean run has no warning.

The two instruction tests record the phase, start one recovery worker, and suppress visual work even when a held design gains a capture and report. They restart while held, resume only at the recorded phase after the stub owner instruction is resolved, and restart again in that phase. The stop test records `trying`, runs the stop command once, and starts no recovery worker, as main's owner-stop row requires.

`t6fx`, seed 197913: 7 focused tests passed with warnings treated as errors. The four other assertions exercise the row 7 stop, design-round refusal, split relaunch refusal, and no-writer timeout with durable hold receipts and one recovery each. The split relaunch and design-round refusal are not replayed after restart.

## Dispatch and table gaps still on the compiled pin

The compiled skills pin is `07ac1ce`. The newer row 7, row 8, `prepare --from`, row 22 writer, and owner resume are outside this round and follow fm-0v5.20.

- **Row 7, sk-xr6.50.** The pinned row orders retirement before the question writer. `closeout.py check_retire` requires verified image pins and an open or answered pictured question. The writer drafts and does not file it. No retirement, question, or `--discard-design-branch` runs. The eventual sequence must draft, file through dispatch, then retire.
- **Row 8, sk-xr6.53.** `launch.py round T --from FILE` carries the mockup line into a resumed `start`; the original `check_approval(launching=false)` rejects it as an invalid pick. The round 1 read-only probe reproduced the rejection. The runner delegates and holds on refusal without replay.
- **Rows 10–12, sk-xr6.52.** Revision uses `go --from` with recorded mockup fills; missing fills stop it. The picked path runs separate `prepare`, `fill`, and `start` on a retired checkout. The old split contract admits `after_pick` at start, where it may refuse; preparation also drops previous runner receipts. No replacement receipt store, blind retry, or new `prepare --from` path was added.
- **Row 22, sk-xr6.51.** The table logs publish but does not schedule `start_pr_writer`. A visible build times out in `writing_pr`. Row 18 already starts the writer; the existing row 31 install adapter starts close-out writing. Neither was changed to hide row 22's gap.

## Script and Docket contracts

- `docket ready --go --json` supplies Go, `pickup`, `why`, and `pulls_checked`; `capacity --json` supplies `design_round` grants or confirmed legacy free capacity. A pending design question cannot grant new work. `docket repo review-routing --json` must explicitly return `needs_review: false` to skip; the ticket must also explicitly be nonvisual.
- `docket ls --json` is the roster, not a visibility source. Round 3's real Foreman sample omitted `visual` and `visual_quote` on `ls`; `docket show fm-0v5.10 --json` returned `{"id":"fm-0v5.10","status":"in_progress","labels":[],"visual":"no","visual_quote":null}`. Verified ID and `no`, `yes`, or `specified` feed initial design, review, and publish. `question ls --json` supplies ID, ticket, kind, status, and supersession; `question show ID --json` confirms the proposal, approval bit, and picked option. A single unpictured option requests revision.
- `launch.py prepare T --name N --branch B`, `fill T --from FILE`, and `start T` own layout, validation, slots, and native launch. Names follow `<ticket id>-<slug>`. The fills use the approved `## Design` line; `prepare --design` is for `--self` and `launch.py design` is not a relaunch. `go --from` starts a revision, `round --from` consumes `## This round`, and `review-start` enters product review. The worker form is `launch.py worker WORKER T --round N --packet PATH`. Results are read after native `hc get --json` reports an ended turn.
- `[T images] ...` wakes a poll. Captures come from the recorded worktree's `.pi/design/T/OPTION/FILE.png` and `evidence/design-pack.md`. The presenter writes pinned `Image: URL` lines and is asked to return the asset SHA to the builder. `validate_result.py verdict PATH` parses review syntax; the runner binds the result to ticket, head, base, worker, and round. Try-it uses `Outcome: presented` or `Outcome: try_failed`, `Head: SHA`, a blank line, and evidence. `loop_record.py runner T agent|result JSON` records starts and outcomes, and `loop_record.py stage ... --review-result pass --review-evidence PATH --head SHA` records review exit to try-it.
- Main's hold path uses `loop_record.py event T hold --foreman ADDRESS --cause CAUSE --state STATE --fact FACT --reason REASON`, `docket hold T --reason ... --json`, and the recovery worker's normal packet launch. `validate_result.py recovery PATH` checks JSON `outcome`, `reason`, `evidence`, and conditional `resume_at` or `waits_on`; Foreman also checks exact interrupted state and hold ownership. A permitted resume invokes `docket release T --json` and `loop_record.py event T recovery ... --outcome resume --resume-at STATE`. Owner stops use `instruct.py stop T ID`; `go-state.py` supplies pending stop and ordinary instructions. Existing repo mode, park, coordinator, and hold checks are fresh at claims and effects.

## Review findings

- **Standards:** No Critical or Important issue in the resolved merge. Hold and recovery dispatch are main's code, not duplicated in visual handlers. The test merge keeps both sides' stage-line inputs and the single existing timeout tag.
- **Spec:** The two new visual recovery tests and the stop test verify the exact recorded state and restart behavior. The visual stops remain fail-closed, now durable when hold scripts succeed. Verified Docket visibility, strict naming, skip-review separation, and question intake are preserved. No generated table, pin, model, watcher, Docket, or ticket change differs from merged main.
- **Risk:** The load-bearing facts are that ordinary visual effects do not run under a hold and that a recovery cannot choose another phase. The return-target mutation proved the restart assertions detect a wrong target, and the held capture scenario proves no presenter or mockup reviewer starts. Prior red-green tests still check that missing visibility cannot authorize a product build or publish without try-it.

## Unavailable effects and guards

- `fm-0v5.10` / skills: `retire_design_round` and `start_design_question_writer`. Row 22 still does not schedule `start_pr_writer`.
- `fm-0v5.8`: `relay_answer` and production handling of validated answerer outcomes are not wired on this pin. Question intake and `start_answerer` are available.
- `fm-0v5.9` / skills: `retire_keep` remains unavailable because `closeout.py --keep` requires `--step`, `--question`, or `--waits-on`. Durable holds, worker start and recovery logging, release, wait, and end logging are available. The newer owner-resume path is not part of this round.
- No pure guard is newly unavailable. `return_to_only` uses the recorded target; design visibility and approval use the verified Docket facts.

## Final verification

The three full suites ran at `b362314` in `t6fz`, with warnings treated as errors:

```text
mix test --max-cases 4 --warnings-as-errors   # seed 548438: 235 tests, 0 failures
mix test --max-cases 4 --warnings-as-errors   # seed 92097: 235 tests, 0 failures
mix test --max-cases 1 --warnings-as-errors   # seed 476466: 235 tests, 0 failures
```

`MIX_ENV=prod mix release foreman --overwrite` passed in `t6hm`. The first two smoke attempts stopped before dispatch because the reused scratch `go-state.py` stub omitted the newly required `pending_instructions` list. Adding `pending_instructions: []` to the scratch response, with no production change, let both checkpoints pass at the same commit.

The design checkpoint recorded the row 7 hold with `return_to: :design_review` and started one recovery worker. The picked checkpoint used a separate already-retired prototype and an owner-pick fixture. It still ran review and try-it even with review routing set to false. It waited in `writing_pr` without starting a writer.

```text
19:51:15 scratch smoke-1 start → select (go_ready)
19:51:15 scratch smoke-1 select → prepare (go_ready)
19:51:23 scratch smoke-1 prepare → design (started)
19:51:27 scratch smoke-1 AGENT presenter fake-presenter
19:51:32 scratch smoke-1 AGENT reviewer fake-reviewer
19:51:35 scratch smoke-1 HOLD missing-rule: skills gap: retire --design-round requires an open or answered design question; the table retires first and the writer only drafts
19:51:39 scratch smoke-1 AGENT recovery fake-recovery
checkpoint: held
```

```text
19:51:20 scratch smoke-1 AGENT briefer fake-briefer
19:51:28 scratch smoke-1 design → build (started)
19:51:34 scratch smoke-1 build → review (reported)
19:51:41 scratch smoke-1 review → try-it (verdict_pass)
19:51:45 scratch smoke-1 try-it → publish (presented)
checkpoint: writing_pr
```

Stub call excerpts, omitting packet paths and repeated read commands:

```text
# Design
launch.py prepare smoke-1 --name smoke-1-build --branch feat/smoke-1
launch.py worker briefer smoke-1 --round 1 --packet …
launch.py fill smoke-1 --from …
launch.py start smoke-1
launch.py worker presenter smoke-1 --round 1 --packet …
launch.py worker reviewer smoke-1 --round 1 --packet …
loop_record.py event smoke-1 hold --foreman t6hr --cause missing-rule --state design_review --fact no_row (runner effect: verdict_pass) --reason …
docket hold smoke-1 --reason missing-rule: skills gap: … --json
launch.py worker recovery smoke-1 --round 1 --packet …
loop_record.py runner smoke-1 agent {recovery, fake-recovery}

# Picked
launch.py worker briefer smoke-1 --round 1 --packet …
launch.py prepare smoke-1 --name smoke-1-build --branch feat/smoke-1
launch.py fill smoke-1 --from …
launch.py start smoke-1
docket repo review-routing --json
launch.py review-start smoke-1
launch.py worker reviewer smoke-1 --round 1 --packet …
loop_record.py stage smoke-1 --to try-it … --head 4b5b099d461c9896181ef19716dc3f1b220e2d7c --review-result pass …
launch.py worker presenter smoke-1 --round 1 --packet …
loop_record.py stage smoke-1 --to publish … --evidence head 4b5b099d461c9896181ef19716dc3f1b220e2d7c; …
```

Full logs: `/tmp/foreman-visual-smoke.zWiuHsZ0/design-r4-final/scratch/calls` and `/tmp/foreman-visual-smoke.zWiuHsZ0/picked-r4-final/scratch/calls`. Both final smoke terminals (`t6hr` and `t6hs`) and both aborted fixture terminals (`t6hp` and `t6hq`) were killed and removed. `docket check` in main returned `valid: true`, no errors, and uncommitted-record warnings for fm-0v5.11, fm-0v5.12, and fm-0v5.8, none changed by this build. The recorded gate in `t6hw` exited 0. Exact gate list: `mix precommit`. The terminal ran `python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.10 --gate 'mix precommit'` from the main checkout under `nice -n 19`, with `ERL_FLAGS='+S 2:2'`, `FOREMAN_SKILLS_CHECKOUT` set to the skills checkout, and `HOUSE_GUARD_CHECK_FILE` set to its pi checker. `builds/fm-0v5.10/gates.json` records exit 0 for base `8d79ab58dcb5431b10b915c93174f9ec66542a67` and tip `b3623142d171a73f0df9cb94638fed5db0f63b78`. `git diff --check 8d79ab5...HEAD` passed and the worktree is clean.

```text
check_gate fm-0v5.10: ok
gates feat/fm-0v5.10-design-tryit: ok
```

Finished terminals retained for coordinator close-out: `t6ft`, `t6fx`, `t6fz`, `t6hm`, and `t6hw`.

## Not verified

- Actual pinned images shown to the owner, a real design question and pick, a live preview and recording, or a visible build through end. Both scratch checkpoints are deliberately bounded by the pinned table.
- A real answer returning a design round to `designing`. The test relays only at the stubbed effects seam.
- Real recovery or real owner stop and instruction handling in a live repo, the later pin's owner resume, and arbitrary failures between command effects and their receipts. Tests verify the durable scratch contracts, not automatic rollback or recovery of a half-retired checkout.
