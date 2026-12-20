# fm-0v5.3 — Partial: the real table breaks `VisibleDesignFirst`

Stopped at the first TLC violation, as the brief requires. No commit was made, and the generated table, its docs, the factory pin, and the tickets were not edited. The untracked reproducer is in the build worktree; it is not ready to land.

## Shortest counterexample

TLC 2.19 (from `tla2tools.jar` 1.7.4) ran breadth-first with one worker and reported `Error: Invariant VisibleDesignFirst is violated.` The initial state is visible with `picked = FALSE`. The four transitions are:

| Step | Event | State and evidence |
| --- | --- | --- |
| 0 | Initial | `waiting`, `go = FALSE`, `visible = TRUE`, `picked = FALSE` |
| 1 | Owner gives Go | `waiting`, `go = TRUE` |
| 2 | `go_ready` | `briefing` in prepare, via select |
| 3 | Hold | `held`, `return_to = briefing`; the interrupted stage is still prepare |
| 4 | `recovery_resume(target=building)` | `building`, `picked = FALSE` |

Spec row 37 permits the interrupt's `return_to` or a target on a blueprint edge from its stage. `building` is in the generated row's target domain (`lib/foreman/build_machine.ex:448`), and the pinned blueprint has `prepare -> build`. The edge's prose describes when the ordinary launch should choose it; the recovery row's `return_to_or_edge` guard does not enforce those conditions. The design pack's executable `Recovered` action resumed only `ret`, which is why it did not exercise this bypass. The guard in the generated Elixir is still a stub; this is a finding about the declared table and blueprint, not evidence of a live runner executing a bad recovery.

TLC stopped at depth 5 (five trace states, four steps): **517 states generated, 24 distinct, 11 still queued**. These are stopped-search counts, not full coverage. No claim that the other five rules or deadlock checks pass.

The separate `held` question is confirmed by the generated matrix (`docs/machines/build_machine.md:903`): a `reported` fact in `held` selects the generated spec-row-35 fallback, stays `held`, and returns `log_hold`, `docket_hold`, and `start_recovery` again. No change made.

## Reproduce

From `~/dev/utils/fm-model-check`:

```sh
export FOREMAN_SKILLS_CHECKOUT=~/dev/utils/skills
export TLA2TOOLS="$(mise where 'http:tla2tools[url=https://github.com/tlaplus/tlaplus/releases/download/v1.7.4/tla2tools.jar,checksum=sha256:936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88]@1.7.4')/tla2tools.jar"
export JAVA="$(mise which java --tool java@temurin-25)" ERL_FLAGS='+S 4:4'
nice -n 19 mix test test/foreman/build_model_tlc_test.exs --max-cases 4
```

The test runs Java with `-XX:+UseParallelGC -XX:ActiveProcessorCount=4 -cp "$TLA2TOOLS" tlc2.TLC -workers 1 -config Runner.cfg Runner.tla` in a temporary directory. The installed mise tool IDs come from skills' stage-log checker; the lookup uses no `mise install` and no network. `lib/foreman/build_model.ex` reads the pinned factory and parser through `Foreman.FactorySnapshot`, emits the state ownership and graph from that snapshot, and emits transitions from `Foreman.BuildMachine.__fsm__(:rows)`. The hand-written `model/Runner.tla` fragment defines state variables, owner inputs, guard and event semantics, and the six invariants; `model/Runner.cfg` enables all six and leaves deadlock checking on. No generated TLA or jar is tracked.

## Red-first evidence

- `renders the machine's rows as deterministic TLA+`: `ERL_FLAGS='+S 4:4' nice -n 19 mix test test/foreman/build_model_test.exs --max-cases 4`. Red on the empty stub: `Assertion with =~ failed`, `left: ""`, expected the `Row0_go_ready` action. Green on the renderer: `1 test, 0 failures`.
- `the generated table satisfies all six rules without deadlock`: the command above exited **2** (`1 test, 1 failure`) with the named TLC violation, not a setup error. Left red intentionally.
- The six mutant tests and unavailable-TLC failure seam were not started after the stop condition. No mutant lengths are claimed.

## Review notes

- **Standards:** No committed diff against `7836fb9c3bfbbe3bb065ba155a5bc51a8454f858`. The untracked reproducer has not been hardened for landing: format and precommit were not run, and missing tools or parse failures need actionable diagnostics rather than the probe's environment fetch/pattern match failures.
- **Spec:** Blocking finding above. The remaining implementation must validate all event and guard names up front, complete the mutant and missing-tool tests, and wire the precommit step. No review or model adjustment should hide this recovery path.
- **Risk:** The reproducer changes no runtime policy, persistence, wire formats, or shared gate config. Recovery policy needs a decision in the spec/blueprint before continuing; restricting recovery to the interrupted state or requiring the normal destination prerequisites are different policies. This report does not select one.

## Remaining verification and final gate

The stop condition took precedence over `mix precommit` and `closeout.py gate`; neither was run and there is no passing HEAD. `git diff --exit-code 7836fb9c3bfbbe3bb065ba155a5bc51a8454f858 -- lib/foreman/build_machine.ex docs/machines/build_machine.md tickets/` exited 0. Offline `docket check` in the main checkout returned `valid: true` with pre-existing legacy-ticket warnings. No terminals or child sessions were started.

The read-only merge-approval rerun (`python3 .claude/skills/verify-merge-approval/check.py` from the skills checkout) was not run after the stop, so there is no exit code or last line to report. It exercises the real skills `closeout.py approved` and the installed merge hook against a fake world. Running it through the runner's own merge step still needs `fm-0v5.7`; this slice did not build that step.
