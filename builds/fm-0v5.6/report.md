# fm-0v5.6 — Phase W watcher

**Skills follow-up:** `loop_record.py tally` reports phase-1 flow, off-graph steps, and aggregate watch agreement/no-row counts. It does not report fully watched select-to-end attempts, the disagreement-reset streak, review timing, or recovery/fallback/hold counts in the last five watched attempts. `Foreman.Tally` preserves the script output and computes only those missing rollups. Move them to the script in skills if it becomes the source for this report.

## What changed

- The existing per-repo and per-build processes follow coordinator stage changes only in confirmed watch mode. The replay adapter reconstructs recorded inputs, calls the pinned `Foreman.BuildMachine`, projects its destination to a factory stage, and discards all returned effects. The watcher writes with `loop_record.py runner`, not by editing `loop.md`.
- Archive replay was ruled out: it could satisfy a prospective bar from past builds and file bugs for old work. An existing unwatched loop is a baseline; a newly appearing loop is followed from its first line. On restart, an already-followed loop resumes after the last watch, through `end` if needed. The stage index in `facts` distinguishes identical moves logged in the same second. Existing watch lines and Docket tickets, not an auxiliary state file, prevent duplicate writes.
- Disagreements create a Docket bug from `priv/watch_disagreement.txt`, with `--discovered-from` set to the build ticket and all seven approval headings. A later poll can recover filing after an interruption between the watch append and ticket creation.
- `README.md` gives the skills-only discovery-root command and warns against default discovery during Phase W. No new setting. Before expanding discovery, **fm-0v5.12** must restrict watch writes to repos actually in the watch phase.

## Red/green evidence

| Seam | Test or release check | Observed red |
|---|---|---|
| 1 / acceptance 11 | `watch appends one record for a new coordinator change, even across restart` | Expected one `watch` map; got `[]`. |
| 2 / acceptance 11 | `a newly seen skills build follows the table at every stage from select through end`; `a recorded verdict and visibility can predict a different stage from the coordinator` | The normal replay produced `{nil, false}` at ten stages; the visible pass predicted `nil` rather than `try-it`. |
| 3 / acceptance 13 | `a change with no table row files one bug from the watched ticket, including after restart` | The `agree: false` watch was present, but the expected discovered-from bug list was `[]`. The final seed sends `:merge_verified` from `:building`, where the pinned table has no valid row. |
| 4 / acceptance 12, 13 | `tally counts only fully followed attempts and resets on a disagreement` | The pre-rollup result was `""` instead of the script summary and Phase W counts. The green check shows 10 complete, ignores partway and unwatched attempts, then resets to 1 after a disagreement and a subsequent agreement. |
| 5 / acceptance 12 | Built `bin/foreman tally` with ten fixture builds | Before the release entry point: exit 1, `ERROR: Unknown command tally` (`t4nd`). |
| 6 / acceptance 14 | `last five watched builds audit separate review timestamps and count recorded events` | Tally printed the bar but no review or event lines. The green check adds a same-second exit and sees the violation count increase. |
| 7 / acceptance 11, mode isolation | `only watching records coordinator changes and never consults the pickup queue` | Watching issued `ready --go`, `capacity`, `hold --list`, and `question ls`. The green check expects only discovery status, route and ticket reads, and proves paused and driving add no watch lines. |

Additional checks cover startup baselines, restart catch-up through `end`, `Specified` work skipping mockups but still requiring try-it, and refusal to agree on recovery into a different state. `replacing a build process does not turn the archive into new records` failed with two archive watch lines before the replacement-child baseline fix and passed after it.

## Release evidence

Built with `ERL_FLAGS='+S 4:4' MIX_ENV=prod nice -n 19 mix release foreman --overwrite`. Ran `_build/prod/rel/foreman/bin/foreman tally /tmp/fm-0v5.6-smoke.WUPmvwrY/tally-repo` in Herdr (`t4px`) using the real skills tally script and the installed house guards:

```text
builds with a stage log: 10
whole flow (select through close-out): 10 of 10
off-graph steps: 0 in 0 builds
last 5 builds clean: yes (5 of 5 available)
runner watch: 90 agree, 0 disagree (0 with no matching row)
followed from select to end: 10 of 10
last 5 agreed: yes (5 of 5 consecutive followed builds)
Phase W bar: met
last 5 watched builds — reviews: 5 entries, 0 missing or repeated entry times, 0 same-second exits
last 5 watched builds — events: 0 recovery, 0 fallback, 0 hold
```

In the same terminal, started the release with `FOREMAN_DISCOVERY_ROOT=/tmp/fm-0v5.6-scoped.VhkGxp9R/registry/watch-repo`, a scratch `FOREMAN_DISPATCH_DIR`, and scratch Docket/watch stubs. Discovery was the real `ready-repos.py`; it returned exactly `watch-repo`. Separately, its read-only directory walk of the real skills path found just the skills checkout. The smoke test seeded the same change in `watch-repo` and `other-repo`, then woke the release from stdin. Terminal and parsed record:

