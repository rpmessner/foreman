# fm-0v5.9 round 2: merge and question overlap

**Partial ticket acceptance, as agreed.** Round 2 resolves the merge and exercises both paths. Existing skills contract gaps remain fail-closed. Final HEAD `aaad170e12402fc07c3cc566f46c0d09c1a0acf5` on `feat/fm-0v5.9-holds`. The merge is `89ecb39b419a77f1cdaa71db7042dff04c70495a`, with parents `c0b882220624e9049deef3a9dddaf3c8ef550e51` and `135fe1d14ac00203df4a64b4695c33d0b7bba799`; the only subsequent change is a finite ExUnit timeout tag on the one full-flow test. The original brief base was `932d5e4827acf0b8ea86d41c6b7658d2fce43ddd`. I merged only local `main` into the build branch; no fetch, push, PR, or merge to main. No real repo was driven and no live worker was started.

## Changes

- `lib/foreman/runner/build.ex` keeps the optional question argument on `Build.observe/4` and the question admission and refusal paths. A held build prints `QUESTION ignored: build is held` without letting the message start an answerer or suppress an independent recovery observation. An owner stop or ordinary instruction in the same read wins over question admission; the refusal names the instruction. Waiting candidates still defer Go without a Docket write while an instruction is pending. The fault-to-cause mapping now lives in one table.
- When the `:asked` state is interrupted, the hold and recovery target retain its underlying `:designing`, `:building`, or `:correcting`. The recovery packet says the question is unanswered, points to the answerer packet when recorded, tells the worker to check Docket, and says the answerer result is not authority to relay an answer. It names the only permitted resume state. `Records` still reconstructs a live `:asked` from its answerer receipt. On a matching recovery resume, the old answerer receipt stops being active for that phase but stays in the ledger. Restart does not recreate `:asked` from it. An open Docket question remains open; the runner does not answer or withdraw it.
- The merged pin is skills `7257323`; generated row 29 has `approved` only, and `Drive` has no `regate` handler. No pin, generated row, or ticket change from merged main. Merge base changes brought main's ticket and blueprint files into the branch unchanged.

## Red and green evidence

Round 2 used `mix test test/foreman/runner_test.exs:1349:1362:1389 --max-cases 4` on the mechanical merge before the behavior fix (seed 525546). All four cases were red. The fixed focused run (`...:1349:1362:1399:1464 --warnings-as-errors --max-cases 4`, seed 14823) was 5 tests, 0 failures, including the sibling's `stdin accepts the build's path form; result files never authorize a relay yet`. In an intermediate run the held-question test also got a spurious `missing deadline for recovery` notice; the fake recovery worker now supplies its timeout contract.

| Round 2 test | Observed red |
| --- | --- |
| `a question to a held build is ignored without starting an answerer` | Got generic `QUESTION ignored: build is in held`, not the held-specific reason. Green checks no answerer and unchanged loop. |
| `an answerer fault holds the underlying state and recovery does not reopen the question` | Held with `return_to: :asked`, expected `:building`. Green checks the durable target, the unanswered-question packet, resume, and fresh restart. |
| `stop instruction in the same read wins over a question` | `:asked` instead of `:held` / `owner`. |
| `ordinary instruction in the same read wins over a question` | `:asked` instead of `:held` / `missing-rule`. |

Round 1 seam evidence, retained to identify the regressions on this branch:

| Seam | Test and observed red |
| --- | --- |
| 1. Hold causes | `a closed pull records a missing-rule hold and starts one recovery worker`: local `{:not_implemented, :log_hold}`, no `return_to` (814354). `usage-limit is recorded and starts a fresh recovery worker`: got `launch-failed` (626114). Individual `timeout`, `agent-failed`, `launch-failed`, `result-unknown`, and `install-failed is recorded and starts a fresh recovery worker` tests first passed after the shared interpreter landed; review accepted the shared tracer reds. |
| 2. Held ignores facts | `held build ignores unrelated facts while the other build advances`: mutation let `reported` hit row 35 and returned `{:error, :repo_no_longer_clear}` instead of `{:error, :held}` (773250). |
| 3. Resume and owner wait | `recovery resume to awaiting_approve stays on the recorded edge`: stayed held. `recovery owner to owner stays on the recorded edge`: no owner wait event (372936). `recovery resume to merging stays on the recorded edge` checks the wrong-state refusal. |
| 4. Owner hold and release | `owner's Docket hold records the interrupted state and release does not start recovery`: no owner hold event (517010). Round 1 scratch owner-answer smoke `t5fk` also proved `held → building` after the linked question answer, without launch or duplicate release. |
| 5. Abandon | `an explicit abandon logs end and does not retry unavailable retire`: `{:not_implemented, :log_end}` where the expected stop was `retire_keep_unavailable`. `recovery cannot abandon on free-text evidence`: no refusal notice (164462). |
| 6. Owner instructions | Stop and ordinary live-build priority tests advanced to `:merging` instead of `:held` (71933). `ordinary instruction on an owner hold stays pending across restart without starting recovery`: no pending notice (213637). `a pending instruction defers Go pickup before there is a loop`: `:briefing` instead of `:waiting` (40798). |
| 7. Uncertain calls | The four `interrupted ... holds and does not replay after recovery or restart` tests (`approved`, `guarded_merge`, `publish`, `restart_integrate`) re-held rather than staying in `:merging`/`:publishing` (439539). |
| 8. Restart held | `interrupted restart_integrate holds and does not replay after recovery or restart`: dropping the durable hold left the build `:held` after resume instead of `:merging` (305881). |
| 9. Isolation | `held build ignores unrelated facts while the other build advances`: a repo-wide hold veto left `demo-2` in `:building` instead of starting review (605648). |

