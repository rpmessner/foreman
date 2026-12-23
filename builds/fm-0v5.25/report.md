# fm-0v5.25: Stale watch comparisons

## What changed

Foreman compares the live and compiled factory digests before replaying each new watched move. If they differ, it prints both digests once per runner start and advances past the move without appending a watch row or opening a bug. When the digests match again, the same watcher resumes at its cursor. Drive mode still latches off new selections until restart. An unreadable factory is not treated as a confirmed mismatch.

`mix foreman.factory.generate --check` still checks the pinned Git blob and generated files. If it can read the live factory and its digest differs, it prints both digests without failing the check. Neither the pin nor generated artifacts changed.

The unchanged Phase W tally excludes a build with a gap in watch coverage from the followed total. The gap alone neither extends nor resets the streak. A comparable disagreement still resets the streak. There is no persisted count of stale skips.

## Recorder contract and skills follow-up

In scratch Git/Docket repo `/tmp/fm-0v5.25.bKh7PY`, with `builds/probe-1/loop.md` containing `- Tickets: probe-1`, I ran the real skills entry point:

```sh
script=$HOME/dev/utils/skills/skills/dispatch/scripts/loop_record.py
python3 -B "$script" runner probe-1 watch '{"entry_at":"2026-12-23T15:07:27Z","from":"start","coordinator_to":"select","runner_to":null,"agree":null,"facts":["stage log index 0"],"runner_version":"0.1.0","factory_digest":"test"}'
python3 -B "$script" runner probe-1 watch '{"entry_at":"2026-12-23T15:07:27Z","from":"start","coordinator_to":"select","runner_to":null,"facts":["stage log index 0"],"runner_version":"0.1.0","factory_digest":"test","status":"not_comparable"}'
python3 -B "$script" runner probe-1 watch '{"entry_at":"2026-12-23T15:07:27Z","from":"start","coordinator_to":"select","runner_to":"select","agree":true,"facts":["stage log index 0"],"runner_version":"0.1.0","factory_digest":"test"}'
python3 -B "$script" runner probe-1 watch_skipped '{}'
```

In order:

```text
exit 2: loop_record: watch runner field agree must be bool
exit 2: loop_record: watch runner record requires agree
exit 0: probe-1: runner watch
exit 2: loop_record: unknown runner kind 'watch_skipped'; expected one of watch, agent, result, relay_attempt, relay_delivered
```

Skills needs a distinct not-comparable record before Foreman can persist skips and tally their count. Only the in-memory cursor preserves skips today. A restarted watcher can replay unrecorded moves after the last watch row. Catch-up with a release pinned to the table that produced the moves is useful. Without a persisted receipt or original digest, a restarted watcher cannot prove it is comparing against the original table.

## Red and green

| Seam | Red observed before the corresponding fix or with a deliberate regression |
| --- | --- |
| Stale watcher | `t7j9`, `mix test test/foreman/runner_test.exs:334 --max-cases 4`: `assert watch_lines(first) == []` produced two false rows for `select` and `prepare`, then an agreeing row for `build`. |
| Matching digest agrees | `t7jk`, `mix test test/foreman/runner_test.exs:318:540 --max-cases 4`: forcing the replay digest guard false gave two `{nil, false, digest}` rows instead of `{"select", true, digest}` and `{"prepare", true, digest}`. This was an existing green contract; the failure was a mutation. |
| Matching digest disagrees and files | `t7jn`, `mix test test/foreman/runner_test.exs:545 --max-cases 4`: suppressing the immediate filing returned `bugs(ctx.repo) == []` where the test required one bug discovered from `demo-1`. This was an existing green contract; the failure was a mutation. |
| Tally | `t7js`, `mix test test/foreman/tally_test.exs:131 test/foreman/factory_snapshot_test.exs:39 --max-cases 4`: with an old-style false row in the stale slot, the real dispatch tally gave `10 of 10` followed and a streak of `0`; expected `9 of 10` and a streak of `4`. The fixed producer leaves a gap instead. |
| Generator warning | Same run (`t7js`): exit 0, but output was only `factory: 11 stages, 9 workers, 0 errors`; expected `warning: live factory digest differs from the pin`. |

The final focused run (`t7jv`, seed `794718`) used `mix test test/foreman/runner_test.exs:318:334:545:736 test/foreman/tally_test.exs test/foreman/factory_snapshot_test.exs --warnings-as-errors --max-cases 4`: **16 tests, 0 failures**. It covers two scratch builds across repeated polls, both digests in one notice, no bug, no skipped rows replayed after the digest returns to a match, matching agreement and filing, the drive latch, real dispatch tally arithmetic, and generator exit 0 with a warning for drift and no warning on a match.

## Scratch watch adapter

