# Brief: fm-0v5.22

## This build
- Ticket: fm-0v5.22
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/foreman-worktrees/fm-0v5.22-replay-resume-done on fix/fm-0v5.22-replay-resume-done
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.22-replay-resume-done
- Base: b0f099e12f428228e7997a989570a216c4d4dee1
- Report: ~/dev/utils/foreman/builds/fm-0v5.22/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
When the runner restarts and finds an owner resume already recorded `done` while this build's own stop hold is still active (the crash gap fm-0v5.20 fails closed on), it reruns the same `instruct.py outcome <ticket> <id> done` exactly once, verifies the hold is gone, and continues to the interrupted state. If the hold is still there after the rerun, or the facts do not match this build's stop, it stays held with one diagnostic as today.


## Read first
- Ticket `fm-0v5.22` (`docket show fm-0v5.22` in the main checkout).
- `builds/fm-0v5.20/report.md`: "Real script probes" and "Not verified" (the gap and today's safe wait).
- In `~/dev/utils/skills`, read-only: `builds/sk-xr6.76/report.md` and `report-r2.md` (replay of a completed resume now finishes the stop-hold release and writes no second note; prose resumes too; `release_resumed` still refuses if any stop still binds), and `skills/dispatch/scripts/instruct.py` with `test_instruct.py` for the exact behaviour. Probe the real script in a scratch repo before relying on it (house rule 9).
- This repo at main: `lib/foreman/runner/hold.ex` (lines around `matching_completed_resume?`, `run({:instruct_resume, _}, …)`, `current_resume`, `resume_candidates`), `lib/foreman/build_guards.ex` (`matching_owner_stop`, `matching_completed_resume?`), `lib/foreman/runner/repo_facts.ex` (`instruction_notes/1`), the stop and resume tests in `test/foreman/runner_test.exs`, and the README paragraph on stop and resume.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.22

## Skills
- `tdd`, red first, in a scratch repo against stub scripts:
  1. restart with the resume recorded `done` and the matching stop hold still active: exactly one `instruct.py outcome … done` call, then the build continues to the interrupted state;
  2. the hold is still active after the rerun: the build stays held with one diagnostic and makes no further call, including across another restart and further polls;
  3. the `done` belongs to another stop, round or terminal, a newer stop exists, or the docket hold waits on something else: no call at all (every refusal case from fm-0v5.20's guard tests stays a refusal).
- The real `instruct.py` runs once in a scratch repo (never this repo or any tracked repo) with the release made to fail once, showing the rerun clears the hold and adds no note; command and output in the report.
- No child sessions except scratch Herdr terminals where a check needs one (`hc run --bg --label scratch=1 --label ticket=fm-0v5.22 ...`, killed and removed after). No `Process.sleep` in tests.


## Decisions already made
- The table and the pin do not change. This is the existing resume path finishing its own interrupted effect, not a new row. If you find it cannot be done without a new row or event, stop and report that as skills work.
- The rerun is allowed only on the same facts that allowed the original resume (`matching_completed_resume?` and the stop hold `waits_on instruction:<stop id>` for this ticket, terminal and round). At most one rerun per runner start per resume; how "already retried" is remembered must survive polls and be stated in the report. A second failure is the existing wait, never a loop.
- The runner still never calls `docket release` or edits notes itself.
- Keep the first-time resume path and the row 8/11 adapters exactly as they behave now.


## Scope and boundaries
- Allowed: `lib/foreman/runner/hold.ex`; `lib/foreman/build_guards.ex` and `lib/foreman/runner/repo_facts.ex` only as far as this needs; `test/foreman/runner_test.exs` and guard tests; `README.md` (the stop and resume paragraph, which today says Foreman "reports the linked hold and waits").
- Off limits: `factory.pin` and generated files; `model/`; the generator and `lib/foreman/fsm*`; `drive.ex`, `design.ex`, `question.ex`, `records.ex`, `replay.ex`, `repo.ex`; `lib/foreman/tally.ex`; `tickets/`; `docket.toml`; the skills, docket and dotfiles repos (read-only); any push; any `gh` call; any docket write outside a scratch repo.
- Other foreman work is queued and edits the question, relay and design code; keep this change inside the resume path.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` set as the README says).
- Each of the three seams has a test seen red first; the report names each with its red message.
- The report shows the real-script scratch run and states which skills commit it ran against.
- Both parallel suites and the serial suite pass on the final tip. No file under `tickets/` changed. The report ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.22 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/foreman-worktrees/fm-0v5.22-replay-resume-done. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