Acceptance 18 maps to seam 1 and the scratch release for the closed-pull fault, `missing-rule` record, Docket hold call, and one recovery worker with the build record. Seams 2–4 and 7–9 prove the resume edge, no replay, and held isolation. Real scratch Docket confirmed the hold/release shape; only an authorized live run can show a live hold in the owner's Docket window.

## Script and Docket contracts

- `loop_record.py event T hold --foreman ADDRESS --cause CAUSE --state STATE --fact FACT --reason REASON` appends a stage-log event. `--recovery ADDRESS` is optional at append time; there is no attach-after-launch operation. `event T recovery --foreman ADDRESS --outcome resume|owner|abandon --reason REASON --evidence EVIDENCE` requires `--resume-at STATE` exactly for resume. `runner T agent JSON` persists the worker/address/harness/model/head/round/inputs receipt. `stage T --to end --reason 'owner abandoned' --evidence EVIDENCE --foreman ADDRESS` uses the blueprint wildcard end edge. The real hold/recovery append was probed in `/tmp/foreman-hold-docket.WrCZ0u` in round 1.
- `docket hold T --reason 'CAUSE: REASON' --json` creates a `rescope` hold. `docket hold --list --json` maps IDs directly to `reason`, `waits_on`, `by`, `at`, `approved_at`, and `owner`; `docket release T --json` returns `"T"`. `docket question ls --json` supplies question IDs and statuses; only the exact linked answered ID counts as an owner answer. PR waits are not owner vetoes. `docket pull show URL --json` can return `reason: closed` with exit 1 for either CLOSED or MERGED; if Foreman has no integration record, it stops rather than guessing. Reads that can clean holds and all writes are may-act.
- `launch.py worker WORKER T --round N --packet PATH` returns `address`, `worker`, `round`, `harness`, `model`, and `timeout_seconds`. `hc get ADDRESS --json` supplies native `state` or `status.state` and `turn`; `hc read --json --lines 30 ADDRESS` supplies optional evidence only. `validate_result.py recovery PATH` emits validated JSON (`outcome`, `reason`, `evidence`, and `resume_at` only for resume), checked against the result bytes. `launch.py fallback T` belongs to the recovery worker. The startup-only `launch.py` diagnostic / `Check launch` prefix `usage limit on … at startup` is evidence of a provider limit; the runner does not classify one from a live screen.
- `go-state.py` can exit 4 with an empty board and still list ordered `{id,ticket,kind}` pending instructions. The pinned runtime knows `stop` and `ordinary`. `instruct.py stop T ID` owns the native interrupt, its Docket hold, and outcome notes. `instruct.py outcome T ID seen|acting|paused|done --evidence TEXT` owns acknowledgement and reconciliation; ordinary recovery refers the worker to it. The real scratch probe observed the pending row, accepted `seen`, `acting`, and `done`, then returned `[]`.
- `closeout.py approved T` writes integrate and prints the exact pinned merge command; `closeout.py publish T --title TITLE --gate CMD` retains its `pr-written` receipt. `sync-main.py .`, `closeout.py install T`, and `closeout.py retire T --close EVIDENCE` are the normal close-out path. `retire --keep` remains unavailable for an abandon without a next ask.
- Question intake accepts `[ticket question] TEXT` or a `question.md` path matching the recorded build worktree. The answerer packet uses the approved brief, ticket and referenced specs; no answerer result is sufficient to relay an answer. That sibling contract remains unavailable.

## Unavailable effects, guards and remaining work

