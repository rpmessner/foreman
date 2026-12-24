# Brief: fm-0v5.23

## This build
- Ticket: fm-0v5.23
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/foreman-worktrees/fm-0v5.23-instruction-status on chore/fm-0v5.23-instruction-status
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.23-instruction-status
- Base: a154116c8c94da98bea0285d4307d7e7fd652c35
- Report: ~/dev/utils/foreman/builds/fm-0v5.23/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The runner reads a ticket's stop and resume instruction history from `instruct.py status <ticket> --json` instead of from its own regular-expression copy of the note format. What the owner-resume guard requires does not change; only where the facts come from. No copy of the note format remains in `lib/`.


## Read first
- Ticket `fm-0v5.23` (`docket show fm-0v5.23` in the main checkout).
- In `~/dev/utils/skills`, read-only: `builds/sk-xr6.80/report.md` (the command: every instruction in creation-note order with id, kind, status, round, terminal, order and binding; `order` is the index of the latest note for that row; prose resumes report kind `ordinary`; exact `resume <ticket>` is `resume`; `binding` is null for resumes and ordinary instructions), then `skills/dispatch/scripts/instruct.py` and `test_instruct.py` for the exact output. Probe the real command in a scratch repo before relying on any field (house rule 9), including a stop, its resume, a later stop, a prose resume, and a ticket with no instructions.
- This repo at main: `lib/foreman/runner/repo_facts.ex` (`@instruction_note`, `instruction_notes/1`), `lib/foreman/runner/hold.ex` (`resume_candidates`, `current_resume`, the replay added by fm-0v5.22), `lib/foreman/build_guards.ex` (`matching_owner_stop`, `matching_completed_resume?`), `lib/foreman/runner/commands.ex` (how scripts are called and marked read-only), the stop, resume, refusal and replay tests in `test/foreman/runner_test.exs` and the guard tests, and `builds/fm-0v5.20/report.md` for why the copy exists.
- `~/dev/AGENTS.md` (Elixir house rules).


## Tickets
fm-0v5.23

## Skills
- `tdd`, red first:
  1. the history comes from the command: with a stub `instruct.py status` answering and a ticket body that carries no notes (or misleading ones), the existing resume still works; today's code would read the body;
  2. every refusal case in the existing guard and runner tests stays a refusal with the new source: wrong stop, round or terminal, a newer stop, an unfinished stop, resume recorded before the stop, another instruction's hold;
  3. an unreadable, malformed, wrong-ticket or non-list answer means no resume and no replay, as an unreadable ticket body does today.
- The real `instruct.py status <ticket> --json` runs in a scratch repo (never this repo or any tracked repo); its output is quoted in the report next to the fields the runner reads.
- No child sessions except scratch Herdr terminals where a check needs one (`hc run --bg --label scratch=1 --label ticket=fm-0v5.23 ...`, killed and removed after). No `Process.sleep` in tests.


## Decisions already made
- The table and the pin do not change.
- "Resume follows the stop in note order, with no newer stop" must be re-derived against the command's definition of `order` (latest note for the row, so an outcome moves it). If the command's output cannot express a fact the guard needs (for example the creation position of a row separately from its latest outcome), stop and report that as skills work; do not keep a partial copy of the note format to fill the gap.
- The ticket identity is checked: the answer is used only if the command was asked for this ticket and succeeded; anything else is "history unavailable".
- Existing tests that feed notes through the ticket body may be rewritten to feed the stub command, but each must assert the same outcome as before.


## Scope and boundaries
- Allowed: `lib/foreman/runner/repo_facts.ex`, `lib/foreman/runner/hold.ex` (only where the history is read), `lib/foreman/runner/commands.ex`, `lib/foreman/build_guards.ex` only if the facts' shape must change, their tests and stub scripts, `README.md` only if it describes where the history comes from.
- Off limits: `factory.pin` and generated files; `model/`; the generator and `lib/foreman/fsm*`; `drive.ex`, `design.ex`, `question.ex`, `records.ex`, `replay.ex`, `repo.ex`, `build.ex`; `lib/foreman/tally.ex`; `tickets/`; `docket.toml`; the skills, docket and dotfiles repos (read-only); any push; any `gh` call; any docket write outside a scratch repo.
- Another foreman build (fm-0v5.10, design question and try-it steps) will run at the same time and edits `drive.ex`, `records.ex` and `design.ex`; stay out of them. In `test/foreman/runner_test.exs` touch only the stop, resume and replay tests and their helpers.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` set as the README says).
- `rg 'instruction [0-9a-f\\(]' lib/` and a read of `repo_facts.ex` show no copy of the note format left.
- Each of the three seams has a test seen red first; the report names each with its red message.
- The report quotes the real command's output from the scratch run and names the skills commit it ran against.
- Both parallel suites and the serial suite pass on the final tip. No file under `tickets/` changed. The report ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.23 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/foreman-worktrees/fm-0v5.23-instruction-status. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
