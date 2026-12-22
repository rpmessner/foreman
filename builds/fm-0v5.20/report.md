# fm-0v5.20: Owner resume and abandon retirement

## Changed

Commit and passing HEAD: `1246276cdc9a446fd237ac49e2face0f9ae3c8ba`. Foreman main stayed at the brief base `8c522bd644bd52d86e06daa6ba18a3c4675752a9`; no merge was needed. No `tickets/` files changed. The worktree is clean.

`factory.pin`:

```text
4ab2ad2f613cb61d29cd84bf83f20599a81c0fa2 0d214acd98a9854f7652fe72f08ccd23c0a6ffd4424013b9ca036a586af57116
```

`Foreman.BuildMachine.digest/0` and `git -C ~/dev/utils/skills show 4ab2ad2:factory/factory.yaml | sha256sum` both returned `0d214acd98a9854f7652fe72f08ccd23c0a6ffd4424013b9ca036a586af57116`. Skills main advanced during the build without changing the blueprint, recovery worker or validator. The generator was not changed; `mix foreman.factory.generate --check` reported 11 stages, 9 workers, 0 errors.

| Spec row | Change and adapter status |
| --- | --- |
| 7 | `verdict_pass` now targets `writing_design_question`. `start_design_question_writer` preserves the reviewed verdict receipt, then returns a named unavailable refusal. **fm-0v5.10 follow-up** owns the writer. |
| 7a | New `design_question_written` to `filing_design_question`; `file_design_question` returns a named unavailable refusal. **fm-0v5.10 follow-up**. |
| 7b | New claimed `design_question_open`, guarded by `clear`, before `design_pick`; `retire_design_round` returns a named unavailable refusal. **fm-0v5.10 follow-up**. Neither new design state is inferred from the logged design stage. |
| 8, 11 | Same table effects and existing adapters. Row 8 still uses `launch.py round --from`. Row 11 still uses the old split prepare/fill/start; adding `prepare --from` belongs to **fm-0v5.10 follow-up**. |
| 15–16 | Table unchanged. `relay_attempt`, `relay_delivered` and `relay_answer` remain fail-closed; **fm-0v5.8** owns their runtime. |
| 22 | `log_publish` is unchanged. `start_pr_writer` after try-it returns a named unavailable refusal and holds at the publish stage that was already logged. The other writer paths are unchanged. **fm-0v5.10 follow-up**. |
| 24a | New `routing_requires_review` row to `reviewing` with existing `log_review`, `start_reviewer`. Tabled and modeled, with no new event producer; the runner keeps its existing precheck hold. **sk-zss.6 Foreman follow-up**. |
| 27, 29 | Table effects unchanged. An unresolved approval attempt for the recorded pull/head goes to row 35; only a later matching integrate receipt or a matching `cleared` line resolves it. |
| 31 | Comment only. `install` still starts the close-out evidence writer on success. |
| 34 | `log_end` then `retire_keep` use a verified abandonment fact for the current build. After a recorded end, the runner can finish retirement on restart. It records attempt and success and does not retry an ambiguous attempt. No new ask or hold, no second stage write. A live typed owner-abandonment producer is still **sk-xr6.65 / docket-nwi.40**. |
| 35 | Effects unchanged. After recovery launch, `hold-recovery` links the agent receipt to the exact Stage log index. Restart can write a missing link for an already recorded agent without a second launch. |
| 36 | The table orders `log_hold` then `instruct_stop`. Only a typed stop invokes `instruct.py stop`. A restart after logging the hold finishes the stop only if its recorded state proves it was not attempted. |
| 38–39 | `wait` requires the exact question or step from the validated result and verifies it belongs to this ticket. The receipt stores `waits_on` as structured JSON in the existing `evidence` field. The answer path requires the exact ask to be answered/done and no active hold. |
| 40 | New `owner_resume` guarded by `matching_owner_stop`. `instruct_resume` checks the stop, its live instruction-linked hold, note order, terminal/round, and interrupted state. `log_recovery` checks the recorded resume outcome and no active hold before advancing. A restarted runner never requests a second release after a `done` outcome. |

The model renders directly from the generated table. TLC: **166,618 generated, 2,353 distinct, 0 queued**, depth 28, all seven invariants and deadlock check passed. Removing the resume guard or changing the return target violates `OwnerResumeMatchesStop`.

## Red and green evidence

