# fm-0v5.5 build report

**Regenerated `lib/foreman/build_machine.ex`.** Only the module description and guard delegates changed. The pin, digest, states, events, effects, row order, and generated build-machine document are unchanged. `mix precommit` regenerated both artifacts from the pin and found no difference. No file under `tickets/` changed.

## What changed

- The release starts the runner supervisor, discovers tracked main checkouts, and gives each repo its own supervisor and each build its own process. `ready-repos.py` supplies candidates; `docket repo status --json` confirms registration because the script also returns legacy and unregistered checkouts as `tracker: files`.
- Repo processes read dispatch, Docket, stage-log, report, review, and Herdr records. Restart does not replay effects. Inconsistent rebuild evidence holds the affected build in memory and prints `HOLD rebuild`. No new durable store or Docket hold is written by the rebuild code.
- `Foreman.RepoMachine` reconciles watch, drive, park, and coordinator facts. The interpreter rereads mode, park, coordinator, and owner holds before claiming a row. Selection also checks current Go, slot evidence, the absence of a loop, and the live factory digest. Existing builds can still step on the compiled table after a digest change.
- Startup, the 60-second timer, and each stdin line cause a read. The text of a wake never supplies evidence. Effects are named data interpreted by a callback; the production callback refuses effects that have not shipped.

## Red-to-green evidence

The runner tests use temp repos and fake dispatch, Docket, and Herdr commands through `Foreman.Command.run/2`. No real agent or repo action ran. The repo-machine test exercises every combination of state, mode, park, and coordinator presence.

| Seam | Test | Observed red |
| --- | --- | --- |
| 1 / acceptance 5 | `restart reconstructs review and merge approval without repeating work` | The empty runner returned no repo/build map: `BadMapError`, got `nil` at the assertion. The green test runs both starts in drive mode, receives no effect, and compares both `loop.md` files byte for byte. |
| 2 | `a live reviewer and same-head verdict hold only that build on rebuild` | Expected `:held` with `cause: :rebuild`; got `:reviewing`. The other build stayed at `:awaiting_approve`. |
| 3 | `DriveOnlyWhenClear and NoStepOutsideDriving hold for every state and fact combination` | Expected `{:paused, []}`; the stub returned `{:watching, []}`. |
| 4 | `the claimed step rereads mode after the poll, instead of trusting cached driving` | Without the fresh read, the stub switched drive to watch during the queue read but the runner reported `:driving`, not `:watching`. Green also asserts no effect. |
| 5 / acceptance 8 | `park and unpark stop and resume only the affected repo on poll` | With the repo gate removed, the parked repo remained `:driving`, not `:paused`. Green checks the other repo starts independently and unpark resumes only the first repo. |
| 6 / acceptance 10 | `missing mode or watch only reads; drive then watch take effect on the next poll` | With the repo gate removed, missing mode produced `:driving`, not `:watching`. Green checks drive lets the build step and watch stops the next build. |
| 7 / acceptance 19 | `a live repo coordinator takes over within one poll without a duplicate step` | With the repo gate removed, coordinator takeover left the repo `:driving`, not `:watching`. Green checks no second prepare effect. |
| 8 / acceptance 9 | `a live digest change latches selection off once while in-flight work advances` | With the digest latch bypassed, restoring old bytes made the ready build enter `:briefing` instead of staying `:waiting`. Green checks one notice, a report-to-review step with stub effects, a close-out build reaching `:done`, and selection resuming only at a restart with matching bytes. It does not build a new pin. |
| 9 | `stdin wakes a read immediately but the message is not report evidence` | With stdin reads disconnected from the poller, the expected second `go-state.py` call never came: count `1`, expected `2`. Green verifies that even a report-shaped line does not move a build without its report. |
| 10 | `stage, hold, and agent terminal lines match decision 16 exactly` | The ASCII-arrow mutant emitted `02:03:04 scratch demo-1 build -> review (reported)`; the exact `→` assertion failed. Green asserts all three complete lines. |

The extra tests check that an unavailable effect never advances the build or repeats its hold line, that an unranked queue respects the repo cap, and that the checked-in repo-machine document matches the compiled table.

## Built release in Herdr

Built with `MIX_ENV=prod ERL_FLAGS='+S 2:2' nice -n 19 mix release foreman --overwrite`. Terminal `t49m` ran `bin/foreman start` in `_build/prod/rel/foreman` with real house guards and a scratch dispatch registry returning `[]`. `hc read t49m --lines 12` after `hc send t49m '[demo-1 report] not-in-records.md'` showed:

```text
foreman 0.1.0 started
[demo-1 report] not-in-records.md
```

