# Brief: fm-2hj

## This build
- Ticket: fm-2hj
- Coordinator: Herdr terminal t807
- Worktree: ~/dev/utils/foreman-worktrees/fm-2hj-session on feat/fm-2hj-session
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-2hj-session
- Base: d1f5211ca6abfccf918eb44728a2c79ee7355013
- Report: ~/dev/utils/foreman/builds/fm-2hj/report-r3.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
Third slice of fm-2hj only: the process that holds the connection. It runs `docket connect` as a child program, reads its lines, passes each to `Foreman.Connect.step/3`, saves every `:persist` effect with `Foreman.Runs.put/2` before sending anything, writes the returned lines to the child, and hands the remaining effects to a handler the caller supplies. When the child exits it starts it again and the conversation resumes from the saved runs. No agent is started, no terminal is opened, nothing is merged, and no command or supervisor entry turns this on yet: a later slice supplies the real handler and switches it on.


## Read first
- `tickets/fm-2hj.md` in the main checkout: the whole ticket and its notes.
- `lib/foreman/connect.ex` (its moduledoc is the contract this slice must keep: save before using the new state or sending; on a failed write keep the old state and send nothing), `lib/foreman/connect/run_life.ex`, `lib/foreman/connect/wire.ex`, `lib/foreman/runs.ex`, and their tests.
- `builds/fm-2hj/report-r2.md` and `builds/fm-2hj/review-r2.md`: choices and the minor points left for this slice.
- `~/dev/utils/docket/docs/specs/foreman.md` (read-only): "The connection", "Rules both sides rely on" (2, 3, 4) and "Keeping the two in step".
- This repo's `AGENTS.md`/`CLAUDE.md`, the Elixir house rules in `~/dev/AGENTS.md` (no `Process.sleep` in tests; `start_supervised!` plus monitors or synchronous calls), and the root rule on state machines (`:gen_statem` only when timeouts are needed).


## Tickets
fm-2hj

## Skills
Use `tdd` at one public seam: the session process, started with a runs folder, a loaded factory, a transport and an effect handler. Tests drive it through a transport double that plays docket's side line by line and observe what was written to the transport, what is in the runs folder and what the handler received. Add one test that uses the real child-program transport against a harmless system program (for example `cat`) to prove line framing, writing and noticing the child's exit; do not add any script or program to the repo to stand in for docket. Use `codebase-design` for the interface and `verify-before-claiming` before the report.


## Decisions already made
- A second copy for a "before" comparison is built outside the worktree (under `/var/tmp/<build name>/` or the build's scratch folder), never under its `.pi/`.
- New module(s) in the `Foreman.Connect` namespace (suggest `Foreman.Connect.Session` and a small transport behaviour with one real implementation over an Erlang port). The pure `Foreman.Connect.step/3` stays pure; change it only for the two fixes named below.
- The child command is an option with the default `docket connect`, run in a working folder the caller gives. Lines are newline-ended UTF-8; a partial line is buffered until its newline; an over-long line (pick a generous fixed limit and say what it is) is treated as an invalid line, not a crash.
- Order for every step: call `step`, write each `{:persist, record}` with `Runs.put/2`, and only if all writes succeed adopt the new state, send the lines, then pass the other effects to the handler in order. If a write fails: keep the old state, send nothing, report the failure to the handler, and do not acknowledge.
- On start and after every reconnect the session opens the store, sends `hello` first, and lets `step` replay the outbox when docket's `hello` arrives. Unreadable run files reported by `Runs.open/1` go to the handler; they are not deleted.
- When the child exits or the transport closes, runs are untouched (a lost connection stops nothing) and the session starts the child again after a delay that grows to a fixed ceiling and resets after a successful `hello` exchange. The delay and ceiling are options so tests need no real waiting. `:close_connection` from `step` closes the child and does not reconnect by itself in a tight loop: use the same growing delay.
- An outbound data frame that is not acknowledged is repeated on a timer (an option) with `{:retry, id}` until an `ack` or a refusal arrives. `unavailable` keeps it for the next repeat.
- Count every newline-ended line received on the current connection, starting again at 1 on each reconnect, and include that count with an `invalid` problem passed to the handler. A later slice sends it to docket; nothing new goes on the wire in this slice.
- Local requests: one function for the caller to submit `{:send, :agent | :foreman, frame}` with its context and get the result back synchronously (sent, or the problem with its code and sentence). The session allocates frame ids that are unique across restarts (derive from what is saved, not from a counter in memory). Fix from the review: a request whose id is already in a run's outbox must not be queued twice.
- Fix from the review: a `merged` finish is accepted only when the run's last answer is `approved` or `merged` for the same commit the finish names. Put the guard in the run-life table with a test.
- The effect handler is a behaviour with one callback. This slice ships only a handler for tests; no default that starts work. The session must never accept a `start` without a handler that says it can take it: with no decision from the handler, decline the offer with `failed` and a plain sentence.
- If the pure step raises or the handler raises, the session logs it, keeps the last saved state and stays up; a crash of the session itself must leave the store readable.
- No new dependencies. Do not wire the session into `Foreman.Application`, the release commands or any mix task.
- If the design, the schema and the code from slice 2 disagree, stop and ask the coordinator with the section and line.


## Scope and boundaries
Touch only: new files under `lib/foreman/connect/`, the two small fixes in `lib/foreman/connect.ex` and `lib/foreman/connect/run_life.ex` with the generated `test/fixtures/docket_connect/life.*` files they change, and new tests. Leave alone: `lib/foreman/runs.ex` unless a fix is needed for the ordering rule (say so), `priv/docket_connect/` (the pin stays at `bae8a014`, version 1), `lib/foreman/factory_spec*`, every `lib/foreman/runner*` and other existing module, `lib/foreman/application.ex`, `config/`, `factory.pin`, `model/`, `docs/machines/`, every other repo. Do not run the real `docket connect`, `hc`, `git push`, `gh` or any docket write command. Must not call Python or any dispatch script, read or write any `loop.md`, or add a watch mode.


## Browser checks
None.


## Design
None: nothing a user sees changes.


## Done when
- New tests pass, each seen failing first: `hello` is the first line on every connection; the three recorded conversations run end to end through the session and a transport double, with the store reopened between connections; a failed write sends nothing and keeps the old state; the child exiting leaves runs untouched and reconnects after the configured delay; an unacknowledged frame is repeated until acknowledged; a partial line and an over-long line; the line count restarts on reconnect; a `start` with no handler decision is declined with `failed`; a reused request id is not queued twice; `merged` without a matching approved answer is refused; a raising handler does not take the session down; the real port transport against a system program.
- No test uses `Process.sleep` or waits on real time.
- Gate: `mix precommit` with `FOREMAN_SKILLS_CHECKOUT=$HOME/dev/utils/skills` and `HOUSE_GUARD_CHECK_FILE=$HOME/dev/utils/skills/pi/house-guard/check-file.py` set. Run `mix deps.get` in the worktree first and leave the fetched `deps/` there (do not point `MIX_DEPS_PATH` at the main checkout: the coordinator's publish gate runs in your worktree). The machine is often loaded and the suite can take over 40 minutes: pass `--gate-timeout 7200` to `closeout.py gate`. A single 60-second timeout in an existing runner test under load is not caused by this change; rerun once and say so.
- The report lists what was not verified and every choice the brief left to you, with the choice you made.
- After the final commit, record the listed gates for the paths you touched: `(cd ~/dev/utils/foreman && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-2hj --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/foreman-worktrees/fm-2hj-session. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
