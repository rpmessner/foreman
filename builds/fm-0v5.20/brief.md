# Brief: fm-0v5.20

## This build
- Ticket: fm-0v5.20
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/foreman-worktrees/fm-0v5.20-pin-owner-resume on chore/fm-0v5.20-pin-owner-resume
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.20-pin-owner-resume
- Base: 8c522bd644bd52d86e06daa6ba18a3c4675752a9
- Report: ~/dev/utils/foreman/builds/fm-0v5.20/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The runner's compiled table matches the live skills blueprint again, and the owner's resume and abandon work from the table: a build the owner stopped continues from where it stopped when a resume instruction arrives; an abandoned build logs its end and is retired with no further ask; the owner hold's log and stop call are effects the table lists, not adapter code; a recovery agent's address is linked to its hold; a recovery result that hands the decision to the owner names the docket question or step it waits on. Every other new row in the blueprint is in the table and the model, with its effects failing closed until its own build.


## Read first
- Ticket `fm-0v5.20` with both coordinator notes (`docket show fm-0v5.20` in the main checkout).
- In `~/dev/utils/skills`, read-only: `git log --oneline 07ac1ce..main -- factory/factory.yaml` and `git diff 07ac1ce..main -- factory/ skills/dispatch/scripts/validate_result.py`; the reports with the exact commands and before/after rows: `builds/sk-xr6.46/report.md` (abandon retirement, `hold-recovery` event), `builds/sk-xr6.48/report.md` (resume instruction, rows 36 and 40), `builds/sk-xr6.59/report.md` (recovery owner result needs `waits_on`), `builds/sk-xr6.54/report.md` (approval attempt marker), and for the rows you only table: `builds/sk-xr6.47`, `.50`, `.51`, `.52`, `.53`, `.57`, `.64`, `sk-zss.6`. Read `docs/specs/factory-runner.md` decisions 20, 22 and 25 as they stand now. Probe the scripts, don't guess (house rule 9): `instruct.py --help`, `closeout.py retire --help`, `loop_record.py event --help`, `validate_result.py recovery` on a sample, each in a scratch repo.
- This repo at main: `README.md`, `AGENTS.md`, `factory.pin`, the generated `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md`, `lib/foreman/build_guards.ex`, `lib/foreman/runner/hold.ex`, `build.ex`, `records.ex`, `drive.ex`, `repo_facts.ex`, `replay.ex`, `model/Runner.tla`, `lib/foreman/build_model.ex`, and the earlier pin bumps for the pattern: `builds/fm-0v5.19/report.md`, `builds/fm-0v5.18/report.md`. `builds/fm-0v5.9/report-r3.md` lists what the hold code leaves failing closed and why.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.20

## Skills
- `tdd`, red first:
  1. the generator check: red against the old pin with the live blueprint, green after the new pin line and `mix foreman.factory.generate`; the snapshot mutation fixtures updated for the new shape without weakening what they assert;
  2. the model: TLC holds every rule on the regenerated table including the new states and rows; `owner_resume` returns only to the recorded state; a mutant that resumes without a matching stop is caught;
  3. guard `matching_owner_stop` as a pure function of recorded facts: true only when the current hold is this build's completed stop and the resume instruction follows it; anything missing or unverifiable is false;
  4. the runner in a scratch repo against stub scripts: stop then resume returns the build to the interrupted state once, with the hold verified clear before it advances, and across a restart at each step; a resume with no matching stop moves nothing; any other instruction to a stopped build stays pending; row 36's effects run from the table (hold event, and the stop call only for a stop instruction) with the same observable calls as today;
  5. abandon: logs end and runs the retire form exactly once, including across a restart after end is logged but before retirement; still refused without the owner's recorded abandonment;
  6. the `hold-recovery` event links the recovery agent's address to its hold after launch, once, and a restart reads it back;
  7. a recovery result with outcome owner is accepted only with a valid `waits_on`, and the runner's wait is tied to that question or step;
  8. every new effect you do not implement returns a named unavailable refusal that becomes a recorded hold, with a test per effect name.
- The real scripts for the three new forms run once each in a scratch repo (never this repo or any tracked repo), with the commands and output in the report.
- No child sessions except scratch Herdr terminals where a check needs a real one (`hc run --bg --label scratch=1 --label ticket=fm-0v5.20 ...`, killed and removed after). No `Process.sleep` in tests.


## Decisions already made
- The blueprint is the source. Pin the newest skills main whose rows this build can table completely, as one commit; `factory.pin` stays the single line it is. Never edit generated files by hand. If a row cannot be tabled without changing the generator, stop and report it.
- Implemented here: rows 34 (abandon retirement), 36 (owner hold effects), 40 (owner resume), the `hold-recovery` link, and the `waits_on` requirement on a recovery owner result (rows 38-39). If the pinned commit includes the approval attempt marker (sk-xr6.54), table it and use it only if it falls out of the hold code simply; otherwise leave it failing closed and say so.
- Tabled but not implemented here, failing closed: relay records and `relay_answer` (fm-0v5.8); row 7 in three steps with its two new states, row 8, row 11's `prepare --from`, row 22's writer start (fm-0v5.10's follow-up); the `writing_pr` to review row (sk-zss.6) unless it is a one-line use of existing code.
- The owner's word is never inferred. Resume needs the typed instruction and the matching completed stop. Abandon needs the owner's recorded abandonment; skills has not shipped a typed record for it yet (sk-xr6.65), so where the table's guard cannot be verified from a typed fact the build stays held.
- The adapter code in `Hold.owner/2` that does row 36's work today is replaced by the table's effects, not kept beside them.
- New states need a stage in the state-to-stage map and a place in `Records` reconstruction only as far as the blueprint and loop record define them; a state the record cannot yet distinguish rebuilds as a hold, not a guess.


## Scope and boundaries
- Allowed: `factory.pin`; the generated `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md` (generator only); `lib/foreman/build_guards.ex`; `lib/foreman/runner/hold.ex`, `build.ex`, `records.ex`, `drive.ex`, `repo_facts.ex`, `commands.ex`, `lines.ex`, `effects.ex`, `replay.ex` as far as the rows above need; `model/`, `lib/foreman/build_model.ex`; their tests and fixtures; `README.md` where it describes holds, stop and resume.
- Off limits: the generator and `lib/foreman/fsm*`; `lib/foreman/runner/design.ex` and `question.ex` beyond what compiling against the new table forces; `lib/foreman/tally.ex`; `tickets/`; `docket.toml`; the skills, docket and dotfiles repos (read-only); any push; any real `launch.py`, `closeout.py`, `instruct.py` or docket write outside a scratch repo; any `gh` call.
- fm-0v5.10 (design and try-it) may merge while you work; it edits `drive.ex`, `records.ex`, `design.ex` and the runner tests. If local `main` moves, finish your current step, merge local `main` once before the final suites, and say so. Report problems in its area; do not fix them.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` set as the README says): the generator check is clean against the new pin and TLC holds every rule.
- The report quotes the new pin line, shows the compiled digest equal to the SHA-256 of `factory/factory.yaml` at the pinned commit, lists every row that changed with its number, and for each new effect says implemented or failing closed and which ticket owns it.
- Each of the eight seams has a test seen red first (or a mutation that turns it red); the report names each with its red message.
- The built release in a scratch repo shows stop, resume and continue to end, and a separate run shows abandon, end and retirement; the stub call log for each is in the report.
- Both parallel suites and the serial suite pass on the final tip. No file under `tickets/` changed. The report ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.20 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/foreman-worktrees/fm-0v5.20-pin-owner-resume. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
