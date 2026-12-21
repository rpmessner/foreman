# Brief: fm-0v5.8

## This build
- Ticket: fm-0v5.8
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/fm-0v5.8-answerer on feat/fm-0v5.8-answerer
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.8-answerer
- Base: 932d5e4827acf0b8ea86d41c6b7658d2fce43ddd
- Report: ~/dev/utils/foreman/builds/fm-0v5.8/report-r2.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
In a driving repo, a question from a build no longer stops the runner. The runner starts a fresh answerer with the question, the brief, the ticket and the spec paths. If those settle the question, the answerer's cited answer is relayed to the build and the build goes back to the state it asked from. If they do not, the answerer files a docket question on the ticket, the runner waits, and the owner's answer is relayed to the build the same way. Shown in a scratch repo against stub scripts; no real repo is driven and no real docket question is filed.


## This round
Review of `97e4dbd` is in `builds/fm-0v5.8/review.md` in the main checkout. One Important finding to fix now; rows 15 and 16 still wait for skills (sk-xr6.45 result contract, sk-xr6.47 relay record) and are not part of this round.

**Finding: a question the runner cannot act on is dropped without a trace.** A build's question exists only in its message line. Today the line is discarded silently when:
1. `Question.route/2` finds no tracked repo, or more than one, recording the ticket;
2. the line has the question prefix but fails validation (too long, bad ticket, empty text, a path form that does not match the recorded worktree's `builds/<ticket>/question.md`);
3. the repo is not driving when the read happens (watching, paused, parked, a live coordinator);
4. the ticket already has an open docket question, so `Build.next_event/2` returns nil;
5. the build is not in `designing`, `building` or `correcting` (including already `asked`).

Fix: in each case the runner prints exactly one line on its terminal naming the ticket (when known) and the reason, in the style of the existing terminal lines, and takes no step. Do not persist the question, do not hold the build, do not invent a record or a new stage; the table is unchanged. A line that is not a question message (a report line, a docket notice, anything else) still only wakes and prints nothing new.

Test-first at the runner seam, one test per case above, each asserting the printed line and that the stub call log shows no answerer launch. Keep the three existing row 14 tests green. Also add the two Minor notes from the review only if they fall out of the fix; otherwise leave them.

Then: both parallel suites and the serial suite as before, `mix precommit` recorded through `closeout.py gate`, and the round 2 report at the path in the brief. The report keeps round 1's "Requested contract" and "Not verified" sections up to date so it stands alone.

## Read first
- `~/dev/utils/skills/docs/specs/factory-runner.md`: decisions 4, 7, 9, 10, 17 (the `answerer` line: it must not answer what the records do not settle), 18 (the answerer packet), 20 rows 14-16, 23, 32; acceptance check 17; "Ask-first boundaries"; "Non-negotiables". Breakdown: `factory-runner.tickets.md` item 12. Pack: `factory-runner.design.md`, the State section and the question flow.
- Ticket `fm-0v5.8` and epic `fm-0v5` (`docket show <id>` in the main checkout).
- This repo: `README.md`, `AGENTS.md`, `docs/probes.md`, `docs/machines/build_machine.md`, `lib/foreman/build_machine.ex` (generated), `lib/foreman/build_guards.ex`, all of `lib/foreman/runner/` (fm-0v5.7 merged as `932d5e4`: `drive.ex`, `integration.ex`, `agent_result.ex`, `packet.ex`, `records.ex`, `build.ex`, `repo.ex`, `commands.ex`, `effects.ex` and its `Unavailable` effects), `lib/foreman/command.ex`, `test/fixtures/runner/dispatch.py` and `test/foreman/runner_test.exs`.
- `builds/fm-0v5.7/report.md` and `report-r2.md` in the main checkout: which effects and guards are still unavailable and who owns them, and the script shapes already relied on.
- The real shapes, read-only (house rule 9: probe, don't guess), in `~/dev/utils/skills`: `factory/workers/answerer/worker.md`, `skills/dispatch/scripts/launch.py worker --help`, `validate_result.py` for the answerer result, how a build sends a question today (`hc send` to its coordinator, or the `[<ticket> question] <path>` file form in `skills/dispatch/SKILL.md`), and the help and JSON output of docket's question commands (`new`, `show`, `ls`) for the answered shape.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.8

## Skills
- `tdd`, red first, highest seam first: the runner against the fake dispatch folder in a scratch repo with scratch records under a temp directory per test. Seams:
  1. row 14: a question from a build in `building`, in `correcting` and in `designing` moves the build to `asked`, records `return_to` as the state it came from, and starts exactly one answerer with a packet holding the question, brief, ticket and spec paths;
  2. row 15: an answerer result with an answer and a citation is relayed to the build terminal and the build returns to `return_to`; a result that answers without a citation, or is malformed, or the answerer ending with no valid result, relays nothing and takes the table's failure row (`agent_failed`);
  3. row 16: an answerer result that says it filed a docket question relays nothing; the runner waits in `asked`; when docket reports that question answered, the owner's answer text is relayed to the build and the build returns to `return_to`; a reopened or still-open question relays nothing;
  4. restart in `asked`: the runner rebuilds from the records, starts no second answerer, and relays an answer exactly once (compare the stub call log);
  5. the fresh read: mode, park and coordinator are read again before each claimed step added here.
- Every agent wait and command has a timeout from configuration or the worker file. No `Process.sleep` in tests; injected clock, `start_supervised!`, monitors and messages.
- You may start scratch Herdr terminals only where a check needs a real one: `hc run --bg --label scratch=1 --label ticket=fm-0v5.8 ...`, killed and removed after. No real agent starts and no other child sessions.


## Decisions already made
- Effects are the dispatch scripts and `docket`, run through `Foreman.Command.run/2`, each declared read-only or may-act with a timeout (spec decision 7). Nothing a script already does is reimplemented in Elixir. If a row needs a step no script has, stop and report it as skills work; do not write it here.
- Agents are started only with `launch.py worker <worker> <ticket> [--round N] --packet <file>` as children of the runner terminal; the runner never builds an agent argv itself. The packet is a file of references and verbatim evidence rebuilt from records, never a transcript and never stored as state. A result is read only after Herdr reports the turn ended, never from screen text.
- The table is the only source of the next step. Do not change rows, states, events or their order; do not edit `factory.pin`. Missing guards and effects for these rows are implemented in the hand-written modules the generated table calls.
- The runner takes no owner gate: it never sets Go, never approves, never answers for the owner. It keeps no database and no state file.
- An uncertain may-act result stops the build; it is never replayed (as fm-0v5.7 built it).
- Replace `Runner.Effects.Unavailable` only for `start_answerer` and `relay_answer` and what rows 14-16 need. Every other unavailable effect still refuses, loudly.
- The relay is `hc send` to the build terminal recorded in the loop, through the command runner. The answerer files the docket question itself (its worker file says how); the runner only reads docket to learn the answer. In tests both are stubs.
- If the real scripts have no way for the runner to learn that a build asked (no record or message shape it can read), stop and report that as skills work rather than inventing a channel.


## Scope and boundaries
- Allowed: `lib/foreman/runner/`, `lib/foreman/build_guards.ex` (additive), `config/`, `test/`, `README.md` and `AGENTS.md` for what a reader now needs, `docs/` for a short note if a probe finds a new fact.
- Never against real things: no real repo is driven or set to drive; no real `launch.py`, `closeout.py`, `sync-main.py` or `loop_record.py` call with effects outside a scratch repo; no `gh` call, pull request, push or merge; no real docket write of any kind (questions, holds, releases, steps, tickets, parking, owner commands); no scratch repo added to the owner's docket config; no build text sent to a third-party service. Read-only calls to learn shapes are fine.
- Off limits: `lib/foreman/fsm.ex`, `lib/foreman/fsm/`, the generator, `factory.pin`, the rows of the table, `model/` and `lib/foreman/build_model.ex`, `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only), `~/.config/foreman`, the `legacy` branch.
- Also off limits: holds and recovery (fm-0v5.9), design and try-it (fm-0v5.10), build naming (fm-0v5.17), `lib/foreman/tally.ex`, the watcher (`watch.ex`, `replay.ex`, `disagreement.ex`), questions to the owner outside builds.
- Sibling builds that may run at the same time, all from main at or after `932d5e4`: fm-0v5.9 (holds, recovery, owner instructions: rows 33-39), fm-0v5.10 (design and try-it: rows 4-12, 17, 22, 23), fm-0v5.17 (build name in `drive.ex`), fm-0v5.16 (`replay.ex`) and fm-0v5.15 (`tally.ex`). Keep your edits to shared files (`drive.ex`, `effects.ex`, `build_guards.ex`, `packet.ex`, `test/fixtures/runner/dispatch.py`, `runner_test.exs`) additive and local to your rows so the branches merge cleanly; publish merges main for you. If you notice a problem in a sibling's area, report it; do not fix it.


## Browser checks
None


## Design
None: nothing a user sees changes

## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` pointing at the skills checkout and `HOUSE_GUARD_CHECK_FILE` at its `pi/house-guard/check-file.py`, as the README says), and the suite passes twice in a row and once with `--max-cases 1`.
- Each of the five seams has a test that was seen red first; the report names each test and its red message and maps acceptance check 17 to them, saying plainly which part can only be shown on a real build later (`hc read` on a real build).
- The built release, in a scratch Herdr terminal against a scratch driving repo with the stub scripts, runs one build that asks a question the brief settles and one that needs the owner; the report quotes the terminal lines and the stub call log, and the terminal is killed and removed.
- The rows of the generated table and `factory.pin` are unchanged, and no file under `tickets/` changed.
- The report lists every effect and guard still unavailable with its owning ticket, every script or docket shape relied on, and anything a script lacked. It ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.8 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-0v5.8-answerer. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
