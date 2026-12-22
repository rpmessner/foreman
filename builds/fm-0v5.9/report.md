# fm-0v5.9 build report

**Partial acceptance.** Commits `68562cccddc2ef4d65aa805371a3a0224d2245d1` and `c0b882220624e9049deef3a9dddaf3c8ef550e51` on `feat/fm-0v5.9-holds`, against `932d5e4827acf0b8ea86d41c6b7658d2fce43ddd`. The scratch hold/recovery path runs to end. The table and `factory.pin` are unchanged. No real repo was driven, no real worker started, and no real pull or merge was attempted. Skills and owner-protocol gaps below prevent full acceptance.

## Changes

- `lib/foreman/runner/hold.ex` interprets the hold and recovery effects in the generated table. The runner records the interrupted state and fact in `loop.md`, writes the Docket hold, and starts one recovery worker with the loop, hold facts, and any available stopped-terminal screen as evidence. The worker address goes in the next `Runner` agent receipt. The runner does not infer an outcome from a screen.
- The runner rebuilds the hold and the associated worker from the ledger. Held builds reject unrelated facts. The release path rechecks the recorded hold, validates the result after the worker's native turn ends, and resumes only on the table's interrupted-state edge. A recovery result of `owner` keeps the hold and logs the wait. An unsubstantiated `abandon` result is reported, not acted on.
- Docket owner holds and stop instructions take the owner-hold row and start no worker. `instruct.py stop` owns interrupt, lookup, and outcome persistence. An ordinary instruction takes priority over normal work, enters recovery if the build is live, and stays pending without another hold or launch if the build was already held. The runner prints that pending notice once per instruction per runner process. Before a build has a loop, a pending instruction defers Go pickup with one notice and no Docket write; pickup is eligible again when the instruction no longer appears in the pending list.
- An unknown publish, approval, or guarded merge reply enters durable `result-unknown`. A journaled recovery does not authorize replay of the uncertain call. A new authoritative stage can advance the runner.

## Red and green evidence

Tests are in `test/foreman/runner_test.exs`. Rows in the brief are offset by one around abandon; below, row numbers follow decision 20 (34 abandon, 35 fault holds, 36 owner hold, 37–39 recovery).

| Seam | Test and observed red |
| --- | --- |
| 1. Causes | `a closed pull records a missing-rule hold and starts one recovery worker`: baseline held only locally with `{:not_implemented, :log_hold}` and no `return_to` (seed 814354). `usage-limit is recorded and starts a fresh recovery worker`: expected `usage-limit`, got `launch-failed` (626114). The separate `timeout`, `agent-failed`, `launch-failed`, `result-unknown`, and `install-failed is recorded and starts a fresh recovery worker` tests passed their first isolated run after the common hold interpreter landed; no independent failing-first run was captured for those five. |
| 2. Held ignores facts | `held build ignores unrelated facts while the other build advances`: mutation letting `reported` reach row 35 returned `{:error, :repo_no_longer_clear}` instead of `{:error, :held}` (773250); it had already tried recording another hold. Green also submits Approve, Go and answer facts. |
| 3. Recovery return and owner wait | `recovery resume to awaiting_approve stays on the recorded edge`: baseline `:held`, expected `:awaiting_approve`; `recovery owner to owner stays on the recorded edge`: no owner wait event (372936). `recovery resume to merging stays on the recorded edge` confirms wrong-state refusal and no release; its first run already passed the stay-held assertion. |
| 4. Owner hold and release | `owner's Docket hold records the interrupted state and release does not start recovery`: no owner hold event in `loop.md` (517010). Green checks one hold, a resume record, and no recovery worker or redundant Docket release. |
| 5. Abandon | `an explicit abandon logs end and does not retry unavailable retire`: `{:not_implemented, :log_end}` instead of the expected `retire_keep_unavailable`. `recovery cannot abandon on free-text evidence`: no diagnostic (164462). Tests prove fail-closed retirement, not successful `retire --keep`. |
| 6. Instructions | `a stop instruction wins over Approve and is neither interrupted nor recorded twice` and `ordinary instruction on a live build wins over Approve and reaches recovery once`: `:merging`, expected `:held` (71933). `ordinary instruction on an owner hold stays pending across restart without starting recovery`: no pending notice (213637). `a pending instruction defers Go pickup before there is a loop`: `:briefing`, expected `:waiting` (40798). Green (516951) checks no step or Docket write, one notice, and normal launch after the instruction clears. |
| 7. Unknown calls | `interrupted approved`, `interrupted guarded_merge`, `interrupted publish`, and `interrupted restart_integrate holds and does not replay after recovery or restart`: each became held again after recovery/restart instead of remaining at `:merging` or `:publishing` (439539). |
| 8. Restart held | `interrupted restart_integrate holds and does not replay after recovery or restart`: dropping the durable hold in a mutation caused the resumed build to stay `:held`, not `:merging` (305881). Green asserts one hold and one recovery record, no approval retry, and the same `return_to` after restart. |
| 9. Isolation | `held build ignores unrelated facts while the other build advances`: requiring an empty repo-wide hold list stopped `demo-2` in `:building` instead of `:reviewing` (605648). Green starts its reviewer while `demo-1` remains held. |