- **fm-0v5.8:** `relay_answer` and the validated answerer result/relay contract. `start_answerer` is now implemented via merged main.
- **fm-0v5.10:** `start_presenter_for_images`, `start_mockup_reviewer`, `retire_design_round`, `start_design_question_writer`, `launch_round` (design/try-it), `start_build_briefer`, `launch_design_round`, `log_try_it`, `start_presenter`, design variants of `launch_prepare`, `launch_fill`, `launch_start`, and the try-it variant of `log_publish`. `visible_and_not_picked` and `not_visible_or_picked_or_specified` are implemented guards; the pick/design facts are sibling work. No generated pure guard is unimplemented.
- **fm-0v5.12:** separate records-PR approval/integration; the build effect only publishes.
- **sk-xr6.46:** row 34's `retire_keep` needs `closeout.py retire T --keep REASON` without a next ask. Scratch exit 2: `refused: --keep requires exactly one of --step, --question or --waits-on; --copy/--then and run sheet options need --step, --option/--recommend/--evidence need --question`; `--waits-on owner` also refuses. A no-ask abandon form should accept an already recorded end, not create an ask or write a second end, and retain existing safety checks. Foreman logs end only on an explicit owner event and fails closed on retire. The same skills ticket owns a linked append operation to attach the recovery address to the prior hold; for now the subsequent `Runner` receipt holds the address.
- **sk-xr6.48:** in `sk-q-26411cb89cf005d9`, the owner decided resume will be a typed instruction that releases an owner stop. Any other instruction to a stopped build stays pending for a coordinator, without starting recovery. This round does not implement the new kind or row 36 effects ahead of the later pin bump. Still needed: typed owner-authorized abandon, typed question/step reference for recovery-owner waits, and how to resolve a pending instruction on a Go candidate before selection. Free text does not authorize abandon or resume.
- **Approval receipt window:** if Foreman dies inside `closeout.py approved` before integrate is recorded, restart cannot distinguish an attempted call from an unattempted one. Lost replies and restart after the integrate receipt are safe; an attempt marker tied to the pull/head before the may-act call would cover the earlier window.

## Review

- **Standards:** inspected against the requested `932d5e4` base and separated inherited changes by comparing with merged `135fe1d`. Fixed the conflict in the runtime adapter without changing a row. The effect failure and hold entry now share the cause map. The owner-hold logs and stop call remain in the adapter until the skills row lists them. No new Important standards finding. `git diff --check 135fe1d...HEAD` is clean; the incoming fm-0v5.8 report had pre-existing trailing whitespace and was not edited.
- **Spec:** both the question admission path and hold/instruction vetoes are preserved. The new tests cover the same-read races and the asked fault with exact-state restart. Non-merged rows and prior approved failing-closed cases still apply. No user-facing preview scope. No new Important spec finding within the merge round.
- **Risk:** the load-bearing facts are that a question never competes with a held or higher-priority instruction, and a valid hold resume can retire the old answerer in replay without amending the ledger or authorizing a relay. Proof level 4: four red-to-green scratch runner cases plus the sibling no-relay test. Existing no-replay and second-build tests guard the original isolated-hold behavior. Docket release still has no compare-and-release token after the final fresh read. Did not review unrelated inherited replay/model edits beyond verifying equality with main and the gates.

## Full-flow test timing

At `89ecb39`, the first full run in `t5mq` passed (189/189, seed 159111, 724.4 s). The second ran 189 tests with one failure (seed 92802, 745.5 s): `script-backed scratch build goes from select to end once` exhausted the default 60 s ExUnit test budget while polling into `:closing`. The first isolated reproduction passed all assertions in 92.6 s (seed 982097). A loaded instrumented run advanced from `:writing_pr` at 59.258 s to `:publishing` at 70.844 s, then reached `:done`; its largest measured poll was 18.610 s. No poll or step stalled.

Focused comparison runs used seed 982097, `nice -n 19`, and `ERL_FLAGS='+S 4:4'`, one at a time. The first pass took 93.6/123.5/83.1 s in hold-parent / merge / main-parent order. The instrumented reverse-order comparison kept elapsed time and stub-call counts for every poll:

| Tree | Wall time | Slowest measured poll | Calls per measured poll |
| --- | ---: | ---: | --- |
| Main `135fe1d` | 65.0 s | 10.596 s (`writing_pr`) | `20,10,22,26,19,11,10,20,24,25,14,8` |
| Merge `89ecb39` | 68.9 s | 8.360 s (`writing_pr`) | `20,10,22,26,19,11,10,20,24,25,14,8` |
| Hold parent `c0b8822` | 63.7 s | 7.648 s (`writing_pr`) | `20,10,22,26,19,11,10,20,24,25,14,8` |

Main's unchanged test also exceeded 60 s on this host. The 12 measured polls had identical stub-call counts across all three trees (209 total). The coordinator approved `@tag timeout: 150_000` for this one test, covering the observed peak of 123.5 s. Runtime timeouts, assertions and suite defaults are unchanged. Timing instrumentation and both detached scratch worktrees were removed. Comparison terminals: `t5ph` and `t5px` (finished, exit 0).

