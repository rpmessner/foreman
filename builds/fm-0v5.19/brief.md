# Brief: fm-0v5.19

## This build
- Ticket: fm-0v5.19
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/fm-0v5.19-pin-skip-review on chore/fm-0v5.19-pin-skip-review
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.19-pin-skip-review
- Base: 135fe1d14ac00203df4a64b4695c33d0b7bba799
- Report: ~/dev/utils/foreman/builds/fm-0v5.19/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The runner's compiled table matches the live skills blueprint again, including the new exit from the build stage: a build's report goes to review as before when review is required, routing is unknown or the change is visible, and goes straight to the PR writer when docket's review routing says no review is needed for a non-visible build. The pin, the generated table and its document, the guards, the drive code, the model and the watcher's replay all agree, and the compiled digest equals the digest of the live blueprint.


## Read first
- Ticket `fm-0v5.19` (`docket show fm-0v5.19` in the main checkout) and the previous pin bumps `fm-0v5.14` and `fm-0v5.18` (their briefs and reports under `builds/`, `git show 90ea8f5` and `git show 15a7221` for what each touched).
- In `~/dev/utils/skills`, read-only: `git diff 7257323..07ac1ce -- factory/factory.yaml` (commit `f5fa016`, sk-zss.4), the two `building --reported-->` rows under `x-runner` and their guards `review_required_or_visible` and `review_not_required_and_non_visible`; the build stage's two `to` edges and their `when` text; `builds/sk-zss.4/` for its report; `docs/specs/factory-runner.md` decision 20 if it was reworded. Probe, don't guess (house rule 9): find how docket reports review routing for a ticket (`needs_review`) with `docket --skill`, `docket ready --help`, `docket show --help` and the scripts that read it in `skills/dispatch/scripts` (grep `needs_review`), and what "unknown" looks like.
- This repo: `README.md` and `AGENTS.md` (how the pin, the generator and the checks fit together), `factory.pin`, `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md` (generated), `lib/foreman/build_guards.ex`, `lib/foreman/runner/build.ex`, `drive.ex`, `records.ex`, `repo_facts.ex` (where a report becomes an event and where docket facts are read), `lib/foreman/runner/replay.ex`, `model/Runner.tla`, `lib/foreman/build_model.ex` and the model tests.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.19

## Skills
- `tdd`, red first:
  1. the generator check: red against the old pin with the live blueprint, green after the new pin line and `mix foreman.factory.generate`;
  2. the guards as pure functions of the facts: review required, routing unknown, or a visible change all take the review row; only a known "no review needed" on a non-visible build takes the skip row; the two guards are never both true and never both false;
  3. the runner in a scratch repo against stub scripts: a non-visible build whose routing says no review goes from `building` to the PR writer with no reviewer start and no review log; each of the three review cases still logs review and starts the reviewer; a docket read that fails or returns an unexpected shape counts as unknown;
  4. the model: TLC holds every rule on the regenerated table; add the skip row to the model as the blueprint states it, and a mutant that lets a visible build skip review is caught;
  5. the watcher: a coordinator's recorded move from build straight to publish replays as an agreement when the recorded facts allow it, marked inferred where the routing cannot be recovered from the record, and a skip the record cannot justify is still a disagreement.
- No child sessions except scratch Herdr terminals where a check needs a real one (`hc run --bg --label scratch=1 --label ticket=fm-0v5.19 ...`, killed and removed after). No `Process.sleep` in tests.


## Decisions already made
- The blueprint is the source: take the rows exactly as skills merged them. Do not edit generated files by hand; regenerate. Do not change any other row.
- Unknown routing means review. Nothing in this build may make a skip more likely than the blueprint's guard text allows.
- The fact comes from docket's own review routing, read through the command runner as a read-only call. The runner does not decide whether a build needs review and does not reimplement docket's rule. If docket or the scripts expose no readable routing fact, stop and report it as skills or docket work; do not invent one.
- `factory.pin` is the single line it is today, replaced with the pinned skills commit and the SHA-256 of its `factory/factory.yaml`.
- Pin `07ac1ce` if its runner rows can be fully implemented. If skills main has moved further when you start, still pin `07ac1ce` and report what the newer commits change.


## Scope and boundaries
- Allowed: `factory.pin`, the generated `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md` (by the generator only), `lib/foreman/build_guards.ex`, `lib/foreman/runner/build.ex`, `drive.ex`, `records.ex`, `repo_facts.ex`, `commands.ex` and `replay.ex` only as far as the two rows need, `model/`, `lib/foreman/build_model.ex`, their tests and fixtures, `README.md` where it describes the build stage's exit.
- Off limits: the generator and `lib/foreman/fsm*`, every other row's handling, `lib/foreman/tally.ex`, `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only), any push, any real `launch.py` or `closeout.py` call with effects, any `gh` call, any docket write.
- Sibling builds that may run at the same time, from main at or after `135fe1d`: fm-0v5.9 (holds and recovery, running as `fm-0v5.9-holds`; it edits `build.ex`, `drive.ex`, `records.ex`, `repo.ex`, `repo_facts.ex` and adds `hold.ex`), fm-0v5.10 (design and try-it, running as `fm-0v5.10-design-tryit`; it implements the visible and picked guards and edits `build.ex` and `drive.ex`), fm-0v5.17 (build name in `drive.ex`) and fm-0v5.15 (`tally.ex`). Whether a change is visible is fm-0v5.10's fact: use the existing visible guard input as it is on main and do not rework it. Keep your edits small and local to the two rows so the branches merge cleanly; publish merges main for you. If you notice a problem in a sibling's area, report it; do not fix it.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` pointing at the skills checkout and `HOUSE_GUARD_CHECK_FILE` at its `pi/house-guard/check-file.py`, as the README says): the generator check is clean against the new pin and TLC holds every rule.
- The report quotes the new pin line, shows the compiled digest equal to the SHA-256 of `factory/factory.yaml` at the pinned commit, quotes the two regenerated rows, and shows the diff of the generated files so it is clear no other row changed.
- Each of the five seams has a test that was seen red first (or, for a pinned case, a mutation that turns it red); the report names each with its red message.
- The report states exactly which docket or script output the routing fact is read from, with a real sample, and what counts as unknown.
- No file under `tickets/` changed. The report ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.19 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-0v5.19-pin-skip-review. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
