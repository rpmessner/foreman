# Brief: fm-0v5.7

## This build
- Ticket: fm-0v5.7
- Coordinator: Herdr terminal t4dz
- Worktree: ~/dev/utils/fm-drive on feat/fm-0v5.7-drive
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-drive
- Base: 75905fc7a14b8b25b6a8370908a893f929991f61
- Report: ~/dev/utils/foreman/builds/fm-0v5.7/report-r2.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
In a driving repo the runner takes a build with no visible change from select to end with no coordinator. It starts a fresh agent for each writing or judging job (briefer, reviewer, writer, follow-up), takes every mechanical step itself by running the dispatch scripts (prepare and fill, launch with the 60-second start check, fix rounds, publish, the wait for Approve, the guarded merge, close-out), and reads each agent's result file when its turn ends. A stale or malformed verdict, a review that keeps finding problems, or an agent that ends without a valid result is handled as the table says. This is shown in a scratch repo against stub scripts; no real repo is driven.


## This round

Your report says the ticket is not ready to close, and I agree. The merge path reads correctly (`integration.ex`: fresh approval read, exact pinned line, one regate probe, unknown results stop). This round fixes one bug and closes the coverage gaps you listed. No redesign; keep the modules as they are.

Findings, in order:

1. **Important, bug: prepare fails for every dotted ticket id.** `drive.ex` `run({:launch_prepare, _}, …)` passes `--name <ticket>` and `--branch feat/<ticket>`. `launch.py` line 894 accepts a name only if it matches `[a-z0-9]+(-[a-z0-9]+)*`, so `sk-xr6.39` or `fm-0v5.7` is refused. Every epic child has a dot; the tests and the smoke used `demo-1` and `smoke-1` against stubs, so nothing caught it. Decision: the build name is the ticket id lowercased, with each run of characters outside `a-z0-9` replaced by one `-` and leading or trailing `-` removed. The branch is `<type>/<ticket id>`, where type is `fix` for a docket ticket of type `bug`, `chore` for type `chore`, and `feat` otherwise (read the type from the ticket record the runner already has; do not add a docket call if the record already carries it). Red first: a runner test with a dotted ticket id whose stub `launch.py prepare` applies the real name rule. Also make the stub in `test/fixtures/runner/dispatch.py` refuse a bad name the way the real launcher does, so this class of mistake fails in the suite.

2. **Important, seam 4 (reviewer) through the runner, each red first:**
   - a `findings` verdict launches `launch.py round <ticket> --from <file>` and the build returns to the builder; a second review then runs at round 2;
   - a `sent-back` verdict launches the round with `--sent-back`;
   - a malformed verdict (invalid YAML, and a valid file with the wrong ticket, round, base or reviewer terminal) holds with `agent-failed` and never reaches publish;
   - the stuck-review threshold: the runner passes no model itself and the round call is unchanged past the threshold (the policy stays in `launch.py round`); assert the argv.

3. **Important, seam 5 (publish) through the runner, each red first:**
   - `closeout.py publish` failing with `failed at gates …` takes the table's gate-failed row;
   - failing with `failed at merge …` takes the conflict row;
   - any other failure is `result-unknown`: no retry, no second publish call on the next read or after a restart.

4. **Important, seam 6 (merge) through the runner, each red first:**
   - a failed merge whose regate fails (gate log or `CONFLICT`) takes row 30: review is logged and a reviewer started, no second merge call;
   - a regate refusal or unclassified error holds, no merge call;
   - `closeout.py approved` printing no merge line, or two, holds, no merge call;
   - an approval that changes between `approved` and the merge (the fresh read returns another head or `approved: false`) runs no merge.

5. **Important, seam 8 (restart) red first:** kill and restart the runner process while a reviewer agent is live (agent line written, no result yet). After restart the runner starts no second reviewer, reads the same agent line, and consumes the result when it arrives. Do the same with a build at merge-approval (you have this; keep it). State in the report which interruptions end in `result-unknown` and stop, as a list of effect names; that fail-closed behaviour is accepted for this ticket and the recovery belongs to fm-0v5.9.

6. **Minor:** the regate classification reads `stderr` for `log:` or `CONFLICT`. Keep it, but pin it with a test that uses the real strings: run the real `closeout.py regate` in the skills launcher's scratch fixture if one exists, or copy the exact stderr lines from the script source into the test with the source line numbers in a comment.

Not this round: the records-only merge job after `publish_records_pr`, the hold and recovery effects (fm-0v5.9), questions (fm-0v5.8), design and try-it (fm-0v5.10), and the nested-gate cancellation probe (I am passing that to skills). Do not enable drive anywhere real.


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

- Every item above has a test that was seen red and is now green, named in the report beside its item.
- The release smoke in the scratch repo runs again from select to end using a dotted ticket id.
- Gate: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.7 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-drive. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