Acceptance 18: seam 1 and the release smoke prove the closed-pull fault, `missing-rule` record, Docket hold call, and recovery launch with the build record. Seams 2–4 and 7–9 prove the interrupted-state edge, held isolation, and no replay. The installed Docket CLI returned the expected hold/release shapes in unregistered scratch repo `/tmp/foreman-hold-docket.WrCZ0u`. The real `loop_record.py` appended `hold at build` and `recovery at build` there, and real `validate_result.py recovery` accepted the release smoke result. Two real skills go-state fixture tests (`test_session_scope`, `test_scoped_legacy_reads`) passed. The real `instruct.py` scratch probe returned the pending `{id,ticket,kind}` row, accepted `seen`, `acting`, and `done` in order, and then returned `[]`. Only a later authorized live run can show this hold in the owner's Docket window.

## Built release in Herdr

`MIX_ENV=prod mix release foreman --overwrite` on `c0b8822`, then `bin/foreman eval 'Code.require_file("/tmp/foreman-hold-smoke.AwBMka/smoke.exs")'` in `t5h6`, with `/tmp/foreman-hold-final.WBqFcW` as the scratch discovery root and its `dispatch/` as the dispatch directory. All Docket, Herdr observations, dispatch effects, and the `gh` executable were stubs; the only actual Herdr terminal was the release. Exit 0. I issued `hc kill t5h6` after exit. The coordinator removed it and initial smoke terminal `t5dt`; `hc get --json` returned `not_found` for each.

```text
16:44:00 scratch smoke-1 HOLD missing-rule: pull closed before integration
16:44:04 scratch smoke-1 AGENT recovery t80
16:44:13 scratch smoke-1 merge-approval → integrate (approved)
16:44:18 scratch smoke-1 AGENT writer t81
16:44:18 scratch smoke-1 integrate → close-out (merge_verified)
16:44:22 scratch smoke-1 AGENT follow-up t82
16:44:25 scratch smoke-1 close-out → end (scratch evidence)
scratch smoke: held → awaiting_approve → merging → closing → done
```

Stub call log excerpt; full log is `/tmp/foreman-hold-final.WBqFcW/scratch/calls`, with the corresponding `scratch/builds/smoke-1/loop.md`:

```text
loop_record.py event smoke-1 hold --foreman t5h6 --cause missing-rule --state awaiting_approve --fact no_row (world) --reason pull closed before integration
docket hold smoke-1 --reason missing-rule: pull closed before integration --json
launch.py worker recovery smoke-1 --round 1 --packet …/runner-recovery-1.md
loop_record.py runner smoke-1 agent {worker: recovery, terminal: t80, round: 1, inputs: [loop.md]}
validate_result.py recovery …/runner-recovery-1-result.md
docket release smoke-1 --json
loop_record.py event smoke-1 recovery --foreman t5h6 --outcome resume --reason same pull reopened --evidence scratch Docket approved the reopened head --resume-at awaiting_approve
closeout.py approved smoke-1
gh pr merge 12 --merge --repo example/scratch --match-head-commit aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
sync-main.py .
closeout.py install smoke-1
launch.py worker writer smoke-1 --round 1 --packet …/runner-writer-1.md
closeout.py retire smoke-1 --close Scratch evidence verified.
launch.py worker follow-up smoke-1 --round 1 --packet …/runner-follow-up-1.md
```

A second scratch release in `t5fk` exited 0: `linked owner answer: held → building without launch or duplicate release`. It starts with a Docket hold linked to a question, then observes that exact question answered and the hold gone. The resulting recovery entry names the question. Source and records: `/tmp/foreman-owner-answer.Zfcgxc/`. I issued `hc kill t5fk` after exit; the coordinator removed it, confirmed by `hc get t5fk --json` returning `not_found`.

The release also detected that the live skills factory digest (`38529f9…`) differs from the compiled digest (`0b340d3…`). No new selection was attempted. Pin work belongs to fm-0v5.18.

## Script and Docket contracts

