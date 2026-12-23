# Brief: fm-0v5.8

## This build
- Ticket: fm-0v5.8
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/foreman-worktrees/fm-0v5.8-relay-answers on feat/fm-0v5.8-relay-answers
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.8-relay-answers
- Base: f64a809d909ca53202393dc4d6a9c68cb69172f1
- Report: ~/dev/utils/foreman/builds/fm-0v5.8/report-r3.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
A build's question gets answered without the owner retyping anything: when the answerer finishes, the runner validates its result and either relays the answer to the build's terminal exactly once and returns the build to the state it asked from, or, when the answerer says the owner must decide, waits on the docket question it filed and relays the owner's answer when it arrives (decision 20 rows 15 and 16). A restart at any point never sends an answer twice and never loses one.

This is part 2 of fm-0v5.8. Part 1 (question intake, the answerer start, `asked` and its rebuild) is on main; so are holds and recovery (fm-0v5.9) and the pin at skills `4ab2ad2` (fm-0v5.20), whose table already carries the relay effects, refusing by name.


## Read first
- Ticket `fm-0v5.8` and part 1's record: `builds/fm-0v5.8/report.md`, `report-r2.md`, `review.md` in the main checkout.
- In `~/dev/utils/skills`, read-only: `builds/sk-xr6.45/report.md` (the answerer result: one JSON object, `{"outcome":"answered","answer":...,"citation":...}` or `{"outcome":"owner","question_id":"<prefix>-q-<16 hex>"}`; `validate_result.py answerer <file>` prints the validated object, exit 1 otherwise; the worker files a text question for the owner case); `builds/sk-xr6.47/report.md` (the runner records `relay_attempt` and `relay_delivered` with `{relay_id, terminal}`); `factory/workers/answerer/worker.md`; `docs/specs/factory-runner.md` decision 20 rows 14 to 16 and decision 23 on runner records; the dispatch skill's text on relaying an answer to a build (`answer.write`, `hc send`). Probe, don't guess (house rule 9): run `validate_result.py answerer` on a good and a bad sample and `loop_record.py runner … ` for both relay kinds in a scratch repo, and read `hc send --help` for what it reports about delivery.
- This repo at main: `lib/foreman/build_machine.ex` rows for `asked` (generated; read, never edit), `lib/foreman/runner/question.ex`, `drive.ex` (`start_answerer`, the refusing `relay_answer`, the `asked` observation), `records.ex` (`question_state/3`, `internal_state/3`, the note in `builds/fm-0v5.20/report.md` that `records.ex` accepts only some runner record kinds and must learn `relay_attempt` and `relay_delivered` before emitting them), `build.ex` (question admission, the hold interpreter, `interrupted_state/2`), `hold.ex` (how a hold interrupting `asked` records the underlying state and what the recovery packet says about the question), `agent_result.ex`, `packet.ex`.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.8

## Skills
- `tdd`, red first, runner tests in a scratch repo against stub scripts:
  1. answered: the validated result is relayed once to the build's recorded terminal, `relay_attempt` is written before the send and `relay_delivered` after, and the build returns to the state it asked from (building, correcting and designing each);
  2. no double send: a restart after `relay_attempt` with no `relay_delivered` does not send again; it holds as result unknown with a `return_to` of the underlying state, through the existing hold row; a restart after `relay_delivered` continues without sending;
  3. owner: the result names a docket question; the runner checks it exists, belongs to this ticket and is a text question, then waits with no send; when docket shows it answered, the owner's answer is relayed once with the same attempt and delivered records; an unrelated, wrong-ticket or malformed id is refused;
  4. bad results: invalid JSON, a result the validator rejects, a result changed after validation, or a result for another round each hold through the table and relay nothing;
  5. the terminal: the answer goes only to the terminal recorded for this build and round; a finished or replaced terminal relays nothing and holds;
  6. interplay already on main stays true: a held build relays nothing; an owner stop or instruction wins over a pending relay; a hold during `asked` still records the underlying state; a second question while one is open is still ignored with its reason;
  7. `Records` rebuilds each point (answerer running, result ready, attempt recorded, delivered, waiting on the owner's question) from the loop record alone.
- The relay text is the answerer's answer and citation, or the owner's answer, quoted as data with a one-line header naming the question; nothing from the result is executed or interpreted.
- No child sessions except scratch Herdr terminals where a check needs a real one (`hc run --bg --label scratch=1 --label ticket=fm-0v5.8 ...`, killed and removed after). One real `hc send` to a scratch terminal you started, to see what delivery looks like; never to a build or coordinator terminal. No `Process.sleep` in tests.


## Decisions already made
- The table is the only source of the next step. Rows 15 and 16 are implemented as tabled; if an effect or event the rows need is missing or ordered so that it cannot be done safely, fail closed with a named refusal and report it as skills work. Do not add a row, state or event.
- At most once. The attempt record is written before the send. An attempt with no delivery record is never retried by the runner; it becomes a hold for recovery or the owner.
- The runner never answers a question itself and never files or answers a docket question. The answerer files the owner's question; the owner answers it.
- An answer is relayed only on a validated result or a docket answer on the exact question the result named. Free text in a terminal, a result file's mere existence, or a different question never authorises a relay.
- The owner case waits like the existing owner waits in `hold.ex` do; reuse that reading of docket questions, do not write a second one.
- Records: learn the two relay kinds in `records.ex` in the shape skills' `loop_record.py runner` writes them; do not invent fields.


## Scope and boundaries
- Allowed: `lib/foreman/runner/question.ex`, `drive.ex` (the answerer observation and `relay_answer` only), `records.ex` (the relay records and the `asked` substates only), `build.ex` and `hold.ex` only where a relay fault must reach the hold interpreter or where `asked` is rebuilt, `agent_result.ex`, `packet.ex`, `commands.ex`, `lines.ex`, `effects.ex`, `repo_facts.ex` as far as the rows need; their tests and fixtures; `README.md` where it describes questions.
- Off limits: `factory.pin` and the generated table and its document, `lib/foreman/fsm*`, the generator, `model/`, `lib/foreman/runner/design.ex`, the design, try-it and skip-review code paths in `drive.ex` and `records.ex`, `lib/foreman/tally.ex`, `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only), any push, any real `launch.py` or `closeout.py` call with effects outside a scratch repo, any `gh` call, any docket write.
- The remaining design and try-it steps (fm-0v5.10) start after this merges and edit `drive.ex` and `records.ex` too; keep your edits local to the question and relay code so that build merges cleanly.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` set as the README says).
- Each of the seven seams has a test seen red first (or a mutation that turns it red); the report names each with its red message.
- The built release in a scratch repo shows a question asked, answered and relayed once with the build continuing, and a second run through the owner case; the stub call log for each is in the report, with the attempt and delivered records quoted.
- The report states the exact script and docket outputs the runner reads (with real samples), what counts as delivered, and every place it fails closed with the reason.
- Both parallel suites and the serial suite pass on the final tip. No file under `tickets/` changed. The report ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.8 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/foreman-worktrees/fm-0v5.8-relay-answers. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
