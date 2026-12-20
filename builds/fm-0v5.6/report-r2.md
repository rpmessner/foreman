# fm-0v5.6 round 2 — Show inferred agreement

**Skills follow-up:** `loop_record.py tally` does not count agreed changes whose input came from the coordinator’s destination. Foreman adds that rollup without replacing any script output. The round 1 report lists the other missing rollups.

## What changed

The watcher writes the exact fact `input inferred from coordinator destination` alongside the existing explanation when it chooses an event from the coordinator’s destination. Tally counts marked **agreements** out of **all watched changes** across the five most recent fully followed builds. Partway builds are excluded from this line. Neither the agreement decision nor the Phase W bar changed. The README explains the line.

### Replay classification

| `stage_input` case | Input source / marker |
|---|---|
| `start` and the following `select` | Uses selection reason/evidence on the `start` entry; no marker. A missing attestation leaves the Go guard unsatisfied. |
| Abandonment | Exact abandonment reason selects `:abandoned`; no marker. |
| Verified merge | Exact merge-verification reason selects `:merge_verified`; no marker. |
| `review` | Matching check or head-bound linked review document: no marker. Check with a different head: no event and no marker. Missing both: verdict selected from `correct`, `build`, `publish` or `try-it`, so marked. Outside those destinations there is no verdict and no marker. Free-text review reasons are not a verdict source in this adapter. |
| `design` → `build` | `design-question` gate attests the pick/relaunch; no marker. Without that gate, the fallback start is marked. |
| `design` → `design` | Explicit “another round” reason selects `:revise`; no marker. Otherwise the self-move supplies the implied findings; marked. |
| `try-it` | Destination selects failure (`build`) or presentation (`publish`); marked. Other destinations select no event. |
| `publish` → `review` | Failed gate check selects `:gate_failed`; no marker. Otherwise the return to review supplies the `:conflict` fallback; marked. |
| `merge-approval` → `review` | Two different recorded heads or the explicit send-back reason: no marker. Otherwise `:sent_back` comes from the return to review; marked. |
| Other `merge-approval` exits | `:approved` is the source-stage input; the guard uses approval reason and a matching recorded PR/head. No marker, including when the head is unavailable and the guard fails. |
| `integrate` → `review` | The destination supplies `:merge_failed`; marked. A gate check can supply its regate guard, not the merge-failure event. |
| `prepare` | `:started` comes from the source stage, not the destination; no marker. |
| `build` or `correct` → `review` | Linked, present report corroborates `:reported`; no marker. Without the linked document the review entry supplies the input; marked. |
| Other completion boundaries | Exact published-PR or retirement reasons are independent. `publish` → `merge-approval`, `integrate` → `close-out`, and `close-out` → `end` without a matching attestation use the destination; marked. |
| Unrecognised move | No event; no marker. |
| Hold/recovery wrapper | Explicit hold/recovery event supplies the interruption or resume; no destination inference for the event itself. A normal stage input replayed under a still-recorded hold retains its marker, if any. |

## Evidence

- `watch marks a destination-implied verdict but not a recorded review check`: red at `assert "input inferred from coordinator destination" in inferred`; the line had the explanatory verdict only. Green asserts the marker plus explanation on the implied findings, and no marker on a recorded pass check.
- `last five fully followed builds count only agreed changes with the inference marker`: red because the report had no `3 of 45 changes` line. Green counts three marked agreements, excludes the old and partway builds and the marked disagreement, and retains the previous streak of three.

Round 1 red evidence remains in [report.md](report.md). Acceptance mapping, rerun at the new HEAD:

| Seam | Check | Original red |
|---|---|---|
| 1 / acceptance 11 | `watch appends one record for a new coordinator change, even across restart` | Expected a watch map; got `[]`. |
| 2 / acceptance 11 | `a newly seen skills build follows the table at every stage from select through end`; `a recorded verdict and visibility can predict a different stage from the coordinator` | Ten expected destinations were `nil`; the visible pass also returned `nil` instead of `try-it`. |
| 3 / acceptance 13 | `a change with no table row files one bug from the watched ticket, including after restart` | Disagreement was recorded; discovered-from bug list was `[]`. |
| 4 / acceptance 12–13 | `tally counts only fully followed attempts and resets on a disagreement` | Report was `""` instead of the script summary and rollups. |
| 5 / acceptance 12 | Built release `foreman tally` | `ERROR: Unknown command tally` before the release entry point. |
| 6 / acceptance 14 | `last five watched builds audit separate review timestamps and count recorded events` | Missing review and event lines. |
| 7 / acceptance 11 | `only watching records coordinator changes and never consults the pickup queue` | Watching issued the ready/capacity/hold/question queries. |