- `loop_record.py event T hold --foreman ADDRESS --cause CAUSE --state STATE --fact FACT --reason REASON` appends a stage-log event. `--recovery ADDRESS` is optional at append time. `event T recovery --foreman ADDRESS --outcome resume|owner|abandon --reason REASON --evidence EVIDENCE` needs `--resume-at STATE` exactly for `resume`. `runner T agent JSON` is the existing address/worker/harness/model/head/round/inputs receipt. `stage T --to end --reason 'owner abandoned' --evidence EVIDENCE --foreman ADDRESS` uses the blueprint wildcard end edge.
- `docket hold T --reason 'CAUSE: REASON' --json` creates a `rescope` hold. `docket hold --list --json` is a flat object keyed by ticket (confirmed in scratch); the fields include `reason`, `waits_on`, `by`, `at`, `approved_at`, and `owner`. `docket release T --json` returns the JSON string `"T"`. `docket question ls --json` returns question rows; only an answered ID matching the recorded hold target counts as a linked answer. Ordinary PR waits are ignored as vetoes. `docket pull show` can return `reason: closed` at exit 1 with JSON and does not distinguish CLOSED from MERGED; when Foreman has no integration receipt, it conservatively stops. Docket reads that may clean records, and writes, use may-act semantics.
- `launch.py worker recovery T --round N --packet PATH` returns `address`, `worker`, `round`, `harness`, `model`, and `timeout_seconds`. `hc get ADDRESS --json` supplies native terminal `state` or `status.state` and `turn`. `hc read --json --lines 30 ADDRESS` is optional packet evidence only. `validate_result.py recovery PATH` returns validated `outcome`, `reason`, `evidence`, and `resume_at` for `resume`; the runner compares this with the result bytes. `launch.py fallback T` is for the recovery agent, not a Foreman effect. `launch.py start`/`Check launch` can report `usage limit on … at startup`; Foreman does not guess a provider limit from a running agent's screen.
- `go-state.py` includes ordered `{id,ticket,kind}` `pending_instructions` even when it exits 4 with an empty board. `instruct.py stop T ID` owns the confirmed interrupt, instruction Docket hold, and outcome notes; `instruct.py outcome T ID seen|acting|paused|done --evidence TEXT` owns acknowledgement and reconciliation. Ordinary recovery packets direct the agent to that contract; the runner does not attest work the agent did.
- `closeout.py approved T` writes the integrate stage and prints the exact pinned merge line. `closeout.py publish T --title TITLE --gate CMD` has its existing `pr-written` receipt. `closeout.py retire T --close EVIDENCE` is unchanged. The `--keep` gap is below.

## Unavailable effects, guards and remaining work

- **fm-0v5.8:** `start_answerer`, `relay_answer`. Asking/answering a build question and supplying its underlying interrupted state is this sibling's work.
- **fm-0v5.10:** `start_presenter_for_images`, `start_mockup_reviewer`, `retire_design_round`, `start_design_question_writer`, `launch_round` (design and try-it), `start_build_briefer`, `launch_design_round`, `log_try_it`, `start_presenter`, design variants of `launch_prepare`, `launch_fill`, `launch_start`, and the try-it variant of `log_publish`. `visible_and_not_picked` and `not_visible_or_picked_or_specified` already exist as pure guards; the pick/design facts belong to this sibling. No generated pure guard remains unimplemented.
- **fm-0v5.12:** separate records-PR approval/integration job; the existing build effect only publishes that PR.
- **fm-0v5.9 / skills: row 34 `retire_keep`.** The row needs `closeout.py retire T --keep REASON` with no next ask. The installed script in scratch exited 2: `refused: --keep requires exactly one of --step, --question or --waits-on; --copy/--then and run sheet options need --step, --option/--recommend/--evidence need --question`. It also refuses `--waits-on owner`. Smallest compatible addition: an explicit no-ask abandon form of `--keep` that accepts an already recorded end, skips owner-ask creation and a second end write, and retains existing safety checks for retiring artifacts. Foreman logs end for an explicit owner event, stops, and reports retirement unavailable. It does not manufacture an ask or delete anything.
- **fm-0v5.9 / skills: owner facts and attachment.** The append-only hold script cannot attach the recovery address after launch; a linked address/receipt operation would close that gap. `go-state.py` uses `ordinary` for resume and every other free-text instruction. Recovering after a stop needs a typed owner release that can feed row 39, or a new held-to-held recovery-delivery row that explicitly permits acting on a new owner instruction. The existing row 36 starts no worker and row 35 must not rerun on held. Waiting has no instruction transition either: an instruction there defers Go without writing a hold, and needs to be resolved outside this runner. A typed owner abandonment fact (or a verifiable linked owner-answer ID in the recovery result) is needed to drive row 34 from observations. The worker's free-text evidence cannot authorize it. A recovery-owner result also lacks a typed question/step reference; a Docket hold must actually clear before row 39 can proceed.
- **fm-0v5.9 / skills: approved before its receipt.** A lost approval/merge reply and restart after a durable integrate stage are covered. A crash of Foreman during `closeout.py approved` before that receipt remains indistinguishable from an unattempted approval. A durable attempt marker tied to the pull/head, recorded before starting that may-act call, would close the gap. Do not deploy assuming this window is covered.

