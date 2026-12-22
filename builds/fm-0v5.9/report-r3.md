# fm-0v5.9 round 3: direct-publish merge

**Partial ticket acceptance, as agreed.** Final HEAD `75e32507ee8d838193582927b5fc9d40f0ef9d73` on `feat/fm-0v5.9-holds` merges local main `1d127017cd49ffae9c4a51c5220810bb3901835e` into the reviewed round 2 tip `aaad170e12402fc07c3cc566f46c0d09c1a0acf5`. Original brief base: `932d5e4827acf0b8ea86d41c6b7658d2fce43ddd`. No fetch, rebase, push, PR, or merge to main. No real repo was driven and no real agent started.

## Changes

- Kept main's skills pin `07ac1ce`, both `building / reported` rows, `Drive.reported/3`, the split `start_pr_writer`, the skip-review recheck, and the model and replay changes. The pin, generated files, model, replay, and tickets match `1d12701`. The timeout tag on the full-flow test remains a single `150_000` ms tag.
- `Records` now derives the internal state from the stage and worker receipts *before* applying the durable recovery record. A direct-path publish writer recorded at logged stage `build` reconstructs `:writing_pr`, and an uncertain publish can reconstruct `:publishing` there after recovery without replaying it. A durable hold still takes precedence and keeps its recorded target. The question reconstruction and its underlying `return_to` remain intact.
- If routing or visibility no longer permits skipping review, main's `:no_row` reaches the existing hold interpreter from `:writing_pr`: one `missing-rule` hold record, one Docket hold, one recovery launch, and no publish. A held poll, including one with a changed report, never calls `Drive.reported/3`. Restart reads the original hold and worker receipt without repeating the effects.
- Question intake still logs and ignores questions sent to a held build. An owner stop or ordinary instruction in the same read wins over a question. A hold interrupting `:asked` carries the question's underlying build state; the recovery packet points to the unanswered question and says that an answerer result does not authorize a relay. Resume does not reactivate the old receipt or clear an open Docket question. Waiting candidates with pending instructions still defer Go with no Docket write.

## Tests and acceptance 18

Round 3 red: `unknown routing holds a direct-path writer once and rebuilds the hold after restart` expected `%{state: :held, cause: "missing-rule", return_to: :writing_pr}` and got `%{state: :building}` (seed 327546) when the mechanical merge retained the old read path without `internal_state/3`. After composing the state reads, focused seed 903466 passed 10 tests, 0 failures: direct-path success, routing hold/restart, held-question refusal, explicit abandon, and interrupted approval/merge/publish cases, including `interrupted skip_publish holds and does not replay after recovery or restart`. The routing case proves the durable target and cause, packet, one launch/hold across restart, no new routing query after an updated report, and no publish.

Earlier seam evidence retained here so the report stands alone:

