# Brief: fm-0v5.10

## This build
- Ticket: fm-0v5.10
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/fm-0v5.10-design-tryit on feat/fm-0v5.10-design-tryit
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.10-design-tryit
- Base: 932d5e4827acf0b8ea86d41c6b7658d2fce43ddd
- Report: ~/dev/utils/foreman/builds/fm-0v5.10/report-r4.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
In a driving repo, a build that changes something a user sees is designed and picked before it is built, and tried at the current head before it is published. The runner runs the design round, starts the presenter to put the mockup images in front of the owner, has the mockups reviewed, has the writer file the pictured design question, waits for the owner's pick, then briefs and launches the real build. After review passes, the presenter sets up the try-it preview and recording at the current head, and only then does the build go on to its pull request. Shown in a scratch repo against stub scripts; no real repo is driven, nothing is pushed and no real design question is filed.


## This round
Round 3 passed review (`builds/fm-0v5.10/review.md`). This is the last merge before publishing. Main is now `8d79ab5`: fm-0v5.9 (holds, recovery, owner instructions; new `lib/foreman/runner/hold.ex`) has merged, and your branch conflicts with it in `lib/foreman/runner/drive.ex`, `lib/foreman/runner/records.ex` and `test/foreman/runner_test.exs`.

Do this:
1. `git merge main` in your worktree (the ref is local; no fetch, no rebase). Merge whatever local `main` is and name the commit in the report.
2. Keep both sides:
   - from main: the hold interpreter in `Build` (a fault or missing rule steps the table's hold row: hold event, docket hold, one recovery start), `Hold`, recovery resume to the recorded `return_to` only, owner hold and stop, instruction priority and deferral, a held build taking no step and ignoring questions, `Records` deriving the internal state first and applying the durable recovery record after, the `usage-limit` observation;
   - from your branch: everything rounds 1 to 3 delivered, including visibility from a verified `docket show`.
   - where they meet, state each in the report: (a) your fail-closed stops (row 7's two unavailable effects, a refused design fix round, the split relaunch refusal, row 22 with no writer) now go through main's hold interpreter, so each becomes a recorded hold with a `return_to` in your design or try-it states and one recovery start, not a local hold; check `Hold.return_to/1` and the recovery packet accept those states, and say what the recovery agent is told; (b) a held build runs none of your design or try-it observations; (c) `Records` composes in one order: stage and design substate, `internal_state/3`, question overlay, then the recovery record; (d) an owner stop or instruction arriving during a design round or try-it holds with the right `return_to`.
3. Tests, red first where behaviour is new: a hold during `designing` and one during `trying` each record their own state as `return_to`, start one recovery worker, resume there, and survive a restart; a held design build starts no presenter or reviewer. Every existing test from both sides stays green.
4. Both parallel suites and the serial suite on the final tip, both scratch release checkpoints (the row 7 stop will now show as a recorded hold with a recovery start: say so), `mix precommit` recorded through `closeout.py gate`, and the round 4 report at the path in the brief, standing alone as before.

Not in this round: the newer skills rows (row 7 in three steps, row 8, row 11 `prepare --from`, row 22's writer, owner resume). They arrive with the pin bump in fm-0v5.20 and a follow-up build.

## Read first
- `~/dev/utils/skills/docs/specs/factory-runner.md`: decisions 5, 7, 9, 10, 17 (the `presenter` and `writer` lines), 18, 20 rows 4-12, 17, 22 and 23 and rules 5 and 6, 23, 32; the acceptance checks that name design and try-it; "Ask-first boundaries"; "Non-negotiables". Breakdown: `factory-runner.tickets.md` item 14. Pack: `factory-runner.design.md`, State and the design and try-it flows.
- Ticket `fm-0v5.10` and epic `fm-0v5` (`docket show <id>` in the main checkout).
- This repo: `README.md`, `AGENTS.md`, `docs/probes.md`, `docs/machines/build_machine.md`, `lib/foreman/build_machine.ex` (generated), `lib/foreman/build_guards.ex`, all of `lib/foreman/runner/` (fm-0v5.7 merged as `932d5e4`: `drive.ex`, `integration.ex`, `agent_result.ex`, `packet.ex`, `records.ex`, `build.ex`, `repo.ex`, `commands.ex`, `effects.ex` and its `Unavailable` effects), `lib/foreman/command.ex`, `test/fixtures/runner/dispatch.py` and `test/foreman/runner_test.exs`.
- `builds/fm-0v5.7/report.md` and `report-r2.md` in the main checkout: which effects and guards are still unavailable and who owns them, and the script shapes already relied on.
- The real shapes, read-only (house rule 9: probe, don't guess), in `~/dev/utils/skills`: `factory/workers/presenter/worker.md`, `writer/worker.md`, `reviewer/worker.md` (the mockup review), `launch.py` help for `go`, `prepare`, `fill`, `start`, `round` and `design`, `closeout.py retire --help` (`--design-round`), how docket's Go queue JSON reports `needs_design` and its `why`, the JSON of a docket design question (`design_approved`, `proposal`, `approved_option`), the `[<ticket> images]` message a design build sends, and `skills/dispatch/closeout.md` steps 3 and 5 and `launch.md` (Design round, Real build) for the order a coordinator follows.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.10

## Skills
- `tdd`, red first, highest seam first: the runner against the fake dispatch folder in a scratch repo with scratch records under a temp directory per test. Seams:
  1. rule 5, the visible path to build: a ticket labelled `design` with no pick goes from `launching` to `designing`, never to `building`; an `images` message starts the presenter; the design report starts the mockup reviewer; a passing verdict retires the design round and starts the writer for the pictured question; findings send a design fix round;
  2. the pick: with the question open nothing moves; on the owner's pick the runner starts the briefer for the real build, then prepare, fill and start with the approved design (question id, proposal and approved option read from docket, never invented), and the build reaches `building`; `revise` starts a new design round;
  3. picked or specified already: a visible ticket whose design is already approved, or whose look the owner specified, goes straight to `building` (the existing `not_visible_or_picked_or_specified` guard, now with real facts behind it);
  4. rule 6, try-it before publish: a passing review of a visible build logs try-it and starts the presenter, never the PR writer; `presented` at the current head moves to writing the pull request; a presenter result for an older head does not; `try_failed` sends the build back with a round;
  5. a correction after try-it: a new head after an accepted try-it needs a new try-it before publish;
  6. agents as records: every presenter, reviewer and writer start and result is logged through `loop_record.py runner`; a restart in `designing`, `design_pick` or `trying` starts no agent twice and repeats no script call (compare the stub call log);
  7. the fresh read: mode, park and coordinator are read again before each claimed step added here.
- Every agent wait and command has a timeout. No `Process.sleep` in tests; injected clock, `start_supervised!`, monitors and messages.
- You may start scratch Herdr terminals only where a check needs a real one: `hc run --bg --label scratch=1 --label ticket=fm-0v5.10 ...`, killed and removed after. No real agent starts, no real `devserve` preview and no other child sessions.


## Decisions already made
- Effects are the dispatch scripts and `docket`, run through `Foreman.Command.run/2`, each declared read-only or may-act with a timeout (spec decision 7). Nothing a script already does is reimplemented in Elixir. If a row needs a step no script has, stop and report it as skills work; do not write it here.
- Agents are started only with `launch.py worker <worker> <ticket> [--round N] --packet <file>` as children of the runner terminal; the runner never builds an agent argv itself. The packet is a file of references and verbatim evidence rebuilt from records, never a transcript and never stored as state. A result is read only after Herdr reports the turn ended, never from screen text.
- The table is the only source of the next step. Do not change rows, states, events or their order; do not edit `factory.pin`. Missing guards and effects for these rows are implemented in the hand-written modules the generated table calls.
- The runner takes no owner gate: it never sets Go, never approves, never answers for the owner. It keeps no database and no state file.
- An uncertain may-act result stops the build; it is never replayed (as fm-0v5.7 built it).
- Replace `Runner.Effects.Unavailable` only for the effects of rows 4-12, 17, 22 and 23 (`start_presenter_for_images`, `start_mockup_reviewer`, `retire_design_round`, `start_design_question_writer`, `start_build_briefer`, `launch_design_round`, `launch_round`, `log_try_it`, `start_presenter` and the relaunch effects) and the visible and picked guards. Every other unavailable effect still refuses, loudly.
- The pick is the owner's. The runner reads it from docket and never picks, approves or re-labels a ticket to skip the design.
- Images reach the owner through the presenter and the existing scripts (the `pr-assets` branch is the scripts' business); the runner pushes nothing itself. The docket design question format is unchanged.


## Scope and boundaries
- Allowed: `lib/foreman/runner/`, `lib/foreman/build_guards.ex` (additive), `config/`, `test/`, `README.md` and `AGENTS.md` for what a reader now needs, `docs/` for a short note if a probe finds a new fact.
- Never against real things: no real repo is driven or set to drive; no real `launch.py`, `closeout.py`, `sync-main.py` or `loop_record.py` call with effects outside a scratch repo; no `gh` call, pull request, push (including `pr-assets`) or merge; no real docket write of any kind (questions, holds, releases, steps, tickets, labels, parking, owner commands); no scratch repo added to the owner's docket config; no build text or image sent to a third-party service. Read-only calls to learn shapes are fine.
- Off limits: `lib/foreman/fsm.ex`, `lib/foreman/fsm/`, the generator, `factory.pin`, the rows of the table, `model/` and `lib/foreman/build_model.ex`, `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only), `~/.config/foreman`, the `legacy` branch.
- Also off limits: build questions (fm-0v5.8), holds and recovery (fm-0v5.9: where a row here fails, use the table's existing hold row and let the build stop), build naming (fm-0v5.17), `lib/foreman/tally.ex`, the watcher (`watch.ex`, `replay.ex`, `disagreement.ex`).
- Sibling builds that may run at the same time, all from main at or after `932d5e4`: fm-0v5.8 (build questions: rows 14-16, running as `fm-0v5.8-answerer`), fm-0v5.9 (holds, recovery, owner instructions: rows 33-39, running as `fm-0v5.9-holds`), fm-0v5.17 (build name in `drive.ex`), fm-0v5.16 (`replay.ex`) and fm-0v5.15 (`tally.ex`). Keep your edits to shared files (`drive.ex`, `effects.ex`, `build_guards.ex`, `packet.ex`, `test/fixtures/runner/dispatch.py`, `runner_test.exs`) additive and local to your rows so the branches merge cleanly; publish merges main for you. If you notice a problem in a sibling's area, report it; do not fix it.


## Browser checks
None


## Design
None: nothing a user sees changes

## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` pointing at the skills checkout and `HOUSE_GUARD_CHECK_FILE` at its `pi/house-guard/check-file.py`, as the README says), and the suite passes twice in a row and once with `--max-cases 1`.
- Each of the seven seams has a test that was seen red first; the report names each test and its red message and maps rules 5 and 6 to them, saying plainly what can only be shown on a real build later (real images in front of the owner, a real preview and recording).
- The built release, in a scratch Herdr terminal against a scratch driving repo with the stub scripts, runs one visible build from select through design, pick, build, review and try-it to end; the report quotes the terminal lines and the stub call log, and the terminal is killed and removed.
- The rows of the generated table and `factory.pin` are unchanged, and no file under `tickets/` changed.
- The report lists every effect and guard still unavailable with its owning ticket, every script or docket shape relied on, and anything a script lacked. It ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.10 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-0v5.10-design-tryit. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
