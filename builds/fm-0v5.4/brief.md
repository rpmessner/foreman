# Brief: fm-0v5.4

## This build
- Ticket: fm-0v5.4
- Coordinator: Herdr terminal t31k
- Worktree: ~/dev/utils/fm-command-runner on feat/fm-0v5.4-command-runner
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-command-runner
- Base: 274f2d30d541f2033702cbb76a859273e14ab3d7
- Report: ~/dev/utils/foreman/builds/fm-0v5.4/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The runner has one command module through which every external command runs. Each command first passes the house pre-command hooks and is refused if a hook refuses or cannot run; it has a hard OS-level timeout that kills its whole process group; a command that may have acted and then timed out or crashed is reported as `result unknown: check <what>` and never repeated without a lookup; transient answers are retried. Tests prove this against stub scripts in a scratch repo and scratch docket project.


## Read first
- `~/dev/utils/skills/docs/specs/factory-runner.md`: decisions 31 and 32, acceptance checks 4, 6 and 7, the verification plan's seams, and "Ask-first boundaries". Breakdown: `factory-runner.tickets.md` item 8.
- Ticket `fm-0v5.4` and epic `fm-0v5` (`docket show <id>` in the main checkout).
- This repo's `AGENTS.md`, `README.md` and `docs/probes.md` (merged from fm-0v5.1), and `lib/foreman/fsm.ex` for the house shape of effects as data.
- `~/dev/AGENTS.md` (Elixir house rules: no `Process.sleep` in tests, zero warnings, no needless deps).
- The hooks, read-only: `~/.claude/hooks/` and how pi's house-guard in the skills repo (`pi/house-guard/`) feeds a Bash command to them. Probe their input and exit contract by running them on harmless commands before relying on it (house rule 9), and write the contract you observed into the module docs.


## Tickets
fm-0v5.4

## Skills
- `tdd` at the command module's public function (one call: command, working directory, timeout, whether it may act, what to check if the result is unknown), returning its outcome as data. Seams, red first:
  1. a hook refusal means the command never runs (a stub that would write a marker file leaves none);
  2. a hook that cannot run (missing or crashing) refuses the command: fails closed;
  3. a hanging stub that starts a child is killed with its child at the timeout, and a second command started alongside it completes meanwhile;
  4. a stub that acts (appends to a file, standing in for a push) and then hangs returns result unknown naming what to check, and the file shows exactly one act;
  5. a transient answer is retried and a real failure is not recorded as transient.
- Use deterministic waits (monitors, messages, file checks), never `Process.sleep`.
- You may start scratch Herdr terminals only if a check needs one (`hc run --bg --label scratch=1 --label ticket=fm-0v5.4 ...`), and must kill and remove each. No other child sessions.


## Decisions already made
- Outcomes are data, not side effects: the module returns for example ok with output, refused by hook, timeout, result unknown with its check line, transient exhausted, or failed. The build machine that turns `timeout` and `result unknown` into holds arrives with fm-0v5.2 and fm-0v5.5; do not build a hold, a machine or docket writes here. "Its build holds while another build moves" is shown at this seam by the hanging command not blocking a concurrent one.
- The hooks are the ones in `~/.claude/hooks/` as pi's house-guard runs them; the runner calls them, it does not reimplement their rules (decision 31). The hook directory is configuration so tests can point at stub hooks.
- Acceptance 4 at this seam: a `gh pr merge` command with no Approve on the current head is refused by the real merge hook against a scratch docket project, and a stub `gh` on PATH records that it was never called. Never run a real `gh pr merge`, push or docket owner command.
- The timeout is enforced at the OS level on the process group (the BEAM dying must not leave the command running). Choose the mechanism, justify it in the module doc, and prove the child-process kill in a test.
- A command is declared as may-act or read-only by its caller; only may-act commands produce result unknown. No pattern matching to stop processes: stop only what this call started, by the PID or group it recorded.
- Prefer the standard library; add a dependency only if the OS-level kill cannot be done soundly without one, and say why in the report.


## Scope and boundaries
- Allowed: `lib/foreman/` (new command module and small helpers), `test/` (tests, stub scripts and scratch-repo fixtures created under a temp directory per test), `mix.exs` if needed, `README.md` and `AGENTS.md` for one or two lines a reader now needs.
- Off limits: `lib/foreman/fsm.ex` and `lib/foreman/fsm/` behaviour, `tickets/`, `docket.toml`, `~/.claude/hooks/` and the dotfiles, skills and docket repos (read-only), `~/.config/foreman`, the `legacy` branch, any push, any real pull request, any real docket project (use a scratch one in a temp directory).
- No sibling builds are running in this repo. fm-0v5.2 (generated machine) is blocked on skills work and will build on this repo later; keep the command module independent of any machine.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes with zero compile warnings, and the suite passes twice in a row and with `--max-cases 1` (no leaked processes or temp files between tests).
- Each of the five seams above has a test that was seen red first; the report names each test and its red message.
- After the timeout tests, no stub process or child survives (the test asserts the recorded PIDs are gone).
- The report states the observed hook contract (input, exit codes) and which hook refused the merge command.
- No file under `tickets/` changed.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.4 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-command-runner. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