The second line is the PTY echo. The stub registry call count rose from 1 to 2 after the send, before the 60-second timer could fire. Both `t49m` and the earlier smoke terminal `t48s` were killed and removed. `hc ls --all --json` confirmed neither remained, and both scratch folders were removed. The last commit only changed test-directory naming; the release contained the same production sources. No child agent sessions or previews were started.

## Deferred guards and effects

Implemented guards: `clear` and `go_unclaimed_slot_free_and_digest_matches`. The remaining guard functions raise rather than granting permission.

| Ticket | Guard names still unimplemented | Effect names still unimplemented |
| --- | --- | --- |
| fm-0v5.6 | None | Repo-machine `watch_record` |
| fm-0v5.7 | `not_visible_or_picked_or_specified` (shared with .10), `not_visible`, `approve_names_current_head`, `regate_passes`, `regate_fails` | `launch_prepare`, `start_briefer`, `launch_fill`, `launch_start`, `log_review`, `start_reviewer`, `log_publish`, `start_pr_writer`, `launch_fix_round_with_stuck_review_model_policy`, `launch_sent_back_round`, `publish_with_brief_gates`, `print_pr_line`, `start_reviewer_with_log`, `approved`, `run_guarded_merge`, `regate`, `sync_main`, `install`, `retire_close`, `start_follow_up`, `publish_records_pr` |
| fm-0v5.8 | None | `start_answerer`, `relay_answer` |
| fm-0v5.9 | `return_to_or_edge` | `log_end`, `retire_keep`, `log_hold`, `docket_hold`, `start_recovery`, `docket_release`, `log_recovery`, `wait` |
| fm-0v5.10 | `visible_and_not_picked`, `visible`, the picked/specification cases of `not_visible_or_picked_or_specified` | `start_presenter_for_images`, `start_mockup_reviewer`, `retire_design_round`, `start_design_question_writer`, `launch_round`, `start_build_briefer`, `launch_design_round`, `log_try_it`, `start_presenter`; also uses the shared prepare, fill, start, and publish effects |

Holds are local until .9 wires durable holds and recovery. Row-specific result interpretation, including design, question, and review substates, belongs to the tickets above. Decision 9's live `hc events` subscription is not wired: this ticket's waits use polling and stdin; the runner reads Herdr's labelled `hc ls --json` facts and does not read screen text. The current command runner does not stream stdout. Agent-turn subscriptions need a guarded streaming seam when the agent rows land.

## Review notes

Reviewed `7836fb9c3bfbbe3bb065ba155a5bc51a8454f858...HEAD`, Standards then Spec then Risk. No open Critical or Important findings within the ticket slice.

- **Standards.** `lib/foreman/repo_machine.ex` owns repo decisions and emits data. `lib/foreman/runner/build.ex` uses the generated build table for claimed steps. Startup reconstruction restores recorded state without replay. Neither the DSL nor the existing command runner changed. Declined: actual effect implementations and rollout policy for real repos.
- **Spec.** Fixed approval waits being lost on structured nonzero Docket replies (`runner/commands.ex`) and added record revalidation before stepping (`runner/records.ex`). Verified the ten seams above. Declined: a real pin bump, live owner actions, watch-record writes, and effects assigned to later tickets.
- **Risk.** The safety fact is that cached driving never authorizes a step. The fresh-read mutant failed against fake commands, and the unimplemented-effect check verified that the production interpreter cannot advance or write a loop for that effect. Fixed scratch-name collisions across parallel BEAM instances by including the OS PID. Docket's queue, hold, capacity, and pull queries can retire stale holds internally, so calls that use those queries declare `may_act` for the watchdog. The Docket registry check is still limited to candidates under the configured discovery root; a registry-only checkout outside that scan is not discovered. Real tracked repo startup and the later worker effect integrations were not tested.

## Commits and final gate

- `1b399dbda73ae4f5573f988fa7fa5329db8a852a` runner, fixtures, and docs
- `cc431f5faa4bd971afd1412c03f4aee68620787d` isolate fixture roots across BEAM instances (passing HEAD)

The recorded gate command list is one command: `mix precommit`. Recorded from the main checkout with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` set, `ERL_FLAGS='+S 2:2'`, and `nice -n 19`:

```sh
(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.5 --gate 'mix precommit')
```

```text
check_gate fm-0v5.5: ok
gates feat/fm-0v5.5-repo-machine: ok
```

`gates.json` records exit 0 at `cc431f5faa4bd971afd1412c03f4aee68620787d`. The full suite passed twice in a row at `--max-cases 4` before the fixture-name fix, plus once at `--max-cases 1`. After the fix, the recorded `mix precommit` and then both `mix test --warnings-as-errors --max-cases 4` and `mix test --warnings-as-errors --max-cases 1` passed. Both explicit final runs returned 81 tests, 0 failures, with no warnings. `docket check` in the main checkout returned `valid: true` with existing warnings on unrelated tickets. The build worktree is clean.
