# Brief: fm-0v5.21

## This build
- Ticket: fm-0v5.21
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/foreman-worktrees/fm-0v5.21-pin-research-closeout on chore/fm-0v5.21-pin-research-closeout
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.21-pin-research-closeout
- Base: ab2ea63c1b48343dc4c9ab489cd71062291d1f6e
- Report: ~/dev/utils/foreman/builds/fm-0v5.21/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The runner's compiled table matches the live skills blueprint again, including the research-only ending: a research ticket in review whose results the owner has accepted goes to close-out and is retired once, with no pull request; a code ticket can never take that row. The pin, the generated table and its document, the guard, the drive code, the model and the watcher's replay agree, and the compiled digest equals the digest of the live blueprint.


## Read first
- Ticket `fm-0v5.21` (`docket show fm-0v5.21` in the main checkout) and the previous pin bumps for the pattern: `builds/fm-0v5.19/report.md` and `builds/fm-0v5.20/report.md`.
- In `~/dev/utils/skills`, read-only: `git diff 4ab2ad2..main -- factory/factory.yaml` (commit `b6b61c6`, sk-xr6.21): the research edge from review to close-out with its `x-house` ticket label, and the runner row `reviewing --research_accepted--> closing` with guard `research_ticket` and effect `retire_research`; `builds/sk-xr6.21/report.md` for the contract (`closeout.py retire <id> --review` after the latest docket review is Accept and the research ticket is closed; repeating it appends nothing). Probe, don't guess (house rule 9): find how docket reports a research ticket and its review (`docket --skill`, `docket show --help`, `docket review --help` if it exists, and the scripts that read it in `skills/dispatch/scripts`; grep `wayfinder:research` and `--review`), with real samples, and what an open review, an Accept and a later Send back each look like.
- This repo at main: `README.md`, `AGENTS.md`, `factory.pin`, the generated `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md`, `lib/foreman/build_guards.ex`, `lib/foreman/runner/drive.ex` (how `reviewing` is observed today, `Drive.reported/3` and `Design.ticket/3` as examples of reading a verified docket fact), `records.ex`, `repo_facts.ex`, `replay.ex`, `model/Runner.tla`, `lib/foreman/build_model.ex` and their tests.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.21

## Skills
- `tdd`, red first:
  1. the generator check: red against the old pin with the live blueprint, green after the new pin line and `mix foreman.factory.generate`; snapshot mutation fixtures updated without weakening what they assert;
  2. guard `research_ticket` as a pure function: true only for a ticket verified as research by the label the blueprint names; a code ticket, a missing label list or an unreadable ticket is false;
  3. the runner in a scratch repo against stub scripts: a research ticket in review with a current Accept and a closed ticket runs the retire form once and reaches the end, including across a restart between the call and its record; an open review, a Send back after an earlier Accept, an Accept on an open ticket, or a code ticket moves nothing;
  4. the model: TLC holds every rule on the regenerated table; a mutant that lets a non-research build take the row is caught (it would end without publish or merge);
  5. the watcher: a coordinator's recorded review to close-out move on a research ticket agrees; the same move on a code ticket disagrees.
- The real `closeout.py retire <id> --review` runs once in a scratch repo (never this repo or any tracked repo), with the command and output in the report.
- No child sessions except scratch Herdr terminals where a check needs a real one (`hc run --bg --label scratch=1 --label ticket=fm-0v5.21 ...`, killed and removed after). No `Process.sleep` in tests.


## Decisions already made
- The blueprint is the source: take the row exactly as skills merged it. Never edit generated files by hand; regenerate. Change no other row.
- The owner's acceptance is read from docket's own review record for that ticket; the runner never infers it from text, from a closed ticket alone, or from a retired build. Unknown or unreadable means the row is not taken.
- Whether a ticket is research comes from a verified docket read of that ticket, id checked, as `Design.ticket/3` does for visibility. If docket exposes no readable review verdict, stop and report it as skills or docket work; do not invent one.
- `retire_research` is at most once from the runner: an attempt whose outcome is unknown becomes a hold through the existing hold row, not a retry, unless the skills report shows the call is safely repeatable, in which case say so and rely on it explicitly.
- Pin the newest skills main whose runner rows you can table completely, as one commit; `factory.pin` stays the single line it is. If skills main has rows beyond this one when you start, table them, leave their effects refusing by name, and list them.


## Scope and boundaries
- Allowed: `factory.pin`; the generated `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md` (generator only); `lib/foreman/build_guards.ex`; `lib/foreman/runner/drive.ex`, `records.ex`, `repo_facts.ex`, `commands.ex`, `build.ex` and `repo.ex` only as far as this one row needs; `lib/foreman/runner/replay.ex`; `model/`, `lib/foreman/build_model.ex`; their tests and fixtures; `README.md` where it lists how a build ends.
- Off limits: the generator and `lib/foreman/fsm*`; `lib/foreman/runner/hold.ex`, `design.ex`, `question.ex`; every other row's handling; `lib/foreman/tally.ex`; `tickets/`; `docket.toml`; the skills, docket and dotfiles repos (read-only); any push; any real `launch.py` or `closeout.py` call with effects outside a scratch repo; any `gh` call; any docket write.
- Other foreman work is queued behind this build and edits `hold.ex`, the question and relay code and the design code; keep your edits local to this row so those merge cleanly.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` set as the README says).
- The report quotes the new pin line, shows the compiled digest equal to the SHA-256 of `factory/factory.yaml` at the pinned commit, quotes the regenerated row, and shows that no other state/event choice changed.
- Each of the five seams has a test seen red first (or a mutation that turns it red); the report names each with its red message.
- The report states exactly which docket output the research and review facts are read from, with real samples, and what counts as unknown.
- Both parallel suites and the serial suite pass on the final tip. No file under `tickets/` changed. The report ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.21 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/foreman-worktrees/fm-0v5.21-pin-research-closeout. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
