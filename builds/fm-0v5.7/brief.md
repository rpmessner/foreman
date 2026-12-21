# Brief: fm-0v5.7

## This build
- Ticket: fm-0v5.7
- Coordinator: Herdr terminal t4dz
- Worktree: ~/dev/utils/fm-drive on feat/fm-0v5.7-drive
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-drive
- Base: 75905fc7a14b8b25b6a8370908a893f929991f61
- Report: ~/dev/utils/foreman/builds/fm-0v5.7/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
In a driving repo the runner takes a build with no visible change from select to end with no coordinator. It starts a fresh agent for each writing or judging job (briefer, reviewer, writer, follow-up), takes every mechanical step itself by running the dispatch scripts (prepare and fill, launch with the 60-second start check, fix rounds, publish, the wait for Approve, the guarded merge, close-out), and reads each agent's result file when its turn ends. A stale or malformed verdict, a review that keeps finding problems, or an agent that ends without a valid result is handled as the table says. This is shown in a scratch repo against stub scripts; no real repo is driven.


## Read first
- `~/dev/utils/skills/docs/specs/factory-runner.md`: decisions 1, 2, 5, 6, 7, 8, 9, 10, 17, 18, 20 (the rows this ticket names), 21, 23 (`agent` and `result` lines), 24, 32 and 37; acceptance checks 15 and 16; the verification plan; "Ask-first boundaries"; "Non-negotiables". Breakdown: `factory-runner.tickets.md` item 11.
- `~/dev/utils/skills/docs/specs/factory-runner.design.md`: the State section and the Flows for a build with nothing visible, review rounds, publish and merge.
- Ticket `fm-0v5.7` and epic `fm-0v5`; tickets fm-0v5.8, fm-0v5.9 and fm-0v5.10 for what is left to them (`docket show <id>` in the main checkout).
- This repo: `README.md`, `AGENTS.md`, `docs/probes.md`, `docs/machines/build_machine.md` (rows 1-3, 13, 18-21, 24-33 and their effects), `lib/foreman/build_machine.ex` (generated), `lib/foreman/build_guards.ex`, `lib/foreman/runner/` (all of it, especially `build.ex`, `effects.ex` and the `Unavailable` production effects, `records.ex`, `commands.ex`, `repo.ex`, `lines.ex`), `lib/foreman/command.ex`, `test/fixtures/runner/` and `test/foreman/runner_test.exs`.
- The real shapes, read-only (house rule 9: probe, don't guess), in `~/dev/utils/skills`: `python3 skills/dispatch/scripts/launch.py --help` and each subcommand the rows use (`go`, `prepare`, `fill`, `start`, `round`, `review-start`, `worker`), `closeout.py --help` (`publish`, `approved`, `regate`, `install`, `retire`), `sync-main.py`, `loop_record.py runner --help`, `factory/workers/*/worker.md` (harness, model, reasoning level, `x-house.timeoutSeconds`), the packet and result validators (`validate_result.py`), and `skills/dispatch/closeout.md` and `launch.md` for the order and exit codes a coordinator relies on.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.7

## Skills
- `tdd`, red first, highest seam first: the runner against the fake dispatch folder in a scratch repo with scratch records under a temp directory per test, the stub scripts returning recorded exit codes and JSON copied from the real scripts. Seams:
  1. select to end: a driving scratch repo with one ready Go ticket and no visible change runs select, prepare, build, review, publish, merge-approval, integrate, close-out and end with no coordinator; the test asserts the ordered script calls, that each stage change is logged through the scripts with the runner's terminal as `foreman`, and the terminal lines;
  2. briefer: at prepare the runner starts the briefer with a packet, reads its fills file when its turn ends and runs fill; a missing or invalid fills file holds the build with cause `agent-failed`;
  3. the 60-second start check: launch followed by no native start within the window (injected clock) takes the table's failure row; a confirmed start moves to building;
  4. reviewer: on the build's report the runner starts a fresh reviewer with the packet of decision 18 and reads the verdict front matter of decision 21: pass moves on; findings sends a fix round and counts it; sent-back with `checks-failed` or `conflicts` goes back to the builder; a verdict whose head is not the branch head starts exactly one fresh reviewer and a second stale verdict holds; a malformed verdict holds with `agent-failed`; the stuck-review row fires at the table's limit;
  5. writer and publish: the writer's PR text is read from its result file and passed to publish; a failed gate or a conflict takes its row;
  6. Approve and merge: the runner waits at merge-approval and merges only by running the exact line `closeout.py approved` prints, for the head docket reports approved; an Approve for another head, a changed head, or `approved` printing no merge line means no merge call at all; a failed merge takes the regate rows;
  7. close-out: evidence text from the writer, retire with it, then the follow-up agent; end is logged once;
  8. agents as records: every agent start writes an `agent` line and every result a `result` line through `loop_record.py runner`, with worker, harness, model and reasoning level taken from the worker file (acceptance 15, 16: changing the model in a scratch copy of the reviewer's worker file changes the next start's argv with no other edit); a restart mid-build rebuilds from the records, starts no agent twice and repeats no script call (compare the stub call log);
  9. the fresh read: mode, park and coordinator are read again before every claimed step added here; a change between poll and step means no step.
- Every agent wait and every command has a timeout from configuration or the worker file; an expired agent wait takes the table's timeout row. No `Process.sleep` in tests; injected clock, `start_supervised!`, monitors and messages.
- You may start scratch Herdr terminals only where a check needs a real one: `hc run --bg --label scratch=1 --label ticket=fm-0v5.7 ...`, killed and removed after. One real `launch.py worker reviewer` start in a scratch repo is allowed to read its argv with `hc get` for acceptance 16; give it no packet and kill and remove it at once. No other real agent starts and no other child sessions.


## Decisions already made
- Effects are the dispatch scripts, run through `Foreman.Command.run/2` from the skills checkout in the repo's main checkout, each declared read-only or may-act with a timeout (decision 7). Nothing a script already does is reimplemented in Elixir. If a row needs a step no script has, stop and report it as skills work; do not write it here.
- Replace `Runner.Effects.Unavailable` only for the effects of the rows this ticket names. Every other effect still refuses, loudly, and the report lists each with its owning ticket (fm-0v5.8 questions, fm-0v5.9 holds, recovery and owner instructions, fm-0v5.10 design and try-it).
- Agents are started only with `launch.py worker <worker> <ticket> [--round N] --packet <file>` as children of the runner terminal; the runner never builds an agent's argv itself (decision 10, 17). Builders keep today's launch through `launch.py`.
- The packet is a file of references and verbatim evidence rebuilt from records, never a transcript, and never stored as state (decision 18). The result path is in the packet; the runner reads the result only after Herdr reports the turn ended, never from screen text (decision 32).
- The merge is the one line `closeout.py approved` prints, run alone, never `--auto`, never composed here. The runner takes no owner gate: it never sets Go, never approves, never answers a question (non-negotiables).
- The table is the only source of the next step. Do not change rows, states, events or their order; do not edit `factory.pin`. Guards and effect names missing for these rows are implemented in the hand-written modules the generated table calls.
- Holds here use the table's existing hold rows with their cause; the hold's own effects (docket hold, recovery agent) stay unavailable until fm-0v5.9, so a held build stops and prints its HOLD line and nothing pretends to have run.
- The runner keeps no database and no state file (decision 8).


## Scope and boundaries
- Allowed: `lib/foreman/` (runner modules, effects, guards, packets), `config/`, `mix.exs` if needed, `test/` (stub scripts, fixtures, scratch repos under a temp directory), `README.md` and `AGENTS.md` for what a reader now needs, `docs/` for a short note if a probe finds a new fact.
- Off limits: `lib/foreman/fsm.ex`, `lib/foreman/fsm/`, the generator, `factory.pin`, the rows of the table, `model/` and `lib/foreman/build_model.ex`, `lib/foreman/tally.ex`, the watcher's behaviour (`watch.ex`, `replay.ex`, `disagreement.ex`), `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only), `~/.config/foreman`, the `legacy` branch, any push.
- Never against real things: no real repo is driven or set to `drive`; no real `launch.py`, `closeout.py`, `sync-main.py` or `loop_record.py` call with effects outside a scratch repo; no `gh` call, pull request or merge; no real `docket hold`, `park`, `--owner` command or `docket new`; no scratch repo added to the owner's docket config; no build text sent to a third-party service. Read-only calls to learn shapes are fine.
- Sibling builds that may run at the same time: fm-0v5.14 (pin bump: `factory.pin`, the regenerated table where the recovery row's guard becomes `return_to_only` with destination `return_to`, `build_guards.ex`, model, `replay.ex`) and fm-0v5.15 (`lib/foreman/tally.ex`). Keep your edits to `build_guards.ex` additive so the three merge cleanly; publish merges main for you.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` set as the README says), and the suite passes twice in a row and once with `--max-cases 1`.
- Each of the nine seams has a test that was seen red first; the report names each test and its red message, and maps acceptance checks 15 and 16 to the tests and the one real-argv check that show them, saying plainly which parts of 15 can only be shown on a real build later (tokens per review on a real reviewer; the owner's gates).
- The built release, started in a scratch Herdr terminal against a scratch driving repo with the stub scripts, runs one build from select to end; the report quotes the terminal lines and the stub call log, and the terminal is killed and removed.
- The report lists every effect and guard still unavailable with its owning ticket, every script shape it relied on, and anything a script lacked.
- The rows of the generated table and `factory.pin` are unchanged, and no file under `tickets/` changed.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.7 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-drive. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