| Seam | Test and observed red |
| --- | --- |
| 1. Hold causes | `a closed pull records a missing-rule hold and starts one recovery worker`: local `{:not_implemented, :log_hold}`, no `return_to` (814354). `usage-limit is recorded and starts a fresh recovery worker`: `launch-failed` instead of `usage-limit` (626114). Five separate tests for timeout, agent-failed, launch-failed, result-unknown and install-failed first passed after the common interpreter landed; the coordinator accepted the shared tracer reds. |
| 2. Held ignores facts | `held build ignores unrelated facts while the other build advances`: mutation let `reported` hit row 35 and returned `:repo_no_longer_clear` instead of `:held` (773250). Round 2 `a question to a held build is ignored without starting an answerer` initially produced the generic instead of held-specific refusal (525546). |
| 3. Resume and owner wait | `recovery resume to awaiting_approve stays on the recorded edge`: stayed held. `recovery owner to owner stays on the recorded edge`: no owner wait event (372936). Wrong-state recovery stays held. Round 2 `an answerer fault holds the underlying state and recovery does not reopen the question`: target `:asked` instead of `:building` (525546). |
| 4. Owner hold and release | `owner's Docket hold records the interrupted state and release does not start recovery`: no hold event (517010). Round 1 release smoke `t5fk` also proved `held → building` after the linked owner answer, with no launch or duplicate release. |
| 5. Abandon | `an explicit abandon logs end and does not retry unavailable retire`: `{:not_implemented, :log_end}` instead of `retire_keep_unavailable`. `recovery cannot abandon on free-text evidence`: no notice (164462). |
| 6. Instructions | The stop and ordinary live-build priority tests advanced to `:merging`, not held (71933); `ordinary instruction on an owner hold stays pending across restart without starting recovery` had no notice (213637); `a pending instruction defers Go pickup before there is a loop` advanced to `:briefing` (40798). The two round 2 same-read question priority cases advanced to `:asked` instead of held (525546). |
| 7. Unknown calls | Four `interrupted … holds and does not replay after recovery or restart` tests re-held rather than staying in `:merging`/`:publishing` (439539). Round 3 extends this test to a publish attempt at logged stage `build`. |
| 8. Restart held | `interrupted restart_integrate holds and does not replay after recovery or restart`: mutation dropping the durable hold broke recovery (`:held` instead of `:merging`, 305881). The round 3 routing test additionally checks a hold recorded during the skip-path writer. |
| 9. Isolation | `held build ignores unrelated facts while the other build advances`: a repo-wide hold veto left `demo-2` in `:building` rather than `:reviewing` (605648). |

Acceptance 18 maps the closed-pull scenario to seam 1 and the scratch release for the hold record, Docket hold call, and one recovery start with the build record. Seams 2–4 and 7–9 prove allowed recovery and isolation. The real scratch Docket CLI shapes were checked in round 1. Only an authorized live run can show the hold in the owner's Docket window.

## Script and Docket contracts

- `loop_record.py event T hold --foreman ADDRESS --cause CAUSE --state STATE --fact FACT --reason REASON` appends a hold in the logged stage; `--recovery ADDRESS` is optional at append time. `event T recovery --foreman ADDRESS --outcome resume|owner|abandon --reason REASON --evidence EVIDENCE` requires `--resume-at STATE` only for resume. The follow-on `runner T agent JSON` receipt carries worker/address/harness/model/head/round/inputs. `stage T --to end --reason 'owner abandoned' --evidence EVIDENCE --foreman ADDRESS` logs the explicit end. Real hold/recovery append was checked in `/tmp/foreman-hold-docket.WrCZ0u`.
- `docket hold T --reason 'CAUSE: REASON' --json` creates a `rescope` hold; `docket hold --list --json` maps ticket IDs directly to `reason`, `waits_on`, `by`, `at`, `approved_at`, and `owner`. `docket release T --json` returns `"T"`. `docket question ls --json` supplies IDs/statuses: only an exact linked answered question counts as an owner answer. An ordinary PR wait is not an owner veto. `docket pull show URL --json` can return `reason: closed` with exit 1 for either CLOSED or MERGED; the runner stops without guessing when there is no integration receipt. Reads that may clear holds and all writes are may-act.
- For skip-review, `docket repo review-routing --json` must return `needs_review: false`, and `docket show T --json` must name that ticket and `visual: "no"`. Main rechecks both after the writer's native turn ends and before taking publication. Unreadable or changed routing or visibility yields `:no_row`; `visual: "specified"` is still visible.
- `launch.py worker WORKER T --round N --packet PATH` returns address/worker/round/harness/model/timeout. `hc get ADDRESS --json` supplies terminal state, status and turn; `hc read --json --lines 30 ADDRESS` is optional evidence only. `validate_result.py recovery PATH` emits outcome/reason/evidence and `resume_at` for resume, checked against result bytes. `launch.py fallback T` is for the worker. The startup diagnostic `usage limit on … at startup` in a launch reply or `Check launch` is provider-limit evidence, not a screen inference.
- `go-state.py` emits ordered `{id,ticket,kind}` pending instructions even at exit 4 for an empty board. This pin knows stop and ordinary only. `instruct.py stop T ID` owns interrupt, owner hold, and outcome notes; `instruct.py outcome T ID seen|acting|paused|done --evidence TEXT` owns acknowledgement and reconciliation. Round 1 checked actual pending → seen → acting → done in scratch.
- `closeout.py approved T` writes integrate and prints the pinned merge argv; `closeout.py publish T --title TITLE --gate CMD` uses the `pr-written` receipt. `sync-main.py .`, `closeout.py install T`, and `closeout.py retire T --close EVIDENCE` are unchanged. The no-next-ask `--keep` form is unavailable.
- `[ticket question] TEXT` or an exact build-worktree `question.md` path goes through the inherited question admission. `start_answerer` uses the brief, ticket and referenced spec evidence. An answerer result does not yet authorize relay.