| Seam | Red observed | Green |
| --- | --- | --- |
| Generator | Comparing the live blueprint against the old table: `lib/foreman/build_machine.ex differs from pinned generation`. | Regeneration and `--check` passed. Both snapshot mutations still fail for the named illegal edge at the new YAML array positions. |
| Model | Old model: `unknown model event`, `design_question_written`. Both resume mutants now produce `Invariant OwnerResumeMatchesStop is violated`. | TLC passed; the previous visible try-it mutant still finds the violation, now with two more steps through the design-question states. |
| Pure guard | Constant-false guard gave `{:held, [log_hold: nil, docket_hold: nil, start_recovery: nil]}` instead of the guarded return to `:building`. | Valid facts return to `:building`; missing/wrong hold, wrong round or ticket, wrong return state, newer stop, bad order and already-done outcome all fail the pending-resume guard. |
| Stop and resume | No-op stop mutant left only the `loop_record.py event … hold` call. Restart after a logged but unattempted stop made 0 stop calls, expected 1 (`t6nq`). | `t6nr`: 17 tests, 0 failures. Checks the call order, one stop, one resume receipt, refusal without matching stop, and restart from `recorded`, `seen`, `acting` and `done`. A `done` with active hold emits one diagnostic in the restarted process and never calls `docket release`. |
| Abandon | Removing the retirement continuation gave 0 retire calls after the recorded end, expected 1 (`t6mx`). | Test refuses free-text abandonment, restarts after end before retire, and observes one retire over two starts. Release also exercises the initial table row using a synthetic typed observation. |
| Hold link | Skipping the post-launch link produced `[]` instead of the receipt linking Stage log row 2 to `t80` (`t6mq`). | The record reader folds the link into the hold. With one refused append, restart writes the link with no second launch. |
| Recovery owner | Dropping `waits_on` gave `[]` instead of an owner recovery receipt in both valid-ask tests (`t6mq`). | Missing ID stays held; both question and step survive restart. An unrelated or wrong-ticket resolved ask and early disappearance of the hold do not resume the build. |
| Unavailable effects | Making unavailable effects no-ops advanced to `writing_design_question` and `writing_pr`; filing and retirement returned `:ok` instead of named refusals (`t6mq`). | Separate assertions cover `start_design_question_writer`, `file_design_question`, `retire_design_round`, and the try-it variant of `start_pr_writer`. Each refusal records a hold. |

`t6nb` passed 46 focused runner, generator, snapshot and model tests. `t6nr` reran the stop/resume tests and the stricter pure guard after the review fix. Offline `docket check` in the main checkout returned `valid: true` and no errors, with existing record publication warnings.

## Real script probes

Ran `cd /tmp/fm-0v5.20-probe.4HlJ4U && python3 -B probe.py`. The script runs the real dispatch CLIs in scratch Git repos with fixture Docket and Herdr commands. Help for all three new command forms was checked from the same scratch directory.

```text
instruct.py stop x-1 cbc0cfd5da57
  done cbc0cfd5da57 t2 state=live status=idle held
instruct.py outcome x-1 c3a994f324a6 seen --evidence verified stop cbc0cfd5da57
  seen c3a994f324a6
instruct.py outcome x-1 c3a994f324a6 acting --evidence verified stop cbc0cfd5da57
  acting c3a994f324a6
instruct.py outcome x-1 c3a994f324a6 done --evidence verified stop cbc0cfd5da57
  refused: Command '('docket', 'release', 'x-1')' returned non-zero exit status 2.
instruct.py status c3a994f324a6
  done c3a994f324a6 x-1 verified stop cbc0cfd5da57
instruct.py outcome x-1 c3a994f324a6 done --evidence verified stop cbc0cfd5da57
  refused: illegal transition done -> done
loop_record.py event demo-1 hold-recovery --foreman t88 --hold-index 2 --recovery t99
  demo-1: hold-recovery at select
closeout.py retire x-1 --keep owner abandoned --abandon
  check_retire x-1: ok
  sync_main main: ok
  ticket x-1: kept open
  build_previews x-1-build: ok
  try_it_previews try-it-x-1: ok
  remove_tree /tmp/tmpiy37h5_k/build: ok
  remove_branch feat/demo: retired a build with no changes
```

After the injected release failure, Docket still had `waits_on: instruction:cbc0cfd5da57`; `instruct.py` had already recorded `done`. Foreman waits for the exact hold to clear rather than retrying `done` or calling release itself. The hold-link command appended a receipt with `hold_index: 2, recovery: t99`. The retire command did not change the end receipt or call `docket question`, `step`, `hold`, or `stage`. `validate_result.py recovery /tmp/fm-0v5.20-probe.4HlJ4U/recovery.json` returned exit 0 with `waits_on: demo-s-0123456789abcdef`, and exit 1 with `waits_on must be a non-empty string` when the field was absent.

## Scratch release

Built with `MIX_ENV=prod ERL_FLAGS='+S 4:4' nice -n 19 mix release foreman --overwrite`. Ran the built release with `bin/foreman eval 'Code.require_file("/tmp/fm-0v5.20-probe.4HlJ4U/release_smoke.exs")'` in Herdr `t6ns`, setting discovery to `/tmp/fm-0v5.20-release.IAM7ic` and dispatch to its `dispatch/` directory. Exit 0. All Docket, dispatch and worker calls in this run were stubbed. The stop/resume build restarted between stop and resume, and finished through normal close-out. The separate abandonment injected a synthetic typed owner observation, ended, retired and restarted without a second retirement. Full call log: `/tmp/fm-0v5.20-release.IAM7ic/repo/calls`.