## Review findings

- **Standards:** the generated table still chooses the transition. The adapter filters facts that are not actionable while held rather than letting generated miss rows run the hold effects again. The script-level hold/release privileges are scoped to recovery; ordinary effects still use `Drive.clear`. No Important code-standard finding remains. Design, question, watcher and naming behavior were not reviewed.
- **Spec:** the scratch path and restart are exercised. The unresolved requirements are the script/owner contracts above; do not mark the ticket complete. A loop that cannot be parsed or trusted still takes the pre-existing local `rebuild` hold; it cannot provide a durable interrupted-state record to the recovery worker. The fixture read tests do not prove real console/UI behavior.
- **Risk:** load-bearing fact: a held build cannot reach unrelated may-act rows, and resuming an uncertain integration/publish does not repeat its command. Proof level 4 for the no-replay and second-build tests; level 5 for closed-pull recovery in the scratch release. Fixed review findings: verify the runner's Docket hold before launching recovery, compare the fresh hold before releasing it, and do not let a recovery resume bypass a still-pending instruction outcome. Docket release has no atomic compare-and-release token; a concurrent change after the final lookup is not covered. The scratch release ran only stub effects.

## Merge note for main `135fe1d`

The coordinator notified me of the tip move; I did not fetch or merge. The hold work does not depend on the previous pin or row 29's `regate` effect. The question branch adds an optional fourth `Build.observe` argument (keeping `/3`) and edits the same `Build`, `Repo`, and `Records` paths. Merge resolution must keep that argument and question facts, while preserving the held and pending-instruction vetoes. If a hold interrupts `:asked`, carry the question's existing underlying `return_to`; the unchanged recovery row cannot resume to `:asked`. Verify that overlap after the coordinator merges main.

## Final gates

- An initial direct precommit in `t5dx` stopped at formatting; `mix format` fixed it before the subsequent checks.
- Prior commit `68562cc`: direct precommit `t5dy`, recorded precommit `t5fc`, and serial `mix test --warnings-as-errors --max-cases 1` in `t5fj` all exited 0. Direct and serial reported 166 tests, 0 failures. Direct reported factory `11 stages, 9 workers, 0 errors` and TLC `63129 states generated, 1065 distinct states found`.
- `docket check` in main returned `valid: true`; `git diff --check` passed. There is no diff in `factory.pin`, generated rows, or `tickets/`.
- Final recorded gate `t5fv` exited 0: `check_gate fm-0v5.9: ok` and `gates feat/fm-0v5.9-holds: ok`. `builds/fm-0v5.9/gates.json` pins passing HEAD `c0b882220624e9049deef3a9dddaf3c8ef550e51`. Exact gate list: `mix precommit`. Launched in main as `nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.9 --gate 'mix precommit'`, with `ERL_FLAGS='+S 2:2'`, `FOREMAN_SKILLS_CHECKOUT=~/dev/utils/skills`, and `HOUSE_GUARD_CHECK_FILE=~/dev/utils/skills/pi/house-guard/check-file.py`.
- At `c0b8822`, sequential full and serial runs in `t5hb` exited 0. `mix test --warnings-as-errors --max-cases 4`: 167 tests, 0 failures (seed 295375, 537.9 s); `mix test --warnings-as-errors --max-cases 1`: 167 tests, 0 failures (seed 173124, 712.7 s). `git status --short --branch` showed a clean `feat/fm-0v5.9-holds` afterward.
- Release terminals `t5dt`, `t5fk`, and `t5h6` were killed after exit and removed by the coordinator. Final validation terminal `t5hb` exited 0; I issued `hc kill t5hb` after capturing the output. Earlier validation terminals: `t5dn`, `t5dx`, `t5dy`, `t5fc`, `t5fj`, and `t5fv`. No test agents were started.

## Not verified

- Real held ticket in the owner's Docket window, real worker startup/propagation, real owner authorization, or any live drive rollout.
- Successful `retire --keep` with no next ask; automatic owner abandon; automatic owner resume via an ordinary instruction after a stop; owner step/question correlation without a linked hold; kill before `approved` writes integrate. See contract gaps above.
- A real provider limit arising after startup, malformed loop reconstruction beyond the local safe stop, or all possible stage mutations by an external actor while a build is held.
