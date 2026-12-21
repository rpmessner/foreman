# Brief: fm-0v5.14

## This build
- Ticket: fm-0v5.14
- Coordinator: Herdr terminal t4dz
- Worktree: ~/dev/utils/fm-pin-bump on chore/fm-0v5.14-pin-bump
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-pin-bump
- Base: 75905fc7a14b8b25b6a8370908a893f929991f61
- Report: ~/dev/utils/foreman/builds/fm-0v5.14/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The runner's compiled table matches the live blueprint again. Skills narrowed the recovery row (row 37): its guard is now `return_to_only` and its destination is `return_to`, so recovery resumes only at the interrupted state in the table itself. Bump `factory.pin`, regenerate, and carry the rename through the guard module, the TLA+ model, its tests and the watcher's replay.


## Read first
- `README.md` ("Regenerate the build machine", "Check the build machine model"), `AGENTS.md`, `factory.pin`.
- In `~/dev/utils/skills` (read-only): `git show a24705c --stat` and `git log -3 --format='%H %s' -- factory/factory.yaml`; `git diff 82c2f470..HEAD -- factory/factory.yaml` to see every row that changed since the current pin, not only row 37.
- `lib/foreman/build_guards.ex`, `lib/foreman/build_model.ex`, `model/Runner.tla`, `test/foreman/build_model_tlc_test.exs`, `lib/foreman/runner/replay.ex` (`resumed?/1`, `recovery_input/2`), `lib/foreman/factory_generator.ex`.
- Tickets `fm-0v5.14`, `fm-0v5.3` and `fm-0v5.6` (`docket show <id>` in the main checkout); owner decision `docket question show fm-q-b0f991ac71a0aa4f`.


## Tickets
fm-0v5.14

## Skills
- `tdd` where behaviour changes. Seams: (1) after the bump, `mix foreman.factory.generate --check` is clean and `Foreman.BuildMachine.digest/0` equals the SHA-256 of the pinned `factory/factory.yaml`; (2) TLC holds all six rules on the regenerated table with the recovery guard modelled as the table now states it, with no special case left in `Runner.tla` for the old `return_to_or_edge` name; (3) the two recovery mutants still break `VisibleDesignFirst` in 4 and 6 steps when they widen the new guard or destination; (4) the watcher's replay still refuses to agree on a recovery into a different state.
- If the pin diff shows any other row, state, event, guard or effect changed, stop and report it before adapting anything: this ticket covers row 37 only.
- No child sessions.


## Decisions already made
- Pin the skills commit at the tip of `origin/main` when you start (it must contain `a24705c`); record the full commit and digest in the report.
- The guard function for `return_to_only` keeps the meaning already implemented for the old name: `target == return_to`, with `return_to` a known state. Remove the old name; unknown guard names must still raise.
- With the destination now `return_to`, decide from the regenerated row whether `target` is still read at all; if not, drop it from the model's payload for that event and say so.
- Do not hand-edit generated files.


## Scope and boundaries
- Allowed: `factory.pin`, the regenerated `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md`, `lib/foreman/build_guards.ex`, `lib/foreman/build_model.ex`, `model/`, `lib/foreman/runner/replay.ex`, `test/`, `README.md` only if a statement there is now wrong.
- Off limits: `lib/foreman/fsm.ex`, `lib/foreman/fsm/`, the generator beyond what the new row strictly needs (report first), `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only), any push. Do not start the runner against real repos.
- Sibling builds that may run at the same time: fm-0v5.15 (`lib/foreman/tally.ex` only) and fm-0v5.7 (the drive happy path, across `lib/foreman/runner/`). Keep changes in shared files minimal.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes with zero warnings; the report gives TLC's state counts and the mutant table.
- The compiled digest equals `sha256sum ~/dev/utils/skills/factory/factory.yaml` at the pinned commit, and the report says whether the skills working tree currently matches it.
- The report lists every difference between the old and new generated table.
- No file under `tickets/` changed.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.14 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-pin-bump. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
