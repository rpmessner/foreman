# fm-2hj slice 4: Delete the old runner

Commit `b40721d` on `feat/fm-2hj-delete-old-runner`. The worktree is clean. The ticket stays open.

## What changed

The old runner is gone, not ported. `README.md` describes what Foreman can do now and how to run the checks. The diff removes 19,164 lines across 64 files and adds 39 lines.

| Area | Lines removed |
| --- | ---: |
| Runner modules, including watch, drive, replay, and records | 7,276 |
| Build and repo machines, guards, TLA+ model, and model check | 1,794 |
| Factory pin, generator, snapshot, and generation task | 368 |
| Command runner and Python watchdog | 417 |
| Tally and disagreement template | 223 |
| Runtime and release configuration, old application wiring, and Mix gates | 29 |
| Old tests and fixtures, including the live house-checker setup | 7,630 |
| Old machine docs, dispatch probes, README, and agent guidance | 1,413 |
| Check entry point and test changes for the Mix lock flake | 14 |

Kept the factory validator, `Foreman.Connect`, `Foreman.Runs`, vendored specs, their tests and fixtures, and third-party notices. Kept `Foreman.Fsm`, its tests, and `mix foreman.fsm.docs` for `RunLife` and `SessionLife`. Kept `docs/probes.md` for the general Herdr stdin and event-filter evidence; it does not document the deleted machines. The app still starts and prints its banner, with an empty supervisor. It does not start the docket connection. Both Mix dependencies are still used, and `Foreman.Runs` still uses `:crypto`. No new scripts, ticket edits, or changes to the preserved branch or worktree.

## Verified

- Ran `mix deps.get` in this worktree with its own `deps/`.
- With `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` unset and the skills checkout hidden by an empty mount, `mix precommit` passed from a fresh build directory: 103 tests, 0 failures. `mix foreman.check test/fixtures/ofs/gated` printed `Factory is valid.`
- `MIX_ENV=prod mix release foreman` built without the skills checkout. In Herdr the release app started, and `foreman check` returned 0 for the gated fixture, 1 with a diagnostic for an invalid factory, and 2 with usage for a missing argument. Try `_build/prod/rel/foreman/bin/foreman check test/fixtures/ofs/gated` from the worktree.
- Ran `mix foreman.fsm.docs` with a scratch docs directory. It generated only `run_life.md` and `session_life.md`.
- Reproduced the original flake by holding `Mix.Project.with_build_lock/1` in a second VM while running `FactorySpecTest` via Elixir. The old test captured `Waiting for lock on the build directory` and failed its exact output comparison. The same probe after the change passed all 16 tests while the holder was still running. The tests now capture the validator's output and status in-process; the CLI still owns process exit.
- The brief's dispatch reference search returned no matches. The same search, extended to `AGENTS.md`, `docs/`, and `priv/` and including `HOUSE_GUARD_CHECK_FILE`, also returned none. `git diff --check` passed.

No uncertain deletions. Live docket operation and wire version 2 were outside this slice and were not tested.
