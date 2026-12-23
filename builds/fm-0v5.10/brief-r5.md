# Brief: fm-0v5.10

## This build
- Ticket: fm-0v5.10
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/foreman-worktrees/fm-0v5.10-design-question-tryit on feat/fm-0v5.10-design-question-tryit
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.10-design-question-tryit
- Base: a154116c8c94da98bea0285d4307d7e7fd652c35
- Report: ~/dev/utils/foreman/builds/fm-0v5.10/report-r5.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
A visible build runs the rest of its path from the table without holding: after the mockups pass review, the runner starts the writer for the pictured design question, files the question, retires the design round and waits for the owner's pick; and after a try-it at the current head, it starts the PR writer and publishes. Every effect that the pinned blueprint and skills' scripts now support is wired; any effect whose skills contract is still missing keeps refusing by name and is listed as skills work.


## Read first
- Ticket `fm-0v5.10` (`docket show fm-0v5.10` in the main checkout). Part 1 is on main (PR 21); read `builds/fm-0v5.10/report-r4.md`, especially "Unavailable effects and guards" and "Not verified", and `builds/fm-0v5.10/review.md` including its correction section.
- This repo at main: the generated `lib/foreman/build_machine.ex` rows for `design_review`, `writing_design_question`, `filing_design_question`, `design_pick`, `rebriefing`, `trying` and `writing_pr` (read, never edit); `lib/foreman/runner/drive.ex` (`start_design_question_writer` records the reviewer pass and then refuses; `start_pr_writer` from `:trying` refuses; `file_design_question`, `retire_design_round`), `design.ex`, `records.ex` (how those states are rebuilt), `build.ex` line ~271 (the `:not_implemented, :start_pr_writer` special case), `effects.ex`, and the design and try-it tests in `test/foreman/runner_test.exs`.
- In `~/dev/utils/skills`, read-only, at current main: `factory/factory.yaml` for those rows; `skills/dispatch/scripts/launch.py` (`worker writer`, `prepare`, `fill`, `start`, `go --from`), `closeout.py` (`retire --design-round`, `check_retire`), `validate_result.py` (writer and presenter results), and the reports of the skills tickets that defined these contracts since part 1 (search `builds/sk-xr6.4*`, `sk-xr6.5*` for design question, writer, design round and try-it). Probe each real script in a scratch repo before wiring it (house rule 9); part 1 found three contract gaps by probing.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.10

## Skills
- `tdd`, red first, in a scratch repo against stub scripts:
  1. mockup review pass: the writer for the pictured question starts once, its validated result leads to the question being filed once, the design round is retired once, and the build waits at the pick; a restart at each step repeats nothing;
  2. the owner's pick after a retired round supplies the real brief through the split `prepare`, `fill`, `start` path and reaches build (rows 10 to 12), including the slot grant the real `start` asks for;
  3. after a try-it presented at the current head, the PR writer starts with the try-it evidence and publish follows; a stale or failed try-it still sends one round and never starts the writer;
  4. a review that sends a visible build back after try-it returns it to review before publish (the route-back row), and try-it must be repeated at the new head;
  5. each effect whose contract is still missing refuses by name and records a hold, with one assertion each.
- The built release runs a visible ticket in a scratch repo from select to publish with stub scripts, the call log in the report.
- No child sessions except scratch Herdr terminals where a check needs one (`hc run --bg --label scratch=1 --label ticket=fm-0v5.10 ...`, killed and removed after). No `Process.sleep` in tests.


## Decisions already made
- The table is the only source of the next step. Wire effects; add no transitions, and do not reorder a row's effects. If a row's order cannot be executed with skills' real scripts (part 1: row 7 retires before the question exists, and `check_retire` requires the question), stop on that row, keep it refusing, and report the exact conflict as skills work. Do not work around it.
- The runner never files or answers a docket question for the owner except through the effect the table names for the pictured design question, using skills' own command for it; it never picks a design.
- Visibility and the pick come from verified docket reads (`Design.ticket/3`); unknown means no product build.
- Effects run at most once: a recorded attempt with an unknown result holds; it does not retry, unless the skills report for that script says a repeat is safe, in which case say so and rely on it explicitly.
- Remove the `{:not_implemented, :start_pr_writer}` special case in `build.ex` only if the try-it writer start is fully wired.


## Scope and boundaries
- Allowed: `lib/foreman/runner/drive.ex` (design, try-it and writer paths), `design.ex`, `records.ex` (rebuilding the design and try-it states), `build.ex` and `effects.ex` only where those effects need it, `packet.ex`, `agent_result.ex`, `commands.ex`, `repo_facts.ex` as far as the rows need; their tests and fixtures; `README.md` where it says Foreman holds at the design-question writer and at the PR writer after try-it.
- Off limits: `factory.pin` and the generated table and its document; `model/`; the generator and `lib/foreman/fsm*`; `lib/foreman/runner/question.ex`; `hold.ex` (another build, fm-0v5.23, is changing how instruction history is read there and in `repo_facts.ex` `instruction_notes`); the answer relay and research close-out paths in `drive.ex` and `records.ex`; `lib/foreman/tally.ex`; `tickets/`; `docket.toml`; the skills, docket and dotfiles repos (read-only); any push; any real `launch.py` or `closeout.py` call with effects outside a scratch repo; any `gh` call; any docket write outside a scratch repo.
- In `test/foreman/runner_test.exs` touch only the design, try-it and publish tests and their helpers.


## Browser checks
None


## Design
None: nothing a user sees changes.


## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` set as the README says).
- Each seam has a test seen red first; the report names each with its red message.
- The report lists every design and try-it effect as wired or still refusing, and for each refusal the exact skills contract that is missing, with the probe that showed it.
- The release scratch run's call log is in the report.
- Both parallel suites and the serial suite pass on the final tip. No file under `tickets/` changed. The report ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.10 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/foreman-worktrees/fm-0v5.10-design-question-tryit. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
