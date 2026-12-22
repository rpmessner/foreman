# Brief: fm-0v5.9

## This build
- Ticket: fm-0v5.9
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/fm-0v5.9-holds on feat/fm-0v5.9-holds
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.9-holds
- Base: 932d5e4827acf0b8ea86d41c6b7658d2fce43ddd
- Report: ~/dev/utils/foreman/builds/fm-0v5.9/report-r2.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
In a driving repo, anything the runner has no rule for holds that one build and nothing else: the hold is logged, shown in docket, and a fresh recovery agent starts with the build's record. Recovery resumes the build only at the state it was interrupted in, or hands it to the owner. Owner holds, abandon, release and the owner's pending instructions (stop, resume and the rest) are handled as the table says. A held build takes no step except recovery, release or abandon. Shown in a scratch repo against stub scripts; no real repo is driven.


## This round
Review of `c0b8822` is in `builds/fm-0v5.9/review.md` in the main checkout: no Important code finding. The branch is sent back because it conflicts with the base. Main is now `135fe1d` and `git merge-tree` reports conflicts in `lib/foreman/runner/build.ex`, `lib/foreman/runner/drive.ex` and `lib/foreman/runner/records.ex` against fm-0v5.8 part 1 (question intake).

Do this:
1. Merge the local `main` branch into `feat/fm-0v5.9-holds` (`git merge main` in your worktree; the ref is already local, so no fetch and no network). Do not rebase.
2. Resolve so that both behaviours hold:
   - keep `Build.observe/4` with its optional question argument, the question admission and its `QUESTION ignored` refusals, and `Records` rebuilding `asked` with its `return_to`;
   - keep your held and pending-instruction vetoes ahead of them: a held build admits no question (it prints the ignored line with a reason), and a stop or ordinary instruction still wins over a question;
   - a hold that interrupts `asked` records the question's own underlying `return_to` (designing, building or correcting), since the recovery row cannot resume to `asked`; say in the report what the recovery agent is told about the unanswered question;
   - the pin is now skills `7257323`: row 29's effects are `approved` only and `Drive` no longer has a `regate` handler. Keep main's side there.
3. Tests, red first where behaviour is new: a question to a held build is ignored with a reason and starts no answerer; a fault while `asked` holds with the underlying `return_to` and a resume returns there; a stop instruction arriving with a question in the same read wins. Keep every existing test from both sides green.
4. Fold in the review's Minor notes only where they fall out of the merge (one cause-to-event map instead of two is welcome); leave the rest.
5. Both parallel suites and the serial suite, the scratch release smoke once more on the merged tree, then `mix precommit` recorded through `closeout.py gate`, and the round 2 report at the path in the brief. Keep the round 1 sections on script contracts, unavailable effects and "Not verified" current so the report stands alone.

Unchanged from round 1: `retire --keep`, an owner resume after a stop, owner-authorised abandon and the window before `approved` writes its receipt stay failing closed; skills has them as sk-xr6.46 and sk-xr6.48.

