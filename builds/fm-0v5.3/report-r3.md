# fm-0v5.3 — Generated build machine model check

Committed `aec7a0906231ae3f85f3727c94e50bca7c94ddca` on `feat/fm-0v5.3-model-check`, atop the two WIP reproducer commits `1b705d2` and `54aee86`. The worktree is clean. The generated machine, machine docs, `factory.pin`, and `tickets/` are unchanged against `7836fb9c3bfbbe3bb065ba155a5bc51a8454f858` (`git diff --exit-code`, exit 0). Offline `docket check` in the ticket checkout returned `valid: true` with no errors.

## What changed

`mix foreman.model.check`, now in `mix precommit`, renders TLA+ on each run; there is no checked-in generated model to go stale. `lib/foreman/build_model.ex` reads the compiled `Foreman.BuildMachine.__fsm__(:rows)`, preserves the FSM's ordered guard choices, and includes row-35 fallbacks and both dynamic destinations. State ownership, the select hop, and blueprint edge checks use the pinned snapshot (edge and stage data from the pinned parser; the select hop from the compiled row's `via` note). The task verifies that the compiled table's pin and digest match the snapshot.

`model/Runner.tla` defines the abstract inputs, state variables, event and guard meanings, and invariants. New event or guard names fail TLC initialization with the unknown name. Per fm-q-b0f991ac71a0aa4f, `return_to_or_edge` passes only when `target = return_to`, despite the wider destination domain in the compiled table. The next ordinary transition must come from its own observed fact; recovery cannot choose it. The two earlier policies exist only as test mutations.

`lib/foreman/build_model_check.ex` locates the installed `tla2tools` 1.7.4 and `java@temurin-25` via `mise where`/`mise which` in `FOREMAN_SKILLS_CHECKOUT` using the tool IDs from skills' stage-log verifier, or accepts `TLA2TOOLS` with `JAVA` (or `java` on PATH). It never runs `mise install` or downloads a jar. Java runs `tlc2.TLC -workers 1 -config Runner.cfg Runner.tla` with a 512 MiB heap and private temporary directory; deadlock checking is on. A missing Java or jar fails with setup instructions. The standalone task with `TLA2TOOLS=/nonexistent/tla2tools.jar` exited 1 with `Cannot find TLC ... Install TLC 1.7.4 and Java 11+ with mise ...`.

## TLC and mutation evidence

TLC 2.19 completed with all six invariants and no deadlock on the real generated table: **63,129 generated states, 1,065 distinct states, zero left on the queue**, search depth **26** (up to 25 transitions from an initial state by shortest path). There are two initial states and a bound of three reported/changed heads, with head 0 as the pre-report placeholder. TLC completed the baseline in about one second.

Each mutant was checked against its named invariant in a separate breadth-first run. Lengths count transitions, not the initial state.

| ExUnit test | Invariant broken | Shortest path |
| --- | --- | ---: |
| `merge_without_approve breaks MergeOnlyApprovedHead` | `MergeOnlyApprovedHead` | 9 |
| `visible_skips_design breaks VisibleDesignFirst` | `VisibleDesignFirst` | 4 |
| `visible_skips_try_it breaks VisibleTriedBeforePublish` | `VisibleTriedBeforePublish` | 11 |
| `keeps_changed_head breaks PublishOnlyReviewedHead` | `PublishOnlyReviewedHead` | 9 |
| `report_straight_to_publish breaks StepsFollowBlueprint` | `StepsFollowBlueprint` | 5 |
| `select_without_go breaks NoBuildWithoutGo` | `NoBuildWithoutGo` | 1 |
| `recovery_by_edge breaks VisibleDesignFirst` | `VisibleDesignFirst` | 4 |
| `recovery_by_stage_row breaks VisibleDesignFirst` | `VisibleDesignFirst` | 6 |