```text
loop_record.py event smoke-1 hold --foreman t6ns --cause owner --state closing --fact stop instruction 123456abcdef --reason Owner stop instruction 123456abcdef
instruct.py stop smoke-1 123456abcdef
instruct.py outcome smoke-1 abcdef123456 seen --evidence verified stop 123456abcdef
instruct.py outcome smoke-1 abcdef123456 acting --evidence verified stop 123456abcdef
instruct.py outcome smoke-1 abcdef123456 done --evidence verified stop 123456abcdef
loop_record.py event smoke-1 recovery --foreman t6ns --outcome resume --reason Owner resume instruction abcdef123456 --evidence verified stop 123456abcdef --resume-at closing
closeout.py retire smoke-1 --close Scratch close-out evidence.
```

```text
loop_record.py stage smoke-2 --to end --reason owner abandoned --evidence {"owner_abandonment":{"build_started_at":"2026-12-19T21:52:00Z","evidence":"Synthetic typed owner fact","kind":"abandon","reason":"Owner ended the scratch build","ticket":"smoke-2"}} --foreman t6ns
closeout.py retire smoke-2 --keep Owner ended the scratch build --abandon
```

## Review notes

- **Standards — Ready.** The generated table owns the transitions and row 36 effect order; restart bookkeeping finishes an existing effect without making a second state transition. No generator, FSM DSL, design adapter or ticket edits. Declined to judge dispatch internals outside the probed contracts.
- **Spec — Ready within the brief.** Fixed the case where the `log_publish` effect had already recorded publish before the unavailable try-it writer: the hold now points to `writing_pr`, not `trying`. Existing design round and split relaunch adapters are preserved. Declined to judge the deferred design, relay and routing work listed above.
- **Risk — Ready within the brief.** Fixed the resume guard to bind the target to the recorded state even at the pure machine seam. Fixed the early-clear case where an unconsumed recovery owner result could otherwise be skipped; the runner now validates the result and reads the exact ask. The release smoke and scratch contract probes prove the stop/receipt/hold ordering at the running artifact and CLI seams. The check and script are separate operations; this does not prove safety against simultaneous out-of-band editing of Docket or loop records. Once an abandon attempt has been recorded, an ambiguous exit is held for inspection, not retried. Declined to judge a live owner-abandonment producer, which does not exist at this pin.

## Final gates

Recorded command list: `mix precommit`. From `~/dev/utils/foreman`:

```sh
nice -n 19 env ERL_FLAGS='+S 2:2' \
  FOREMAN_SKILLS_CHECKOUT="$HOME/dev/utils/skills" \
  HOUSE_GUARD_CHECK_FILE="$HOME/dev/utils/skills/pi/house-guard/check-file.py" \
  python3 "$HOME/dev/utils/skills/skills/dispatch/scripts/closeout.py" gate fm-0v5.20 --gate 'mix precommit'
```

`t6nt` exited 0: `check_gate fm-0v5.20: ok` and `gates chore/fm-0v5.20-pin-owner-resume: ok`. `builds/fm-0v5.20/gates.json` records exit 0 at `1246276cdc9a446fd237ac49e2face0f9ae3c8ba`. No compile warnings. `git diff --check` is clean against the brief base.

On that same HEAD, `t6pn` ran the following in order under `nice -n 19`, with `ERL_FLAGS='+S 4:4'` and the same skills and guard settings:

| Command | Seed | Result |
| --- | --- | --- |
| `mix test --warnings-as-errors --max-cases 4` | 187340 | 248 tests, 0 failures, 1152.3 s |
| `mix test --warnings-as-errors --max-cases 4` | 76956 | 248 tests, 0 failures, 1253.9 s |
| `mix test --warnings-as-errors --max-cases 1` | 792349 | 248 tests, 0 failures, 1155.3 s |

All scratch command terminals exited and are left for coordinator cleanup: `t6kr`, `t6m5`, `t6md`, `t6mq`, `t6mx`, `t6nb`, `t6nq`, `t6nr`, `t6ns`, `t6nt`, `t6pn`. No child agents, live drive, browser work, push or PR.

## Not verified

- Live owner abandonment remains unavailable without the typed Docket producer. The release checked the executor using a synthetic typed fact, and restart after recorded end using a separate test. An interruption after the retirement attempt receipt but before a confirmed result requires inspection.
- An already-recorded resume `done` cannot be replayed through `instruct.py` to retry a failed release. Verified the refusal and the runner's safe wait in scratch; no live hold was cleared.
- No live rollout, concurrent external record editing, or deferred relay/design/routing executor work was exercised.
