# Brief: fm-0v5.1

## This build
- Ticket: fm-0v5.1
- Coordinator: Herdr terminal t31k
- Worktree: ~/dev/utils/fm-runner-skeleton on feat/fm-0v5.1-runner-skeleton
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-runner-skeleton
- Base: 3003e6c6abc7dca3e1263d270d4261b11977e196
- Report: ~/dev/utils/foreman/builds/fm-0v5.1/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The repo root of this worktree is a fresh Mix project for the factory runner (OTP application `:foreman`, release `foreman`) in place of the old Phoenix app. It carries a port of `Foreman.Fsm` with its compile-time coverage check, a `mix precommit` gate, and a release that prints a start line when run in a Herdr terminal. Two `hc` probes are run and their results written down in the repo, so later runner tickets build on checked facts.


## Read first
- `~/dev/utils/skills/docs/specs/factory-runner.md`: decisions 11, 12, 14 and 32, the verification plan ("First runner build ticket" line) and "Ask-first boundaries". Its pack is `factory-runner.design.md` beside it; the breakdown is `factory-runner.tickets.md` item 5.
- Ticket `fm-0v5.1` and its epic `fm-0v5` (`docket show <id>` in the main checkout).
- The code to port, in this worktree before you remove it: `lib/foreman/fsm.ex`, `lib/mix/tasks/foreman.fsm.docs.ex`, `test/foreman/fsm_*.exs`. Read only these and what they directly need; do not study the rest of the old app.
- `hc --skill` before the probes (hc version on this machine: 0.1.23).
- `~/dev/AGENTS.md` (Elixir house rules). The repo's current `AGENTS.md` describes the old Phoenix app: replace it with one for the runner.


## Tickets
fm-0v5.1

## Skills
- `tdd` at the public seam of `Foreman.Fsm`: the pure `step` and the compile-time coverage check (a machine missing a row must fail compilation). Port the existing Fsm tests as the starting red/green set and drop tests for machines that no longer exist.
- No test seam for the probes: they are recorded observations, not code under test.
- You may start scratch Herdr terminals for the probes and for running the release (`hc run --bg --label scratch=1 ...`), and must kill and remove each one you started. No other child sessions.


## Decisions already made
- The Mix project is the repo root: OTP app `:foreman`, release `foreman` (spec decision 11). Written from scratch; only `Foreman.Fsm` and small helpers it needs are ported (sk-q-6ecfcbdaf8207800).
- The old code is removed by this pull request. `origin/legacy` already holds it at the same commit as main; do not create, move or push any branch.
- The runner reads and writes nothing under `~/.config/foreman`.
- The runner runs from a built release, never a live checkout (decision 32).
- `mix precommit` checks format, compiles with warnings as errors and runs the tests (decision 14). The skills factory check, machine generation and the model check belong to later tickets (fm-0v5.2, fm-0v5.3): leave them out.
- No Phoenix, Ecto, Postgres or web assets in the new project.


## Scope and boundaries
- Allowed: everything at the worktree root except the paths below. Remove the old app (`lib/`, `test/`, `assets/`, `priv/`, `config/`, `docs/`, old scripts and top-level Phoenix files) and add the new project, a README and AGENTS.md for the runner (keep `CLAUDE.md` as a link to AGENTS.md if it is one today), and the probe record at `docs/probes.md`.
- Keep untouched: `tickets/` (every file), `.git*` files that still apply, and `docket.toml` if present.
- Off limits: the `legacy` branch, `~/.config/foreman`, `~/dev/utils/foreman.old`, the skills, docket and dotfiles repos, any systemd unit or service, any push.
- Probes use only scratch terminals you start. Never send to, read or stop anyone else's terminal, and never restart the Herdr core.
- No sibling builds are running in this repo. Blocked behind this ticket: fm-0v5.2 (generated machine) and fm-0v5.4 (command runner); leave their work to them.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes in the worktree with zero compile warnings.
- Removing one row from a test machine fails compilation with the `Foreman.Fsm` coverage check, shown by a test.
- `MIX_ENV=prod mix release foreman` builds, and the built release (run from `_build/prod/rel/foreman`, not `mix run`) started in a scratch Herdr terminal prints its start line: one line naming `foreman`, its version and that it started. Quote the `hc read` output in the report.
- `docs/probes.md` records, with the `hc` version, the exact commands run and the observed output, for each probe:
  1. Does `hc send` to a plain program (the release reading stdin, not an agent) deliver exactly one line per message? Include a multi-line message and two sends in quick succession.
  2. Can `hc events` be filtered to the runner's own children and to `ticket=` labels? Say which flags work, or that it cannot and what the runner must filter itself.
  Each ends with a one-line conclusion the next tickets can rely on. An honest "does not work" is a valid result; do not build workarounds.
- No file under `tickets/` changed.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.1 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-runner-skeleton. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
