# Brief: fm-2hj, slice 4 — delete the old runner

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read `tickets/fm-2hj.md` in the main checkout, the whole ticket with its notes.

## This build
- Ticket: fm-2hj (stays open after this slice; this is one slice of it)
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-delete-old-runner on feat/fm-2hj-delete-old-runner
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r4.md

## Goal
Delete the old runner from foreman, so nothing in this repo runs, imitates or tests against the dispatch scripts in the skills repo, and rewrite the README for what foreman is now. The ticket says the old runner is "deleted, not ported". After this slice the repo's full checks (`mix precommit`) pass with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` unset and with no skills checkout on the machine.

## Facts the ticket lacks
- Why now: skills is about to delete `skills/dispatch/scripts/` (`launch.py`, `closeout.py`, `loop_record.py`, `instruct.py`, `go-state.py`) and `scripts/check_factory.py` (skills sk-biw, PR 429). Foreman's old runner code and its tests run those real scripts, so foreman's checks would break. Skills, docket and dotfiles are waiting on this slice.
- What is new and stays, from slices 1 to 3: `Foreman.FactorySpec` and `lib/foreman/factory_spec/`, `mix foreman.check` and the release's `check` command, `Foreman.Connect` and `lib/foreman/connect/`, `Foreman.Runs`, `priv/open_factory_spec/`, `priv/docket_connect/`, their tests and fixtures, `THIRD_PARTY_NOTICES.md`.
- `Foreman.Fsm` (`lib/foreman/fsm.ex`, `lib/foreman/fsm/`) stays: the new `RunLife` and `SessionLife` tables use it. Keep its tests and `mix foreman.fsm.docs` if they do not depend on the old machines; say what you did.
- What is old: everything under `lib/foreman/runner*`, `build_machine.ex`, `build_guards.ex`, `build_model*.ex`, `repo_machine.ex`, `tally.ex`, `factory_generator.ex`, `factory_snapshot.ex`, `command.ex` and `command_watchdog.py` if only the old runner uses them, the mix tasks `foreman.factory.generate` and `foreman.model.check`, `model/`, `factory.pin`, `docs/machines/` and the probe documents where they describe the old machines, `test/fixtures/runner/`, the old tests, and the parts of `config/runtime.exs`, `config/release/` and `Foreman.Application` that exist only to start or configure the old runner. Check each with `rg` before deleting: the lists here are the coordinator's reading, not a guarantee.
- Dependencies in `mix.exs` that only the old code used go too. `yaml_elixir` and `jsv` stay.
- A known flaky test to fix in this slice: `Foreman.FactorySpecTest` starts Mix as a child program and compares its output exactly; when another test holds Mix's build lock the line "Waiting for lock on the build directory" appears and the comparison fails. It passes with `--max-cases 1`. Make it not depend on the build lock (for example by calling the check's `main/1` in process).
- The unmerged branch `feat/fm-0v5.38-settings-guards` and its worktree are kept by the owner's instruction. Do not touch them. Tickets under `tickets/` and the old `builds/` records stay as history.
- No new runner behaviour in this slice: do not start the session, add commands or wire anything into the supervisor. The move to connection version 2 is the next slice.
- README: say what foreman is now (the Open Factory Spec runner that sits between docket and Herdr), what works today (`foreman check`; the connection code is present and not switched on), what is not built yet (starting agents, gates, showing the stage), and how to run the checks. Plain words; no history of the old runner beyond one line that it was removed.
- Nothing a user sees changes.
- No script may be added to the repo (`~/dev/AGENTS.md`, "Build it into the tool").

## Done when
- `rg -n 'launch\.py|closeout\.py|loop_record\.py|instruct\.py|go-state\.py|check_factory\.py|FOREMAN_SKILLS_CHECKOUT|loop\.md' lib config test mix.exs README.md` finds nothing, or the report explains each line that remains.
- The tests for what remains pass with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` unset, the release still builds, and `mix foreman.check test/fixtures/ofs/gated` still prints `Factory is valid.` Run `mix deps.get` in your worktree; do not borrow the main checkout's `deps/`.
- The report says what was deleted by area with line counts, what was kept and why, and anything you were unsure about deleting.