## Read first
- `~/dev/utils/skills/docs/specs/factory-runner.md`: decisions 2, 6, 7, 9, 10, 17 (the `recovery` line), 18, 20 rows 33-39 with their notes, 22 (hold and recovery records, the causes), 23, 25 (owner instructions), 32; acceptance check 18; "Ask-first boundaries"; "Non-negotiables". Breakdown: `factory-runner.tickets.md` item 13. Pack: `factory-runner.design.md`, State and the hold and recovery flows.
- Tickets `fm-0v5.9`, `fm-0v5.14` (closed: recovery resumes only at the interrupted state, owner answer `fm-q-b0f991ac71a0aa4f`) and epic `fm-0v5` (`docket show <id>` in the main checkout).
- This repo: `README.md`, `AGENTS.md`, `docs/probes.md`, `docs/machines/build_machine.md`, `lib/foreman/build_machine.ex` (generated), `lib/foreman/build_guards.ex`, all of `lib/foreman/runner/` (fm-0v5.7 merged as `932d5e4`: `drive.ex`, `integration.ex`, `agent_result.ex`, `packet.ex`, `records.ex`, `build.ex`, `repo.ex`, `commands.ex`, `effects.ex` and its `Unavailable` effects), `lib/foreman/command.ex`, `test/fixtures/runner/dispatch.py` and `test/foreman/runner_test.exs`.
- `builds/fm-0v5.7/report.md` and `report-r2.md` in the main checkout: which effects and guards are still unavailable and who owns them, the stops left for this ticket ("Interruptions and remaining scope"), and the script shapes already relied on.
- The real shapes, read-only (house rule 9: probe, don't guess), in `~/dev/utils/skills`: `factory/workers/recovery/worker.md`, `loop_record.py event --help` (hold and recovery events and their fields), `go-state.py` output for `pending_instructions`, `instruct.py --help` (`stop`, `outcome`), `launch.py fallback --help`, `closeout.py retire --help` (`--keep`), the help text of docket's hold and release commands and the JSON of its hold list, and `skills/dispatch/recovery.md` and `go-queue.md` for what a coordinator does today.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.9

## Skills
- `tdd`, red first, highest seam first: the runner against the fake dispatch folder in a scratch repo with scratch records under a temp directory per test. Seams:
  1. row 34, one test per cause (`missing-rule` from a fact with no row such as a pull request closed without merge, `timeout`, `result-unknown`, `agent-failed`, `launch-failed`, `install-failed`, `usage-limit`): the build moves to `held`, the hold event is logged with the fields of decision 22 including the interrupted state, docket holds the ticket, and exactly one recovery agent starts with the build's record in its packet;
  2. held means held: with a build in `held`, every other observed fact (a report, an Approve, a Go read, an answered question) causes no step and does not run the hold effects a second time (an open finding from fm-0v5.7's review: under spec row 35 an unexpected fact while held ran them again);
  3. recovery resume: a recovery result naming the interrupted state releases the docket hold, logs the recovery and continues from that state on a table edge; a result naming any other state is refused and the build stays held; `recovery_owner` leaves it held and waiting;
  4. owner hold, release and answer: an owner hold stops the build with cause `owner` and starts no recovery agent; an owner release or answer returns it to the recorded state and logs the recovery;
  5. abandon (row 33): from any state, logs the end and retires with keep; nothing further runs for that build;
  6. owner instructions: each `pending_instructions` entry is handled before other work for that ticket; a stop holds the build and records the outcome; the outcome calls match what `instruct.py` accepts; an instruction is never acted on twice across a restart;
  7. the stops fm-0v5.7 left: an interrupted `approved` or `run_guarded_merge`, and an unclassified `publish`, now hold with `result-unknown` through the real hold effects, and recovery from them repeats no may-act call;
  8. restart while held: the runner rebuilds `held` and its interrupted state from the records, starts no second recovery agent and repeats no hold or release;
  9. one build held leaves another build in the same repo running.
- Every agent wait and command has a timeout. No `Process.sleep` in tests; injected clock, `start_supervised!`, monitors and messages.
- You may start scratch Herdr terminals only where a check needs a real one: `hc run --bg --label scratch=1 --label ticket=fm-0v5.9 ...`, killed and removed after. No real agent starts and no other child sessions.


## Decisions already made
- Effects are the dispatch scripts and `docket`, run through `Foreman.Command.run/2`, each declared read-only or may-act with a timeout (spec decision 7). Nothing a script already does is reimplemented in Elixir. If a row needs a step no script has, stop and report it as skills work; do not write it here.
- Agents are started only with `launch.py worker <worker> <ticket> [--round N] --packet <file>` as children of the runner terminal; the runner never builds an agent argv itself. The packet is a file of references and verbatim evidence rebuilt from records, never a transcript and never stored as state. A result is read only after Herdr reports the turn ended, never from screen text.
- The table is the only source of the next step. Do not change rows, states, events or their order; do not edit `factory.pin`. Missing guards and effects for these rows are implemented in the hand-written modules the generated table calls.
- The runner takes no owner gate: it never sets Go, never approves, never answers for the owner. It keeps no database and no state file.
- An uncertain may-act result stops the build; it is never replayed (as fm-0v5.7 built it).
- Recovery resumes only at the interrupted state (owner, `fm-q-b0f991ac71a0aa4f`; the guard is `return_to_only` in the generated table). Do not widen it.
- Replace `Runner.Effects.Unavailable` only for `log_hold`, `docket_hold`, `start_recovery`, `docket_release`, `log_recovery`, `wait`, `log_end`, `retire_keep` and what rows 33-39 and the instructions need. Every other unavailable effect still refuses, loudly.
- The fallback policy stays in `launch.py fallback`; the recovery agent may run it, the runner does not choose models.
- The runner files no owner step or question for a hold beyond what the table's effects name; if a row needs an owner ask no script provides, stop and report it.


## Scope and boundaries
- Allowed: `lib/foreman/runner/`, `lib/foreman/build_guards.ex` (additive), `config/`, `test/`, `README.md` and `AGENTS.md` for what a reader now needs, `docs/` for a short note if a probe finds a new fact.
- Never against real things: no real repo is driven or set to drive; no real `launch.py`, `closeout.py`, `sync-main.py`, `loop_record.py` or `instruct.py` call with effects outside a scratch repo; no `gh` call, pull request, push or merge; no real docket write of any kind (holds, releases, questions, steps, tickets, parking, owner commands); no scratch repo added to the owner's docket config; no build text sent to a third-party service. Read-only calls to learn shapes are fine.
- Off limits: `lib/foreman/fsm.ex`, `lib/foreman/fsm/`, the generator, `factory.pin`, the rows of the table, `model/` and `lib/foreman/build_model.ex`, `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only), `~/.config/foreman`, the `legacy` branch.
- Also off limits: build questions (fm-0v5.8), design and try-it (fm-0v5.10), build naming (fm-0v5.17), `lib/foreman/tally.ex`, the watcher (`watch.ex`, `replay.ex`, `disagreement.ex`).
- Sibling builds that may run at the same time, all from main at or after `932d5e4`: fm-0v5.8 (build questions: rows 14-16, running now as `fm-0v5.8-answerer`), fm-0v5.10 (design and try-it: rows 4-12, 17, 22, 23), fm-0v5.17 (build name in `drive.ex`), fm-0v5.16 (`replay.ex`) and fm-0v5.15 (`tally.ex`). Keep your edits to shared files (`drive.ex`, `effects.ex`, `build_guards.ex`, `packet.ex`, `test/fixtures/runner/dispatch.py`, `runner_test.exs`) additive and local to your rows so the branches merge cleanly; publish merges main for you. If you notice a problem in a sibling's area, report it; do not fix it.


## Browser checks
None


## Design
None: nothing a user sees changes

## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` pointing at the skills checkout and `HOUSE_GUARD_CHECK_FILE` at its `pi/house-guard/check-file.py`, as the README says), and the suite passes twice in a row and once with `--max-cases 1`.
- Each of the nine seams has a test that was seen red first; the report names each test and its red message and maps acceptance check 18 to them, saying plainly which part can only be shown on a real build later (docket's window showing a real hold).
- The built release, in a scratch Herdr terminal against a scratch driving repo with the stub scripts, runs one build whose pull request is closed without merge: it holds with `missing-rule`, a recovery start is logged, and a resume continues it to end. The report quotes the terminal lines and the stub call log, and the terminal is killed and removed.
- The rows of the generated table and `factory.pin` are unchanged, and no file under `tickets/` changed.
- The report lists every effect and guard still unavailable with its owning ticket, every script or docket shape relied on, and anything a script lacked. It ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.9 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-0v5.9-holds. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
