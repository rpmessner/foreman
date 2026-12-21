# fm-0v5.15 — Read Phase W tally counts from skills

## What changed

`foreman tally` calls the guarded, read-only `loop_record.py tally --json` once. It renders the existing summary and Phase W lines from that response. Foreman no longer calculates the followed-build total, disagreement-reset streak, bar verdict, review timing, or recovery/fallback/hold counts. The review violation total is validated but not printed, matching the prior Foreman report. Local watch matching and fully followed attempt selection remain only for the inferred-input line.

An absent `phase_w` prints zeros and `Phase W bar: not met`. Invalid JSON, an invalid response shape, or a failed script does not print a report.

## Evidence

Before removing the local calculations, I compared their output with the real script’s `tally --json` on all five checkpoints from the original Foreman tests, plus both release fixtures. No count or verdict differed. The tuples below are `followed, streak, bar, review entries/missing-or-repeated/same-second, recovery/fallback/hold`:

| Fixture | Foreman base and skills results |
|---|---|
| Ten complete plus partway and unwatched | `10, 5, met, 5/0/0, 0/0/0` |
| After a disagreement and one more agreement | `12, 1, not met, 5/0/0, 0/0/0` |
| Review and event window | `6, 5, not met, 5/0/0, 1/1/1` |
| After a same-second exit | `7, 5, not met, 5/0/1, 1/1/1` |
| Inference window | `6, 3, not met, 5/0/0, 0/0/0` |
| Ten complete with one marked agreement each | `10, 5, met, 5/0/0, 0/0/0` |
| No watch lines | `0, 0, not met, 0/0/0, 0/0/0` |

The test stub uses JSON captured from the real script. Red: `mix test test/foreman/tally_test.exs` printed raw JSON and invented a zero bar when the recorded script result said 10 followed. After adding the `--json` flag but before decoding, malformed JSON and a malformed Phase W object still returned `{:ok, report}`. The script-failure test was already green: the existing command failure path was retained. Green: `mix test test/foreman/tally_test.exs --max-cases 4 --warnings-as-errors` reported 7 tests, 0 failures. The original inference fixture still reports 3 of 45 changes.

### Built release

Built with `MIX_ENV=prod nice -n 19 mix release foreman --overwrite` in Herdr `t5sn`; ran `_build/prod/rel/foreman/bin/foreman tally` against scratch Git repos using the real skills script in `t5sq`. The smoke harness asserted exact stdout equality with [the fm-0v5.6 round 2 report](../fm-0v5.6/report-r2.md) for ten followed builds. Both commands exited 0.

Ten followed builds:

```text
builds with a stage log: 10
whole flow (select through close-out): 10 of 10
off-graph steps: 0 in 0 builds
last 5 builds clean: yes (5 of 5 available)
runner watch: 90 agree, 0 disagree (0 with no matching row)
followed from select to end: 10 of 10
last 5 agreed: yes (5 of 5 consecutive followed builds)
Phase W bar: met
last 5 followed builds — agreed on inferred inputs: 5 of 45 changes
last 5 watched builds — reviews: 5 entries, 0 missing or repeated entry times, 0 same-second exits
last 5 watched builds — events: 0 recovery, 0 fallback, 0 hold
```

One logged build with no watch lines:

```text
builds with a stage log: 1
whole flow (select through close-out): 1 of 10
off-graph steps: 0 in 0 builds
last 5 builds clean: no (1 of 5 available)
followed from select to end: 0 of 10
last 5 agreed: no (0 of 5 consecutive followed builds)
Phase W bar: not met
last 5 followed builds — agreed on inferred inputs: 0 of 0 changes
last 5 watched builds — reviews: 0 entries, 0 missing or repeated entry times, 0 same-second exits
last 5 watched builds — events: 0 recovery, 0 fallback, 0 hold
```

With scratch script stubs, malformed JSON produced `foreman tally: {:error, "invalid JSON from loop_record.py tally"}` and a script failure reported its status and stderr. Both release invocations exited 1, with empty stdout.

## Review notes

- **Standards — Ready.** No findings. The JSON validation and rendering stay in `Foreman.Tally`; `Commands.tally/3` changes only argv. No state-machine, watch schema, or shared fixture changes.
- **Spec — Ready.** No findings. The released binary matches the prior output exactly for ten builds, prints zeros for an unwatched repo, and rejects script and JSON failures. The old local rollups and their tests were replaced by tests at the new script boundary; inference still uses local loop history.
- **Risk — Ready.** The load-bearing fact is that the installed skills script supplies the same values and no new writes are needed. The baseline comparison and released-binary smoke exercise that boundary with real fixtures. A skills checkout without `tally --json` now fails explicitly. Very large `watch.no_row` lists can hit the existing command output cap; that path fails rather than accepting a partial report. No live rollout or merged-main run was attempted.

## Final gate and handoff

- Passing HEAD: `fc227990b96dc5e58d57943ce82596ada25ccf7f`, on brief base `75905fc7a14b8b25b6a8370908a893f929991f61`. Worktree clean; `tickets/` is unchanged. `docket check` returned `valid: true`, with unrelated warnings for fm-0v5.10 and fm-0v5.19.
- Exact gate list: `mix precommit`. Ran `nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.15 --gate 'mix precommit'` from `~/dev/utils/foreman` in `t5sr`, with `ERL_FLAGS='+S 2:2'`, `FOREMAN_SKILLS_CHECKOUT`, `HOUSE_GUARD_CHECK_FILE`, and `PYTHONDONTWRITEBYTECODE=1`. The script ran the gate in `fm-tally-source`; `gates.json` pins the tested tip above. A direct `mix precommit` at the same HEAD captured the logs in `t5ss`: zero warnings, factory `11 stages, 9 workers, 0 errors`, TLC `No error has been found`, 114 tests, 0 failures.
- Main at `135fe1d` also touches `lib/foreman/runner/commands.ex`: it adds dispatch helpers just above `tally/3` but leaves that function unchanged. The receipt names `135fe1d` as the tracking ref, not a merged test tree. No merge or rebase was performed. No remaining build work; integration stays with the coordinator.
- Herdr terminals `t5sn` (release build), `t5sq` (release smoke), `t5sr` (recorded gate), and `t5ss` (verbose precommit) all exited 0 and remain available for coordinator close-out.

```text
check_gate fm-0v5.15: ok
gates chore/fm-0v5.15-tally-source: ok
```
