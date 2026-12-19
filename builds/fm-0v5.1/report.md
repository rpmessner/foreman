# fm-0v5.1: Foreman runner skeleton

## Changed

Replaced the Phoenix app with a dependency-free root Mix project (`:foreman`, release `foreman`). Kept `Foreman.Fsm`, its compiler/runtime/renderer, and `mix foreman.fsm.docs` byte-for-byte. Ported the FSM tests, including the uncovered-pair compile failure, and replaced old-machine rendering tests with fixture tests. Added the startup line, `mix precommit`, and the Herdr record in `docs/probes.md`.

Commit: `f6713c6dd225bdbd1aa7613ab0222fe154ec0c02` on `feat/fm-0v5.1-runner-skeleton`. The worktree is clean. The diff against `3003e6c6abc7dca3e1263d270d4261b11977e196` has no changes under `tickets/`, to `.gitignore`, or to `docket.toml`. The build did not edit the main checkout's tickets or docket config.

## Evidence

- RED: `ERL_FLAGS='+S 4:4' nice -n 19 mix test --no-start --max-cases 4 test/foreman/fsm_compile_test.exs test/foreman/fsm_step_test.exs`. With temporary mutations that synthesized a fallback for an uncovered pair and returned the old state on transition, the run showed `28 tests, 3 failures`. `test uncovered pair` failed with `Expected exception CompileError but nothing was raised`; two `step` assertions received the old state. Both mutations were removed. The restored test verifies `fsm: no row for (:idle, :go); add a transition, ignore or invalid`.
- GREEN: the final precommit run compiled six files with no warnings and passed all 40 tests. `mix foreman.fsm.docs` ran successfully with no production machines yet. `mix deps` listed no dependencies.
- `ERL_FLAGS='+S 4:4' MIX_ENV=prod nice -n 19 mix release foreman` assembled `_build/prod/rel/foreman`. Ran `bin/foreman start` in Herdr with that release directory as the working directory and `RELEASE_DISTRIBUTION=none`. Exact output of `hc read t31v --lines 5`:

  ```text
  foreman 0.1.0 started
  ```

- `hc 0.1.23`: the built release's stdin probe received a single-line send once and two consecutive single-line sends in order. A multiline send produced two stdin lines, so the spec's polling fallback applies. `hc events` filtered both the snapshot and live label events with `--children-of` plus an exact `--label ticket=<id>`. The empty, wildcard, and key-only forms did not select arbitrary ticket labels. `docs/probes.md` records commands and output.
- Scratch terminals `t31v`, `t31w`, `t31y`, and `t320` were killed and removed. No browser checks or preview apply.
- `docket check` in the main checkout returned `valid: true`, no errors, and warnings for four older tickets with missing proposal sections and Go marks. No ticket records were changed by this build.

## Review findings

- Standards: Ready. No open findings. The dependency-free gate applies the formatter and warning checks. The application startup is OTP plumbing, not a runner lifecycle machine. The existing DSL keeps transitions and effects as data. Phoenix-specific standards no longer apply to the new project.
- Spec: Ready. The named production release and Herdr start line were verified. The two probes record both positive and negative results. The initial Mix iteration rejected the explicit release name until `releases: [foreman: []]` was added; the named command then built. Blueprint generation and model checks are later tickets, not missing requirements here.
- Risk: Ready for this scope. The intentional break is that consumers of the old app, CLI, or scripts cannot use this checkout as before; the brief assigns that code to legacy. The safety fact for runner consumers is that the surviving FSM API is unchanged and the release boots without old services. Verified at level 4 by the empty FSM diff and fixture tests, and at level 5 by starting the actual release in Herdr. No old install, service, or data was exercised. The cheapest pre-merge check is `mix precommit` plus the release smoke command in `README.md`.

## Final gate

Listed gate command: `mix precommit`.

```sh
(cd "~/dev/utils/foreman" && ERL_FLAGS='+S 2:2' nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.1 --gate 'mix precommit')
```

```text
check_gate fm-0v5.1: ok
gates feat/fm-0v5.1-runner-skeleton: ok
```

`gates.json` records exit 0 at `f6713c6dd225bdbd1aa7613ab0222fe154ec0c02`. A direct clean rerun at the same HEAD printed `Compiling 6 files (.ex)` and `40 tests, 0 failures` with no compile warnings.

## Remaining work

None for this ticket. Publication and ticket close-out are with the coordinator. The generated runner machine and command execution remain separate tickets.
