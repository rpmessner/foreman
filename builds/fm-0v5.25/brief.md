# Brief: fm-0v5.25

## This build
- Ticket: fm-0v5.25
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/foreman-worktrees/fm-0v5.25-stale-watch on fix/fm-0v5.25-stale-watch
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.25-stale-watch
- Base: 8a96f07df96007d16575ec84e3da0d981afe2101
- Report: ~/dev/utils/foreman/builds/fm-0v5.25/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
A watcher whose compiled table digest differs from the live skills `factory/factory.yaml` says so once and records each watched stage change as not comparable: no agree, no disagree, no bug filed in the watched repo. The tally ignores those lines for the bar and the streak and shows their count. `mix foreman.factory.generate --check` warns when the live table differs from the pin. With matching digests nothing changes: real disagreements are still recorded and filed.


## Read first
- Ticket `fm-0v5.25` (`docket show fm-0v5.25` in the main checkout) and the follow-up section of `builds/fm-0v5.24/report.md`.
- What went wrong, read-only in `~/dev/utils/skills`: `builds/sk-q7r/loop.md` (three `- Runner:` watch lines from 2026-12-23; the first two disagree only because of `compiled digest currently matches false`) and the closed tickets `sk-7r6`, `sk-s68` (`docket show`).
- This repo at main: `README.md` (section "Watch builds and check Phase W"), `AGENTS.md`, `lib/foreman/runner/digest.ex`, `lib/foreman/runner/replay.ex` (where `digest_matches` enters the replayed data and the facts list), `lib/foreman/runner/repo.ex` (the watch path, how a disagreement files a bug), `lib/foreman/tally.ex`, `lib/mix/tasks/foreman.factory.generate.ex`, `lib/foreman/factory_generator.ex`, `lib/foreman/factory_snapshot.ex`, and their tests.
- How the watch line is written and read: `loop_record.py runner` in `~/dev/utils/skills/skills/dispatch/scripts` (read-only). Probe, don't guess (house rule 9): run the real `loop_record.py runner` in a scratch repo to learn which fields and values it accepts for a watch line before choosing how to mark one not comparable.
- `~/dev/AGENTS.md` (Elixir house rules).


## Tickets
fm-0v5.25

## Skills
- `tdd`, red first:
  1. watcher in a scratch repo with a live table that differs from the compiled digest: a normal `start -> select -> prepare` writes not-comparable watch lines, files no bug, and prints the notice exactly once across several polls and builds;
  2. same moves with matching digests agree (existing behaviour, keep the fm-0v5.24 test green);
  3. a real disagreement with matching digests still writes a disagree line and files a bug;
  4. tally: not-comparable lines do not count toward the 10, do not reset or extend the last-5 streak, a build with any not-comparable line is not "followed from select to end", and the report prints their count on its own line;
  5. generator check: with a scratch skills checkout whose live `factory/factory.yaml` differs from the pinned blob, `--check` still exits 0 for a correct pinned generation and prints a warning naming both digests; with equal digests no warning.
- No child sessions except scratch Herdr terminals where a check needs a real one (`hc run --bg --label scratch=1 --label ticket=fm-0v5.25 ...`, killed and removed after). No `Process.sleep` in tests.


## Decisions already made
- Only a digest mismatch can make a line not comparable. No other missing fact may use this path.
- Drive mode is unchanged: no new builds while the digest differs.
- If the real `loop_record.py runner` cannot record a not-comparable line (for example it requires a boolean `agree`), do not bend the format: write no watch line for that change, print the notice, and make the tally treat the build as not fully followed; report the gap as skills work with the exact refusal.
- The digest latch today prints its notice once per runner start; keep one notice per start, and make it name both digests.
- The generator warning is a warning only; the pinned-commit check keeps its meaning and exit code.
- Do not start a runner or watcher against any tracked repo. Scratch repos only.


## Scope and boundaries
- Allowed: `lib/foreman/runner/replay.ex`, `repo.ex`, `digest.ex`, `lines.ex` only as far as the watch path needs; `lib/foreman/tally.ex`; `lib/mix/tasks/foreman.factory.generate.ex`, `lib/foreman/factory_snapshot.ex` for the warning; their tests and fixtures; `README.md` (the Phase W section and the generator section).
- Off limits: `factory.pin` and the generated `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md`; `lib/foreman/build_guards.ex`; `lib/foreman/runner/drive.ex`, `hold.ex`, `design.ex`, `question.ex`, `records.ex` beyond reading; `model/`; `tickets/`; `docket.toml`; the skills, docket and dotfiles repos (read-only); any push; any `gh` call; any docket write outside a scratch repo.


## Browser checks
None


## Design
None: nothing a user sees changes.


## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` set as the README says).
- Each of the five seams has a test seen red first; the report names each with its red message.
- The report shows, from a scratch run of the built release with a deliberately different live table, the notice line, the watch lines written (or not), that no bug ticket was created, and the tally output.
- The report states exactly what `loop_record.py runner` accepted, with the real command and output.
- The parallel suite and the serial suite pass on the final tip. No file under `tickets/` changed. The report ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.25 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/foreman-worktrees/fm-0v5.25-stale-watch. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
