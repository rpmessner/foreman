# Brief: fm-2uz

## This build
- Ticket: fm-2uz
- Coordinator: Herdr terminal t31k
- Worktree: ~/dev/utils/fm-housekeeping on chore/fm-2uz-housekeeping
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-housekeeping
- Base: 7c26cd42e402f7629293ead5c2405cddf18057d8
- Report: ~/dev/utils/foreman/builds/fm-2uz/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
Four small leftovers from the first two runner builds are cleared: the repo tracks its docket config, the probe record's `hc send` conclusion matches its recorded output, the command runner no longer assumes where the skills checkout lives, and `.gitignore` carries only entries that apply to this project.


## Read first
- Ticket `fm-2uz` (`docket show fm-2uz` in the main checkout): its Touches list is the whole task.
- `AGENTS.md`, `README.md`, `docs/probes.md`, `lib/foreman/command.ex` (module doc and `configured_path`), `test/foreman/command_test.exs`.
- `~/dev/AGENTS.md` (Elixir house rules).


## Tickets
fm-2uz

## Skills
- `tdd` at `Foreman.Command.run/2` for the checker path only, red first: with no checker path configured anywhere the command is refused as hook unavailable and never starts; with the path given by the new setting it is used.
- No test seam for `docket.toml`, `docs/probes.md` or `.gitignore`: they are records and config.
- No child sessions.


## Decisions already made
- `docket.toml` at the repo root is exactly one line: `prefix = "fm"`. The main checkout has the same file untracked; do not touch the main checkout.
- Checker path: drop the hard-coded `~/dev/utils/skills/pi/house-guard/check-file.py` default. Resolve it, in order, from the per-call option, the `:foreman` application environment, then an environment variable `HOUSE_GUARD_CHECK_FILE`. If none is set, or the file is missing, the command is refused (fails closed) with a reason naming the setting. Keep `HOUSE_GUARD_HOOKS_DIR` as it is. Tests set the path explicitly; `mix precommit` must not depend on the variable being exported, so point the tests that use the real checker at it through test config or a clearly named helper that skips with a message naming the setting if the real checker is absent.
- `docs/probes.md`: change only the `hc send` conclusion. Say that single-line sends arrived one line each and in order, a multi-line send arrived as several lines, so a sender that keeps each message to one line gets clean lines and anything else needs polling. Leave the commands and recorded output untouched.
- `.gitignore`: remove the Phoenix asset, digest, deploy, Node, escript and beads/Dolt entries; keep the Mix, crash dump, archive, cover and tmp entries.


## Scope and boundaries
- Small. Allowed: `docket.toml`, `docs/probes.md`, `.gitignore`, `lib/foreman/command.ex`, `test/foreman/command_test.exs`, `test/test_helper.exs`, `config/` only if test config needs it, and one line each in `README.md` and `AGENTS.md` for the new setting.
- Off limits: `lib/foreman/command_watchdog.py`, `lib/foreman/fsm*`, `tickets/`, `~/.claude/hooks`, the skills, docket and dotfiles repos, any push.
- No sibling builds are running in this repo.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `git ls-files docket.toml` lists the file and its content is the one line above.
- The two checker-path tests exist and were seen red first; the report gives each red message.
- `rg -n 'dev/utils/skills' lib` finds nothing.
- `docs/probes.md` conclusion reads as decided, with the recorded output unchanged (`git diff` shows only the conclusion lines).
- No file under `tickets/` changed.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-2uz --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-housekeeping. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
