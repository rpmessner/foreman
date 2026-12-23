# Brief: fm-0v5.24

## This build
- Ticket: fm-0v5.24
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/foreman-worktrees/fm-0v5.24-pin-send-back on chore/fm-0v5.24-pin-send-back
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.24-pin-send-back
- Base: 45a44e3c966a86659fd7f4a8a80d7aecbe2328ff
- Report: ~/dev/utils/foreman/builds/fm-0v5.24/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The runner's compiled table matches the live skills blueprint again, including the research send-back step: a research ticket in review whose results the owner sent back, and whose earlier build's resources were retired, gets one fresh prepare and one briefer; nothing else takes that row. The pin, the generated table and its document, the guards, the drive code, the model and the watcher's replay agree, and the compiled digest equals the SHA-256 of the live `factory/factory.yaml`.


## Read first
- Ticket `fm-0v5.24` (`docket show fm-0v5.24` in the main checkout) and the last pin bump for the pattern: `builds/fm-0v5.21/report.md` (research accept row; this row is its sibling).
- In `~/dev/utils/skills`, read-only: `git diff 1c66e6f..main -- factory/factory.yaml` (commit `095db4a`, sk-xr6.26): the research edge from review to prepare with its `x-house` ticket label, and the runner row `reviewing --research_sent_back--> briefing` with guards `research_ticket` and `research_resources_retired` and effects `launch_prepare`, `start_briefer`. Read `builds/sk-xr6.26/` (report and review) for the contract: what "resources were retired" means in the records and which launch form the coordinator uses. Probe, don't guess (house rule 9): get real samples of what docket and the loop record show for a research review that is open, accepted, and sent back, before and after the earlier build is retired.
- This repo at main: `README.md`, `AGENTS.md`, `factory.pin`, the generated `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md`, `lib/foreman/build_guards.ex`, and in `lib/foreman/runner/`: `repo_facts.ex` (`research_accept/4`, `research_questions/2`), `drive.ex` (`retire_research`, how `reviewing` is observed, `launch_prepare`, `start_briefer`), `records.ex` (`research_closeout/1`, `research_retired?/3`), `replay.ex`; `model/Runner.tla`, `lib/foreman/build_model.ex` and their tests.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.24

## Skills
- `tdd`, red first:
  1. the generator check: red against the old pin with the live blueprint, green after the new pin line and `mix foreman.factory.generate`; snapshot mutation fixtures updated without weakening what they assert;
  2. guard `research_resources_retired` as a pure function: true only on verified facts that the earlier build's worktree, branch and terminal are gone as skills records it; unknown or unreadable is false;
  3. the runner in a scratch repo against stub scripts: a research ticket in review with a current Send back and a retired earlier build runs prepare once and starts one briefer, including across a restart between the launch attempt and its record; an Accept, an open review, an earlier Send back followed by Accept, resources still present, or a code ticket takes no step;
  4. the model: TLC holds every rule on the regenerated table; a mutant that lets a non-research build, or a build whose resources remain, take the row is caught;
  5. the watcher: a coordinator's recorded review to prepare move on a sent-back research ticket agrees; the same move on a code ticket disagrees; and a normal `start -> select -> prepare` replays as agree when the compiled digest equals the live one.
- Run the real skills launch form for this row once in a scratch repo (never this repo or any tracked repo), with the command and output in the report.
- No child sessions except scratch Herdr terminals where a check needs a real one (`hc run --bg --label scratch=1 --label ticket=fm-0v5.24 ...`, killed and removed after). No `Process.sleep` in tests.


## Decisions already made
- The blueprint is the source: take the row exactly as skills merged it. Never edit generated files by hand; regenerate. Change no other row.
- The owner's Send back is read from docket's own review record for that ticket, the same source `research_accept/4` uses; the runner never infers it from text. Unknown or unreadable means the row is not taken.
- The launch is at most once from the runner: record the attempt before the script runs; an attempt with an unknown outcome becomes a hold through the existing hold row, not a retry.
- If skills' real scripts cannot run this row as written, table it, keep the effect refusing by name, and report the gap as skills work. Do not invent a contract.
- Pin the newest skills main whose runner rows you can table completely, as one commit; `factory.pin` stays the single line it is. If skills main has rows beyond this one when you start, table them, leave their effects refusing by name, and list them.
- In the report only, not as a code change: say whether `mix foreman.factory.generate --check` could also warn when the live table differs from the pin, since it passed today while the live digest differed.


## Scope and boundaries
- Allowed: `factory.pin`; the generated `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md` (generator only); `lib/foreman/build_guards.ex`; `lib/foreman/runner/drive.ex`, `records.ex`, `repo_facts.ex`, `commands.ex`, `build.ex` and `repo.ex` only as far as this one row needs; `lib/foreman/runner/replay.ex`; `model/`, `lib/foreman/build_model.ex`; their tests and fixtures; `README.md` where it describes research builds.
- Off limits: the generator and `lib/foreman/fsm*`; `lib/foreman/runner/hold.ex`, `design.ex`, `question.ex`; every other row's handling; `lib/foreman/tally.ex`; `tickets/`; `docket.toml`; the skills, docket and dotfiles repos (read-only); any push; any real `launch.py` or `closeout.py` call with effects outside a scratch repo; any `gh` call; any docket write; starting a watcher or runner against any tracked repo.


## Browser checks
None


## Design
None: nothing a user sees changes.


## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` set as the README says).
- The report quotes the new pin line, shows the compiled digest equal to the SHA-256 of the live `factory/factory.yaml` in the skills checkout, quotes the regenerated row, and shows that no other state/event choice changed.
- Each of the five seams has a test seen red first (or a mutation that turns it red); the report names each with its red message.
- The report states exactly which docket and loop-record output the send-back and retired facts are read from, with real samples, and what counts as unknown.
- The parallel suite and the serial suite pass on the final tip. No file under `tickets/` changed. The report ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.24 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/foreman-worktrees/fm-0v5.24-pin-send-back. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