Old edge-only recovery: Go → `briefing` → `held(return_to=briefing)` → `building`. Old stage-wide witness: Go → `briefing` → `launching` → `designing` → `held(return_to=designing)` → `building`. In both paths the final state has `visible = TRUE` and `picked = FALSE`. TLC also checked each policy against each additional invariant independently: **yes** for `PublishOnlyReviewedHead` and **yes** for `VisibleTriedBeforePublish`, for **both** policies (`recovery_by_edge can bypass review and try-it`, `recovery_by_stage_row can bypass review and try-it`).

### Red first

- `renders the machine's rows as deterministic TLA+`: round 1, `mix test test/foreman/build_model_test.exs --max-cases 4`; `Assertion with =~ failed`, `left: ""`, expected the generated `Row0_go_ready` action.
- `the generated table satisfies all six rules without deadlock`: `mix test test/foreman/build_model_tlc_test.exs --max-cases 4`; round 1 stopped red with `Invariant VisibleDesignFirst is violated.` in four steps and round 2 reproduced it in six under the stage-wide witness policy. Green under the final owner rule.
- All eight tests named in the table: `mix test test/foreman/build_model_tlc_test.exs --max-cases 4 --max-failures 10`; red before applying the mutations, each `match (=) failed`, expected `{:error, out}`, actual `{:ok, ... Model checking completed. No error has been found.}` (11 tests, 8 failures). Green after supplying the row/guard mutations.
- `missing TLC fails with setup instructions` and `missing Java fails with setup instructions`: focused run on those test lines; red on `match (=) failed`, expected `{:error, message}`, actual `:ok`. Both green with the real resolver.

## Review notes

- **Standards — Ready.** Reviewed the committed diff locally against the Elixir and FSM rules. Fixed the reproducer's unchecked tool/parse failures and paths shared outside the check's temp directory. One line added to the alias; no runtime model or generated table edits. Declined to judge TLC internals.
- **Spec — Ready.** Checked baseline, all mutants, and unknown names via the real TLC process. The two old recovery policies were removed from the production check. The held `reported` fallback remains unchanged: it returns `log_hold`, `docket_hold`, and `start_recovery` again (fm-0v5.9). The model abstracts agent work to its result and does not verify the runner's actual guard functions, one-writer enforcement, per-repo `clear`, or changes during the base merge.
- **Risk — Ready.** The shared gate now requires Java and TLC. The CLI fails closed with an actionable message on a missing jar (exit 1); the same task succeeds with installed tools. `mise` lookups are offline, and snapshot/generated files stay in private temporary directories. The protected-path diff is empty. Recheck the gate after integrating the branch with newer main; this build did not merge it.

## Merge-approval rerun

From the skills checkout, read-only: `PYTHONDONTWRITEBYTECODE=1 nice -n 19 python3 .claude/skills/verify-merge-approval/check.py`. Exit **0**; last line: `check: no rule breaks (up to 2 world changes per run)`. This ran skills' real `closeout.py approved` and the installed merge guard against the simulated GitHub/docket world. It did not run a Foreman merge step: fm-0v5.7 must verify the runner invokes the real command through `Foreman.Command` and handles its result.

## Final gate

Exact gate list: **`mix precommit`**. The direct precommit check in the worktree ran the pinned factory validator, TLC, and **84 tests, 0 failures** (ExUnit ~19 seconds; no compile warnings). After commit, ran the prescribed gate in Herdr from `~/dev/utils/foreman` with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` configured and `ERL_FLAGS='+S 4:4'`:

```sh
nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.3 --gate 'mix precommit'
```

Exit **0** and receipt `gates.json` records `tip: aec7a0906231ae3f85f3727c94e50bca7c94ddca`, `command: mix precommit`, `exit: 0`. Terminal output:

```text
check_gate fm-0v5.3: ok
gates feat/fm-0v5.3-model-check: ok
```

Scratch terminals `t4m9` (merge-approval verifier) and `t4mb` (gate) both exited normally. No child agent sessions, preview, or publication.