## Unavailable effects, guards and remaining work

- **fm-0v5.8:** `relay_answer` and validated answerer-result/relay contract. `start_answerer` is implemented.
- **fm-0v5.10:** `start_presenter_for_images`, `start_mockup_reviewer`, `retire_design_round`, `start_design_question_writer`, `launch_round` (design/try-it), `start_build_briefer`, `launch_design_round`, `log_try_it`, `start_presenter`, design variants of `launch_prepare`, `launch_fill`, `launch_start`, and the try-it variant of `log_publish`. The pure visibility and skip-review guards exist; supplying the pick/design facts belongs to that sibling. No generated pure guard is unimplemented.
- **fm-0v5.12:** separate records-PR approval/integration; build effect only publishes.
- **sk-xr6.46:** current row 34 `retire_keep` needs `closeout.py retire T --keep REASON` without a next ask, but this CLI exits 2 unless it has exactly one of `--step`, `--question`, or `--waits-on`, and rejects `--waits-on owner`. Explicit owner abandon logs end and stops without cleanup or a made-up ask. A recovery address cannot be attached to an already-appended hold; the next `Runner` receipt is where the address is recorded.
- **sk-xr6.48 / fm-0v5.20:** owner decision `sk-q-26411cb89cf005d9` makes resume a typed instruction releasing an owner stop. Other instructions on a stopped build stay pending for a coordinator, without recovery. This round does not use the later skills `294f39e` pin, row 40, row 36 effects, or `retire --abandon`. Owner-authorized abandon still requires a typed fact, not recovery free text. Recovery-owner waits without a linked question/step and pending instructions while waiting remain limited by their script/table interfaces.
- An approval attempt lost before `closeout.py approved` records integrate is still indistinguishable from no attempt. An attempt marker pinned to pull/head before the may-act call would close that gap. Lost replies and restarts with the integrate receipt are covered.

## Review

- **Standards:** examined the diff against original base `932d5e4`, then against merged main `1d12701` to isolate local work. Internal-state and recovery reconstruction compose; `Drive.reported/3` and publish recheck stay inherited, and the table still selects holds. No new Critical or Important finding. `git diff --check 1d12701...HEAD` was clean; pin, generated files, model and replay, and tickets are byte-for-byte unchanged from main.
- **Spec:** red-to-green skip-routing restart shows one durable hold, one recovery launch, no publish, and no new routing read while held. Focused direct publish and interrupted skip-publish tests preserve both sides. No change to the timeout tag, typed owner-resume scope, or visual flows. No new blocking finding in this merge round.
- **Risk:** load-bearing fact is that a logged `build` plus publish-writer receipt identifies `writing_pr` before applying hold/recovery state, so restarting neither drops a hold nor repeats a publish. Proof level 4 (routing/restart and no-replay tests). The existing Docket release race after its final fresh compare-and-lookup is unchanged. Live rollout and unavailable sibling behaviors were not reviewed as part of this merge.

## Final gates and release

