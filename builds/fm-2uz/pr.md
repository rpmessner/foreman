## Summary

Four leftovers from the first two runner builds.

```text
Foreman.Command.run/2
  per-call :destination_checker → :foreman application config → HOUSE_GUARD_CHECK_FILE
  missing setting or checker file → :hook_unavailable before Bash starts
```

Tracks `docket.toml` with `prefix = "fm"`, corrects the `hc send` conclusion without changing the recorded probe, and removes legacy ignores. `HOUSE_GUARD_HOOKS_DIR` is unchanged.

## Evidence

- **Unset checker, red first:** `ERL_FLAGS='+S 4:4' nice -n 19 mix test --max-cases 4 test/foreman/command_test.exs:54` failed with `match (=) failed`. Expected `{:hook_unavailable, "check-file.py", reason}`; the old default ran the real checker and returned `{:refused, "check-file.py", "Could not verify shell destinations or file path: CalledProcessError: Command '['shfmt', '-ln', 'zsh', '--to-json']' returned non-zero exit status 1."}`. The same test passed after removing the default; it checks that the reason names the setting and the command leaves no marker.
- **Configured checker, red first:** `ERL_FLAGS='+S 4:4' nice -n 19 mix test --max-cases 4 test/foreman/command_test.exs:62` failed with `match (=) failed`. Expected `{:ok, %{stdout: "ran"}}`; got `{:hook_unavailable, "check-file.py", "set HOUSE_GUARD_CHECK_FILE to the checker path"}` before the environment fallback was wired. The same test then passed and observed a marker written by the configured checker.
- **Full suite:** `env -u HOUSE_GUARD_CHECK_FILE ERL_FLAGS='+S 2:2' nice -n 19 mix precommit` ran 55 tests with 0 failures or exclusions. A separate run with `HOUSE_GUARD_CHECK_FILE=/dev/null/check-file.py` printed `Live checker test skipped. Set HOUSE_GUARD_CHECK_FILE to check-file.py.` and passed 14 command tests with 1 excluded.
- **Records:** `git ls-files docket.toml` lists the file and `git show HEAD:docket.toml` prints the one line. `rg -n 'dev/utils/skills' lib` found no matches. The diff changes only the conclusion in `docs/probes.md`, leaves `tickets/` untouched, and passes `git diff --check`. Offline `docket check` in the main checkout returned valid with warnings about unrelated tickets.
- **Recorded final gate:** `mix precommit` at `9d49b3d9838941b9fea108fe8bb65d9a55759613`. `closeout.py` printed `check_gate fm-2uz: ok` and `gates chore/fm-2uz-housekeeping: ok`; `gates.json` records exit 0 for that HEAD.

```sh
(cd <main checkout> && env -u HOUSE_GUARD_CHECK_FILE ERL_FLAGS='+S 2:2' nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-2uz --gate 'mix precommit')
```

No UI changed. No preview, browser evidence, or test terminals were needed.

Not verified: no live release launch or new Herdr probe; the recorded probe output is unchanged.

## Merge Danger

**Door:** two-way

**Blast Radius:** configuration

Launches that relied on the old checkout path must now set `HOUSE_GUARD_CHECK_FILE` or configure `:destination_checker`. Foreman refuses guarded commands until the checker is available.

Tickets: fm-2uz

🤖 Generated with [Claude Code](https://claude.com/claude-code)