### Built release

Built at `82e1d3c` with `ERL_FLAGS='+S 4:4' MIX_ENV=prod nice -n 19 mix release foreman --overwrite`. Ran the release from `_build/prod/rel/foreman` in Herdr `t4qy`. `bin/foreman tally /tmp/fm-0v5.6-r2.bzmIDLIl/tally-repo` used real `loop_record.py tally` and the installed guards:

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

Started the watcher with real discovery rooted at `/tmp/fm-0v5.6-r2.bzmIDLIl/registry/watch-repo`, using the scratch watch/Docket stubs. Seeded the same retirement move in both scratch repos and woke the runner over stdin. Output and parsed record:

```text
foreman 0.1.0 started
20:51:59 watch-repo demo-ready HOLD rebuild: no stage in loop.md
scratch retirement stage appended in both repos
20:52:06 watch-repo demo-1 close-out → end (retirement observed)
{"agree":true,"coordinator_to":"end","entry_at":"2026-12-20T20:35:00Z","factory_digest":"46ff9cc38ef56aeccc40a49d29c1a4561d92bf0c84da92c99dc649477b812bbd","facts":["stage log index 1","input retired","state closing","clear true","visible false (current ticket; past labels not recoverable)","input inferred from coordinator destination","outcome recorded by coordinator"],"from":"close-out","runner_to":"end","runner_version":"0.1.0","kind":"watch","at":"2026-12-20T20:52:06.726734+00:00"}
other-repo: no docket calls, no watch writes
```

`demo-ready` is the intentionally malformed startup marker from round 1. Asserted exactly one watch line on `demo-1`; killed and removed `t4qy`. No live repos were watched.

## Review notes

- **Standards — Ready.** Reviewed the diff against `2f77f836` and the round 2 delta against `aac303f`. One marker definition feeds replay and tally. The table and effect path did not change. No remaining findings.
- **Spec — Ready.** The Important visibility finding is addressed. The tally test separates fully followed builds from recent partway builds, and the release prints the new count without changing the bar. Whether marked agreements should count toward the bar remains an owner decision.
- **Risk — Ready.** The real release wrote the new fact through the existing guarded command and read the new tally without changing the wire schema (running-release proof). Older lines without the marker remain readable but cannot be retrospectively classified by tally. No real rollout data was collected. Restricting watch writes before widening discovery is still fm-0v5.12.

### Guards and facts

Guard coverage is unchanged: existing `clear` and `go_unclaimed_slot_free_and_digest_matches`, plus `not_visible_or_picked_or_specified`, `visible_and_not_picked`, `visible`, `not_visible`, `approve_names_current_head`, `regate_passes`, `regate_fails` and `return_to_or_edge`. No declared guard still raises; unknown names still raise. Live drive data/effects remain in fm-0v5.7–10, and the recovery row/pin change remains separate (sk-xr6.36).

Historical Go, claim, capacity, digest, labels, unlogged holds and picks, as-of report/brief contents, unbound review verdict/head, unlogged gate/regate outcome, and pinned approval for queue/hand-over merges without approval evidence remain unavailable from these records. Round 2 distinguishes destination inference from those other uncertainties; it does not reconstruct new historical facts.

## Final gate

- New commit and passing HEAD: `82e1d3c888b6833cd92de011e9df0e31ab67255f`. Prior commits: `353f51b`, `aac303f`.
- Recorded command list: `mix precommit`. Ran `python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.6 --gate 'mix precommit'` from `~/dev/utils/foreman` in labelled Herdr terminal `t4qs`, with `FOREMAN_SKILLS_CHECKOUT`, `HOUSE_GUARD_CHECK_FILE`, `ERL_FLAGS='+S 2:2'`, and `nice -n 19`. It ran in `fm-watch`; no merge or rebase was performed. `gates.json` pins the new HEAD with exit 0. The gate was not run on a merged-main tree.
- Local `mix precommit` had zero warnings, factory checker `11 stages, 9 workers, 0 errors`, and 94 tests passing. At final HEAD, `mix test --max-cases 4 --warnings-as-errors` twice (seeds `592514`, `571024`) and `mix test --max-cases 1 --warnings-as-errors` once (seed `720019`) each passed **94 tests, 0 failures**. `docket check` reported valid. The table, generated machine docs, `factory.pin`, and `tickets/` are unchanged; worktree clean.

```text
check_gate fm-0v5.6: ok
gates feat/fm-0v5.6-watch: ok
```
