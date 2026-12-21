# Brief: fm-0v5.17

## This build
- Ticket: fm-0v5.17
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/fm-0v5.17-build-names on fix/fm-0v5.17-build-names
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.17-build-names
- Base: 932d5e4827acf0b8ea86d41c6b7658d2fce43ddd
- Report: ~/dev/utils/foreman/builds/fm-0v5.17/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The runner names each build the way the launcher now requires, `<ticket id>-<slug>` with the id keeping its dot, so `launch.py prepare` is not refused when the runner drives a real ticket.


## Read first
- Ticket `fm-0v5.17` (`docket show fm-0v5.17` in the main checkout): the slug rule is written there.
- This repo: `README.md`, `AGENTS.md`, `lib/foreman/runner/drive.ex` (where the build name and branch are made), `lib/foreman/runner/repo.ex` (the docket record it already has), `test/fixtures/runner/dispatch.py` (the stub launcher's name rule) and the dotted-ticket tests in `test/foreman/runner_test.exs`.
- The real rule, read-only (house rule 9: probe, don't guess), in `~/dev/utils/skills`: the name check in `skills/dispatch/scripts/launch.py` (`prepare` and `go`) and its tests in `test_launch.py`; `skills/dispatch/launch.md` ("Name a new build").
- `~/dev/AGENTS.md` (Elixir house rules).


## Tickets
fm-0v5.17

## Skills
- `tdd`, red first:
  1. the stub launcher in `test/fixtures/runner/dispatch.py` applies the real rule (refuses a name that is not `<ticket id>-<slug>`, id exact including the dot); the existing dotted-ticket runner test goes red against it, then green with the new name;
  2. the slug as a pure function: lowercase title, each run of characters outside a-z and 0-9 becomes one dash, at most the first three words, no leading or trailing dash, and `build` when nothing is left (a title of only punctuation, an empty title, a non-Latin title).
- No child sessions. No `Process.sleep` in tests.


## Decisions already made
- The name is `<ticket id>-<slug>`; the slug comes from the ticket title by the rule in the ticket. The branch stays `<fix|chore|feat>/<ticket id>` by ticket type, as now.
- The title comes from the docket record the runner already read; no new docket lookup.
- If the real launcher's rule differs from the ticket's wording (length limit, allowed characters), follow the launcher and say so in the report.


## Scope and boundaries
- Allowed: `lib/foreman/runner/drive.ex` (and `repo.ex` only if the title is not yet passed through), `test/fixtures/runner/dispatch.py`, `test/foreman/runner_test.exs`, `README.md` if it states the old name rule.
- Off limits: everything else in the drive path, the table, `factory.pin`, `model/`, `tickets/`, the skills repo (read-only), any push, any real `launch.py prepare` outside a scratch fixture repo.
- Sibling builds that may run at the same time, all from main at or after `932d5e4`: fm-0v5.8 (build questions, running as `fm-0v5.8-answerer`), fm-0v5.9 (holds and recovery, running as `fm-0v5.9-holds`), fm-0v5.10 (design and try-it), fm-0v5.16 (`replay.ex`) and fm-0v5.15 (`tally.ex`). The first three also edit `drive.ex`, the stub launcher and `runner_test.exs`: keep your change small and local to the name so the branches merge cleanly; publish merges main for you. If you notice a problem in a sibling's area, report it; do not fix it.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- The dotted-ticket runner test passes against a stub that enforces the real rule, and the slug tests pass; each was seen red first and the report gives the red message.
- One real check that the name is accepted: either the launcher's own name-check function called read-only on the names the runner produces for `fm-0v5.17` and `sk-xr6.39`, or a `launch.py prepare` in a scratch fixture repo. The report quotes it.
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` pointing at the skills checkout and `HOUSE_GUARD_CHECK_FILE` at its `pi/house-guard/check-file.py`).
- The report ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.17 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-0v5.17-build-names. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