## Final gates and release

At `aaad170`, both `mix test --warnings-as-errors --max-cases 4` runs in `t5q2` passed: 189 tests, 0 failures each (seed 765916, 916.4 s; seed 681865, 1014.7 s). The serial `mix test --warnings-as-errors --max-cases 1` run in the same terminal also passed: 189 tests, 0 failures (seed 980498, 817.8 s), terminal exit 0. The production release built without warnings and the scratch smoke passed. Recorded gate `t5rv` exited 0: `check_gate fm-0v5.9: ok` and `gates feat/fm-0v5.9-holds: ok`. Command: `nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.9 --gate 'mix precommit'` from `~/dev/utils/foreman`, with `ERL_FLAGS='+S 2:2'`, `FOREMAN_SKILLS_CHECKOUT=~/dev/utils/skills`, and `HOUSE_GUARD_CHECK_FILE=~/dev/utils/skills/pi/house-guard/check-file.py`. Exact gate list: `mix precommit`. `builds/fm-0v5.9/gates.json` pins passing HEAD `aaad170e12402fc07c3cc566f46c0d09c1a0acf5` and base `135fe1d14ac00203df4a64b4695c33d0b7bba799`. Worktree clean after the gate. Validation terminals `t5mq`, `t5ph`, `t5px`, and `t5q2` were stopped after exit; `t5rv` is finished and retained for its output. No child agents were started. `docket check` in main returned `valid: true`; worktree was clean after the merge commit. `git diff --exit-code 135fe1d...HEAD -- factory.pin lib/foreman/build_machine.ex docs/machines/build_machine.md tickets/` exited 0.

### Scratch release evidence

Built `MIX_ENV=prod mix release foreman --overwrite` at `aaad170`. In `t5rt`, ran `bin/foreman eval 'Code.require_file("/tmp/foreman-hold-smoke.AwBMka/smoke.exs")'` with `/tmp/foreman-holds-r2.JBUnYl` as the scratch discovery root and its `dispatch/` as the dispatch directory. All Docket, dispatch, observed Herdr terminals, and `gh` executable responses were stubs. The only real terminal was the release; exit 0. I killed `t5rt` after exit; the coordinator removed it, confirmed by `hc get t5rt --json` returning `not_found`. Live skills digest `4014001…` differed from compiled `38529f9…`; as designed this prevented new selection. The smoke starts from an existing scratch build awaiting approval.

```text
18:40:15 scratch smoke-1 HOLD missing-rule: pull closed before integration
18:40:19 scratch smoke-1 AGENT recovery t80
18:40:30 scratch smoke-1 merge-approval → integrate (approved)
18:40:37 scratch smoke-1 AGENT writer t81
18:40:37 scratch smoke-1 integrate → close-out (merge_verified)
18:40:43 scratch smoke-1 AGENT follow-up t82
18:40:47 scratch smoke-1 close-out → end (scratch evidence)
scratch smoke: held → awaiting_approve → merging → closing → done
```

Stub call excerpt; full log: `/tmp/foreman-holds-r2.JBUnYl/scratch/calls`. The ledger is `scratch/builds/smoke-1/loop.md` below the same root.

```text
loop_record.py event smoke-1 hold --foreman t5rt --cause missing-rule --state awaiting_approve --fact no_row (world) --reason pull closed before integration
docket hold smoke-1 --reason missing-rule: pull closed before integration --json
launch.py worker recovery smoke-1 --round 1 --packet …/runner-recovery-1.md
loop_record.py runner smoke-1 agent {worker: recovery, terminal: t80, round: 1, inputs: [loop.md]}
validate_result.py recovery …/runner-recovery-1-result.md
docket release smoke-1 --json
loop_record.py event smoke-1 recovery --foreman t5rt --outcome resume --reason same pull reopened --evidence scratch Docket approved the reopened head --resume-at awaiting_approve
closeout.py approved smoke-1
gh pr merge 12 --merge --repo example/scratch --match-head-commit aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
sync-main.py .
closeout.py install smoke-1
launch.py worker writer smoke-1 --round 1 --packet …/runner-writer-1.md
closeout.py retire smoke-1 --close Scratch evidence verified.
launch.py worker follow-up smoke-1 --round 1 --packet …/runner-follow-up-1.md
```

## Not verified

- Live Docket window hold display, real worker startup and relay, live owner gates, or any real repo in drive mode.
- Successful no-ask `retire --keep`, typed owner-resume/abandon, unlinked recovery-owner correlation, or a kill before `approved` writes integrate. These are deliberately not simulated as if the product contracts existed.
- Provider limits occurring after startup, malformed loop reconstruction beyond the prior local safe stop, and simultaneous external Docket mutation after the release lookup.
