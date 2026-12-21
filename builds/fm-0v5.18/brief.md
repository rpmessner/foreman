# Brief: fm-0v5.18

## This build
- Ticket: fm-0v5.18
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/fm-0v5.18-pin-regate on chore/fm-0v5.18-pin-regate
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.18-pin-regate
- Base: 932d5e4827acf0b8ea86d41c6b7658d2fce43ddd
- Report: ~/dev/utils/foreman/builds/fm-0v5.18/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The runner's compiled table matches the live blueprint again after skills changed runner rows 29 and 30: on a failed merge, `closeout.py regate` runs once before a row is chosen, row 29's effects are `approved` only, and row 30 reads the same shared result. The pin, the generated table and its document, the model and the hand-written modules that name those guards and effects all agree, and the compiled digest equals the digest of the live blueprint.


## Read first
- Ticket `fm-0v5.18` and, for comparison, the previous pin bump `fm-0v5.14` (`docket show <id>` in the main checkout; `git show 90ea8f5` for what that bump touched; `builds/fm-0v5.14/` for its brief and report).
- `~/dev/utils/skills/builds/sk-xr6.39/report.md`: the exact YAML of rows 29 and 30 before and after. `~/dev/utils/skills/factory/factory.yaml` at skills main `7257323`: the live rows. `~/dev/utils/skills/docs/specs/factory-runner.md` decision 20 rows 29-30 as reworded.
- This repo: `README.md` and `AGENTS.md` (how the pin, the generator and the checks fit together), `factory.pin`, `lib/foreman/build_machine.ex` (generated), `docs/machines/build_machine.md` (generated), `lib/foreman/build_guards.ex`, `lib/foreman/runner/integration.ex` and `drive.ex` (fm-0v5.7 already runs the regate once per failed merge), `model/Runner.tla`, `lib/foreman/build_model.ex` and the model tests, `lib/foreman/runner/replay.ex`.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.18

## Skills
- `tdd` where behaviour is hand-written:
  1. the generator check: red against the old pin with the live blueprint, green after the new pin line and `mix foreman.factory.generate`;
  2. the model: TLC holds all six rules on the regenerated table; any mutant test that named the old row 29 effects is updated to the new shape and still fails as a mutant;
  3. the runner's failed-merge tests (regate passes, fails, conflicts, is refused, cannot be classified): each still passes with exactly one regate call and no second merge on a failed regate; if the regenerated effect list changes what the table asks the drive code to run, the test for a passing regate shows `approved` runs once and the regate is not run a second time as an effect.
- No child sessions. No `Process.sleep` in tests.


## Decisions already made
- The blueprint is the source: take the rows exactly as skills merged them. Do not edit generated files by hand; regenerate. Do not change any other row.
- `factory.pin` gets a new line for the skills commit and the SHA-256 of its `factory/factory.yaml`, in the form the existing lines use.
- If the regenerated table needs a guard or effect name the hand-written modules lack, add it there with the smallest change; if it would need behaviour the scripts do not have, stop and report it as skills work.
- If skills main has moved past `7257323` with further runner-row changes when you start, pin `7257323` anyway and report what the newer commit changes.


## Scope and boundaries
- Allowed: `factory.pin`, the generated `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md` (by the generator only), `lib/foreman/build_guards.ex`, `lib/foreman/runner/integration.ex`, `lib/foreman/runner/drive.ex` and `lib/foreman/runner/replay.ex` only as far as rows 29 and 30 need, `model/`, `lib/foreman/build_model.ex`, their tests, `README.md` if it describes the old rows.
- Off limits: the generator and `lib/foreman/fsm*`, every other row's handling, `lib/foreman/tally.ex`, `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only), any push, any real `closeout.py` call with effects, any `gh` call.
- Sibling builds that may run at the same time, from main at or after `932d5e4`: fm-0v5.8 (build questions, running as `fm-0v5.8-answerer`), fm-0v5.9 (holds and recovery, running as `fm-0v5.9-holds`), fm-0v5.10 (design and try-it), fm-0v5.17 (build name in `drive.ex`), fm-0v5.16 (`replay.ex`) and fm-0v5.15 (`tally.ex`). They were briefed not to touch the pin or the generated rows. Keep your edits to `drive.ex`, `build_guards.ex` and `replay.ex` minimal and local to rows 29 and 30 so the branches merge cleanly; publish merges main for you. If you notice a problem in a sibling's area, report it; do not fix it.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` pointing at the skills checkout and `HOUSE_GUARD_CHECK_FILE` at its `pi/house-guard/check-file.py`, as the README says): the generator check is clean against the new pin and TLC holds all six rules.
- The report quotes the new pin line, shows the compiled digest equal to the SHA-256 of the live `factory/factory.yaml` at the pinned commit, and quotes the regenerated rows 29 and 30.
- The failed-merge runner tests pass with exactly one regate call each; the report names them.
- No row other than 29 and 30 differs in the regenerated table (the report shows the diff of the generated files), and no file under `tickets/` changed.
- The report ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.18 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-0v5.18-pin-regate. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