`t7kf` (exit 0) ran `/tmp/fm-0v5.25.bKh7PY/watch_adapter.exs` with the final tip’s compiled test modules (`elixir -pa _build/test/lib/foreman/ebin`) and installed guards. The driver supplied watch mode directly, added `start → select → prepare → build` in a scratch repo, and verified the cursor reached 3 and stayed there on an extra poll. Bug readback came from real offline Docket, and the tally used the real skills script. No watcher ran against a tracked repo.

```text
foreman: factory digest changed (compiled 7aac0ec7dd2a1b1be98281604069136d027234c09259969e865b4d8159e3f1ff, live 8f76783022d0a2c5aef98c04d6663803135166ca1dba7be54365100c5af39e29); watch comparisons skipped while different; no new builds until restart with the new pin
watch rows: 0
docket bugs: []
builds with a stage log: 1
whole flow (select through close-out): 0 of 10
off-graph steps: 0 in 0 builds
last 5 builds clean: no (1 of 5 available)
followed from select to end: 0 of 10
last 5 agreed: no (0 of 5 consecutive followed builds)
Phase W bar: not met
last 5 followed builds — agreed on inferred inputs: 0 of 0 changes
last 5 watched builds — reviews: 0 entries, 0 missing or repeated entry times, 0 same-second exits
last 5 watched builds — events: 0 recovery, 0 fallback, 0 hold
```

## Review against `8a96f07df96007d16575ec84e3da0d981afe2101`

- **Standards: Ready.** The watch code decides whether to compare before replay; the compiled FSM still chooses the destination. One digest read controls both the skip decision and replay's selection guard, rather than reading the file again in Replay (Minimize Reader Load). No unrelated edits or Critical/Important findings. The generated machine and unrelated drive effects were outside scope.
- **Spec: Ready with the agreed no-line fallback.** Matching behavior and restart catch-up stay intact. The gap, tally limit and warning-only check are covered. No Critical/Important findings. A persisted status or count needs a skills change, outside this ticket.
- **Risk: Ready within scope.** Only a successfully read, unequal digest suppresses a new comparison. When equal, a genuine disagreement still writes a watch and files a bug. The focused runner tests and compiled adapter probe verify those paths at level 4. Existing recorded disagreements keep their filing retry behavior; the change does not reinterpret old rows. The live file and loop record have no shared lock; a factory edit after the read may only be picked up at the next sample. Cross-process durability for skipped rows is not claimed.

## Final gates

Commits: `8c776e4` (watcher and tally test), `0d7fb171b2d405fd9a413857de0f67d6ecb36913` (generator warning and docs). Final HEAD is the latter. From the main checkout, `t7jx` ran the exact recorded gate list, `mix precommit`:

```sh
env ERL_FLAGS='+S 4:4' FOREMAN_SKILLS_CHECKOUT="$HOME/dev/utils/skills" \
  HOUSE_GUARD_CHECK_FILE="$HOME/dev/utils/skills/pi/house-guard/check-file.py" \
  nice -n 19 python3 "$HOME/dev/utils/skills/skills/dispatch/scripts/closeout.py" \
  gate fm-0v5.25 --gate 'mix precommit'
```

Exit 0: `check_gate fm-0v5.25: ok`; `gates fix/fm-0v5.25-stale-watch: ok`. `builds/fm-0v5.25/gates.json` pins that HEAD. The alias includes the parallel suite and compile/test with warnings as errors.

Serial `nice -n 19 mix test --warnings-as-errors --max-cases 1` with the same environment and HEAD (`t7kd`, seed `444776`) exited 0: **311 tests, 0 failures in 1467.3 seconds**.

`git diff --check` passed, the worktree is clean, no `tickets/` file changed, and `docket check --json` in the main checkout returned `valid: true`, no errors. No ticket status changes, push or PR.

Finished terminals left for coordinator removal: `t7j9`, `t7jb`, `t7jg`, `t7jh`, `t7jk`, `t7jn`, `t7jq`, `t7js`, `t7jv`, `t7jx`, `t7jy`, `t7kd`, `t7kf`. No live child or preview was left running.

## Not verified

The coordinator waived the full `bin/foreman` scratch discovery run. In `t7jh`, a built release with isolated scratch Docket config refused exact command `'docket' 'repo' 'status' '--json'` in `block-dangerous-shell.sh`: `BLOCKED: Check docket guard paths --json and run task docket:install if outdated.` No installed guard or real Docket config was changed. An ordinary-environment retry (`t7jy`, `bin/foreman eval 'Code.eval_file("/tmp/fm-0v5.25.bKh7PY/release_probe.exs")'` with the scratch discovery root and real dispatch scripts) reached discovery without a guard refusal, but returned `{:ok, []}` because the scratch repo was not registered. The compiled adapter probe above does not exercise registry discovery or a live release poller.
