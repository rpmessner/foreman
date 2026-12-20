# fm-0v5.3 round 2 — Partial: the owner-selected rule still breaks `VisibleDesignFirst`

Stopped as directed after TLC found a violation on the unchanged generated table under the owner's new recovery rule (fm-q-cc56e9defa91ec90). This is not the original direct prepare-to-build bypass: it passes through design but never reaches the owner's pick.

## TLC's shortest path

TLC 2.19, breadth-first, one worker, `Error: Invariant VisibleDesignFirst is violated.`

| Step | Event | State |
| --- | --- | --- |
| 0 | Initial (`visible = TRUE`, `picked = FALSE`) | `waiting` |
| 1 | Owner gives Go | `waiting` |
| 2 | `go_ready` | `briefing` (prepare, via select) |
| 3 | `brief_written` | `launching` (prepare) |
| 4 | `started` (visible, not picked) | `designing` (design) |
| 5 | Hold | `held`, `return_to = designing` |
| 6 | `recovery_resume(target=building)` | `building`, `visible = TRUE`, `picked = FALSE` |

The qualifying ordinary row is `relaunching + started -> building` with **only** `clear` (`lib/foreman/build_machine.ex:203–208`). `relaunching` shares the design stage with `designing`, and `design -> build` is a pinned edge. Ordinary reachability carries the prior pick through `design_pick -> rebriefing -> relaunching`. The new rule checks a witness row from the interrupted *stage*, not the actual interrupted state, so it does not establish that earlier pick. This is a counterexample to the declared policy under test, not a live runner observation. The model did not add a destination-specific exception or invent evidence that the decision does not require.

TLC stopped at depth 7 (seven states in the trace, six transitions): **1,816 generated states, 37 distinct, 9 still queued**. The remaining invariants and absence of deadlock are not established.

## Changes and evidence

Round 2 changes are uncommitted in `lib/foreman/build_model.ex` and `model/Runner.tla`, atop WIP commit `1b705d2`. `BuildModel` emits the recovery witnesses from the FSM's ordinary concrete rows and pinned state-to-stage map. It excludes interrupt sources/destinations, generated row-35 fallbacks, and multi-edge paths, and checks membership in the pinned blueprint edges. If the target is not the saved state, the recovery guard evaluates the candidate row's named guards. The hand-written fragment still holds the model variables, guard/event meanings, and six invariants. `git diff --exit-code 7836fb9c3bfbbe3bb065ba155a5bc51a8454f858 -- lib/foreman/build_machine.ex docs/machines/build_machine.md factory.pin tickets/` exited 0.

Reproduction from the worktree:

```sh
export FOREMAN_SKILLS_CHECKOUT=~/dev/utils/skills
export TLA2TOOLS="$(mise where 'http:tla2tools[url=https://github.com/tlaplus/tlaplus/releases/download/v1.7.4/tla2tools.jar,checksum=sha256:936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88]@1.7.4')/tla2tools.jar"
export JAVA="$(mise which java --tool java@temurin-25)" ERL_FLAGS='+S 4:4'
nice -n 19 mix test test/foreman/build_model_test.exs test/foreman/build_model_tlc_test.exs --max-cases 4
```

The lookup is offline, using skills' installed mise tool IDs, and TLC runs against a temp directory with `-workers 1` and default deadlock checking. Result: **2 tests, 1 failure**, exit 2. `renders the machine's rows as deterministic TLA+` passed (round-1 red: `Assertion with =~ failed`, `left: ""`); `the generated table satisfies all six rules without deadlock` remained red, now on the six-step trace above. The four-step trace under the old reading is in `report.md`; no new mutant tests or old-policy publish/try-it checks were run after this stop.

## Review notes

- **Standards:** The committed diff is the WIP reproducer, not production-ready. No new commit. Formatting, tool provisioning/error handling, and the upfront unknown-name validation are not complete.
- **Spec:** Blocking finding above. The test applies the owner-selected stage-wide witness rule literally. A policy that resumes only the interrupted state, or admits only a real eligible transition from that state with its required evidence, would be a different rule and needs a decision; neither was implemented.
- **Risk:** No runtime policy, persistence, wire format, or shared config changed. Edge eligibility alone checks only explicit guards; prerequisites established by earlier events may not appear there. Review and try-it under recovery are unverified, not claimed safe.

## Remaining work and gate

The second stop condition took precedence over further implementation and verification. The unavailable-TLC seam, mutants, precommit integration, and final `closeout.py gate fm-0v5.3 --gate 'mix precommit'` were not run; no passing HEAD exists. No new child terminals or agents were started. The read-only `python3 .claude/skills/verify-merge-approval/check.py` was not rerun, so there is no exit code or last line. That command checks skills' real `closeout.py approved` and the installed merge hook; exercising the runner's own merge step still waits for fm-0v5.7.