At `75e3250`, both `mix test --warnings-as-errors --max-cases 4` runs in `t5tj` passed: 207 tests, 0 failures each (seed 533554, 1051.0 s; seed 163931, 1134.9 s). The serial `mix test --warnings-as-errors --max-cases 1` in the same terminal passed: 207 tests, 0 failures (seed 713536, 1199.1 s; exit 0). Production release built without warnings; smoke passed. Recorded gate `t5wf` exited 0: `check_gate fm-0v5.9: ok` and `gates feat/fm-0v5.9-holds: ok`. Exact gate list: `mix precommit`. Command: `nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.9 --gate 'mix precommit'`, from `~/dev/utils/foreman` with `ERL_FLAGS='+S 2:2'`, `FOREMAN_SKILLS_CHECKOUT=~/dev/utils/skills`, and `HOUSE_GUARD_CHECK_FILE=~/dev/utils/skills/pi/house-guard/check-file.py`. `builds/fm-0v5.9/gates.json` pins passing HEAD `75e32507ee8d838193582927b5fc9d40f0ef9d73`; clean worktree and clean diff check after the gate. Test terminal `t5tj` was stopped after exit, gate terminal `t5wf` is finished and retained, and no child agents were started. Offline `docket check` returned `valid: true`, no errors, and pre-existing claimed/nothing-running warnings for fm-0v5.10, .15, and .17; no status changed.

The gate receipt's local tracking base is `89724b677a06f1942ec31b8dbc768cd9a71e3340`: main advanced after the instructed merge, landing fm-0v5.17 naming and fm-0v5.15 tally. I did not merge again. `git merge-tree --write-tree HEAD 89724b6` found no conflicts; tests above are for the actual passing HEAD, not a hypothetical merge with the newer tip.

### Scratch release

`MIX_ENV=prod mix release foreman --overwrite` at `75e3250`, then `bin/foreman eval 'Code.require_file("/tmp/foreman-hold-smoke.AwBMka/smoke.exs")'` in Herdr `t5wd`, with scratch discovery `/tmp/foreman-holds-r3.m8QkKa` and its `dispatch/` stubs. Exit 0; all Docket, worker, and Forge responses were stubbed. I killed `t5wd` after exit; the coordinator removed it, and `hc get t5wd --json` returned `not_found`. The release detected the live skills digest `7efacde…` differing from pinned `44f709c…`, so it selected no new build; the scratch case starts with an existing build awaiting approval.

```text
20:23:52 scratch smoke-1 HOLD missing-rule: pull closed before integration
20:23:58 scratch smoke-1 AGENT recovery t80
20:24:11 scratch smoke-1 merge-approval → integrate (approved)
20:24:20 scratch smoke-1 AGENT writer t81
20:24:20 scratch smoke-1 integrate → close-out (merge_verified)
20:24:29 scratch smoke-1 AGENT follow-up t82
20:24:35 scratch smoke-1 close-out → end (scratch evidence)
scratch smoke: held → awaiting_approve → merging → closing → done
```

Stub call excerpt; full log: `/tmp/foreman-holds-r3.m8QkKa/scratch/calls`. Ledger: `scratch/builds/smoke-1/loop.md` below the same root.

```text
loop_record.py event smoke-1 hold --foreman t5wd --cause missing-rule --state awaiting_approve --fact no_row (world) --reason pull closed before integration
docket hold smoke-1 --reason missing-rule: pull closed before integration --json
launch.py worker recovery smoke-1 --round 1 --packet …/runner-recovery-1.md
validate_result.py recovery …/runner-recovery-1-result.md
docket release smoke-1 --json
loop_record.py event smoke-1 recovery --foreman t5wd --outcome resume --reason same pull reopened --evidence scratch Docket approved the reopened head --resume-at awaiting_approve
closeout.py approved smoke-1
gh pr merge 12 --merge --repo example/scratch --match-head-commit aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
sync-main.py .
closeout.py install smoke-1
closeout.py retire smoke-1 --close Scratch evidence verified.
```

## Not verified

- A live hold in the owner's Docket window, real workers/relay and owner gates, or live repo drive rollout.
- The unsupported abandon/retire, typed owner resume before the next pin, unlinked recovery-owner correlation, and the pre-integrate approval receipt window. No live provider limit after startup, corrupted-loop recovery beyond the local safe stop, or external Docket mutation between the release lookup and release.