```text
foreman 0.1.0 started
20:43:15 watch-repo demo-ready HOLD rebuild: no stage in loop.md
scratch stages appended in both repos
20:43:22 watch-repo demo-1 close-out → end (build retired)
{"agree":true,"coordinator_to":"end","entry_at":"2026-12-20T20:35:00Z","factory_digest":"46ff9cc38ef56aeccc40a49d29c1a4561d92bf0c84da92c99dc649477b812bbd","facts":["stage log index 1","input retired","state closing","clear true","visible false (current ticket; past labels not recoverable)","outcome recorded by coordinator"],"from":"close-out","runner_to":"end","runner_version":"0.1.0","kind":"watch","at":"2026-12-20T20:43:22.220698+00:00"}
other-repo: no docket calls, no watch writes
```

`demo-ready` is an intentionally malformed scratch loop that signals the startup baseline finished. `demo-1` had exactly one watch line; the sibling had none. The smoke harness is `/tmp/fm-0v5.6-smoke.WUPmvwrY/fixture.py`. No live tracked repo was watched. Scratch terminals `t4nd`, `t4p5`, `t4p6`, `t4p7`, `t4p8`, `t4ph`, `t4pk`, and `t4px` were stopped or already exited and removed. Two initial setup probes failed before the passing checks: real tally required a Git main checkout, and the watcher stub had to forward the installed guard's read-only `docket guard paths --json` request.

## Guards and unavailable facts

- Kept `clear` and `go_unclaimed_slot_free_and_digest_matches`. Implemented `not_visible_or_picked_or_specified`, `visible_and_not_picked`, `visible`, `not_visible`, `approve_names_current_head`, `regate_passes`, `regate_fails`, and `return_to_or_edge` for observation. No declared guard still raises; unknown guard names still raise. In drive mode, live effect checks and data are still owned by fm-0v5.7 (happy path/Approve), fm-0v5.8 (questions), fm-0v5.9 (holds/recovery), and fm-0v5.10 (design/try-it). The recovery guard accepts only the interrupted state; sk-xr6.36 owns narrowing the source row and a separate pin bump follows.
- The log cannot independently recover past Go, claim, capacity, factory digest, ticket labels, owner-hold state outside logged events, or a design pick outside recorded evidence. Selection launch attests the first three; the digest check is against current factory bytes. `clear` for observation means no unresolved recorded hold, not authority to drive. Report/brief contents at the time, review verdict/head without bound evidence, a gate/conflict distinction without a check, regate result if unlogged, and the pinned approval for a queue/hand-over merge without approval evidence can be missing. Watch facts say when a value was inferred, taken from current records, or unavailable. No screen text is used.

## Review notes

- **Standards — Ready.** The generated FSM is the only transition executor; the replay code is an adapter for older stage/check/event shapes. Removed a redundant recorded-index check and moved per-poll reads out of the per-build loop. No new process tree or storage.
- **Spec — Ready.** Verified the seven seams, especially the difference between a new loop and a startup baseline. Generated rows, `factory.pin`, generated docs, and `tickets/` are unchanged. Live Phase W counts are intentionally unverified until the post-merge skills rollout. Driving, owner gates and the pin bump were out of scope.
- **Risk — Ready.** Fixed a process-replacement path that could treat an archive as newly seen; the regression test reproduced two erroneous backfills and then passed. The load-bearing scope fact was reproduced in the actual release: one guarded watch append in the selected checkout, no calls or writes in its sibling. Dedup relies on one runner and the producer's append-only stage order; it does not coordinate concurrent runner instances. Use the prospective/restart tests and the scoped release smoke check before merge. Actual live Docket creation was not attempted; the scratch test verifies the generated argv, body and ticket readback with a stub.

## Final gates and commits

- `353f51b` — watcher, tally, and tests.
- `aac303f01e7a2b501fda501e935e0209d0ffbc6d` — preserve archive baselines across build-process replacement; passing HEAD.
- `mix precommit` passed without warnings; its generator/checker reported `factory: 11 stages, 9 workers, 0 errors`. `docket check` returned `valid: true`, no errors. Worktree clean; base diff for the pin, table, generated docs and ticket directory is empty.
- After the passing HEAD, `mix test --max-cases 4 --warnings-as-errors` twice (seeds `726993`, `955757`) and `mix test --max-cases 1 --warnings-as-errors` once (seed `451184`): **92 tests, 0 failures** each.
- Recorded gate list in order: `mix precommit`. From `~/dev/utils/foreman` in Herdr `t4pv`, ran `python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.6 --gate 'mix precommit'`, with `FOREMAN_SKILLS_CHECKOUT`, `HOUSE_GUARD_CHECK_FILE` and `ERL_FLAGS='+S 2:2'` set and `nice -n 19`. The generated `gates.json` records exit 0 at `aac303f01e7a2b501fda501e935e0209d0ffbc6d`.

```text
check_gate fm-0v5.6: ok
gates feat/fm-0v5.6-watch: ok
```
