## Summary

Replaces the old Phoenix app with a fresh, dependency-free Mix project for the factory runner (OTP app `:foreman`, release `foreman`). `Foreman.Fsm` is kept byte-for-byte; everything else from the old app is removed here and stays on `origin/legacy`.

```diff
 .
-├── assets/ config/ deploy/ priv/ tools/ .foreman/   # old app, CLI and deploy files
-├── docs/                                            # old spec, mockups, machine docs
+├── docs/probes.md               # what hc send and hc events deliver (hc 0.1.23)
 ├── lib/
-│   ├── foreman/**, foreman_web/**                   # Phoenix app
+│   ├── foreman/application.ex   # empty supervisor; prints "foreman <vsn> started"
 │   ├── foreman/fsm.ex, fsm/     # unchanged
 │   └── mix/tasks/foreman.fsm.docs.ex                # unchanged
 ├── test/foreman/fsm_*           # ported; old-machine goldens replaced by fixture tests
-├── mix.exs                      # Phoenix, Ecto, deps
+├── mix.exs                      # no deps; release foreman; precommit alias
 ├── AGENTS.md, README.md         # rewritten for the runner
 └── tickets/                     # untouched
```

`mix precommit` is `format --check-formatted`, `compile --warnings-as-errors`, `test --warnings-as-errors`.

Probe results (`docs/probes.md`):

- `hc send` to the release's stdin: single-line sends arrive one line each, in order. One multi-line send arrives as several lines, so a line is not a message unless the sender keeps messages to one line.
- `hc events --children-of <runner> --label ticket=<id>` filters both the snapshot and live events to direct children with that exact ticket. There is no "any ticket" label filter; across tickets, filter by children and check the label in the runner.

Tickets: fm-0v5.1

## Try it

```sh
mix precommit
MIX_ENV=prod mix release foreman
hc run --bg --cwd "$PWD/_build/prod/rel/foreman" env RELEASE_DISTRIBUTION=none bin/foreman start
hc read <address>     # expect: foreman 0.1.0 started
hc kill <address>; hc rm <address>
```

## Evidence

- **Before:** the repo root was the Phoenix app (1,081 files outside `tickets/`).
  **After:** 18 files outside `tickets/`; `mix precommit` at `f6713c6` compiles 6 files with no warnings, `40 tests, 0 failures`.
- Coverage check: `test/foreman/fsm_compile_test.exs` asserts a machine with an uncovered (state, event) pair fails compilation with `fsm: no row for (:idle, :go); add a transition, ignore or invalid`. The build showed it red first with the check disabled.
- Release start line, re-run by the coordinator from the built release in a scratch Herdr terminal:

  ```text
  foreman 0.1.0 started
  ```

- `git diff 3003e6c..f6713c6 -- tickets docket.toml .gitignore` is empty.

Not verified: nothing drives a build yet; machine generation, the skills factory check and the model check are fm-0v5.2 and fm-0v5.3.

## Merge Danger

**Door:** two-way

The old code is intact on `origin/legacy` at the commit this branch starts from; reverting the merge restores it on main.

**Blast Radius:** checkout

Anything that builds or runs the old app, its `foreman` CLI source or its deploy scripts from main's checkout stops working after merge. Installed binaries and running services are not touched by this pull request. `.gitignore` still carries old Phoenix entries (harmless).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
