# Brief: fm-0v5.6

## This build
- Ticket: fm-0v5.6
- Coordinator: Herdr terminal t4dz
- Worktree: ~/dev/utils/fm-watch on feat/fm-0v5.6-watch
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-watch
- Base: 2f77f836710350515c3629976102ebb1994ffaa4
- Report: ~/dev/utils/foreman/builds/fm-0v5.6/report-r2.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
While a repo is watching, the runner follows each build a coordinator runs there. For every stage change the coordinator logs in the build's `loop.md`, it replays the stage log and the facts, asks its own table what step it would have taken, and appends one `watch` line through `loop_record.py runner`. A step the table disagrees with, or has no row for, writes `agree: false` and files one bug ticket in the watched repo from a fixed template. `foreman tally` reports the phase W bar: followed builds from select to end, and whether every stage change in the last 5 agreed. The runner only reads and records here; it takes no claimed step.


## This round
Review of `aac303f` found one Important issue. Everything else in the report was confirmed against the diff and stands; do not rework it.

**Finding: some agreements are true by construction, and nothing counts them.** In `lib/foreman/runner/replay.ex` several inputs are chosen from the coordinator's own destination when the records lack the fact: the review verdict "implied by next stage", the try-it result "implied by stage log", `head_changed` versus `sent_back` when a head is missing, the design round's findings, and `conflict` when no publish gate check is recorded. For those changes the runner is given the answer and will always agree. The facts text says so, which the brief asked for, but the phase W bar and `foreman tally` count such a line the same as one judged on independent records. The bar decides when skills moves to drive, so a reader must be able to see how much of it rests on inferred inputs.

Do this:
1. Mark it in the record in one fixed, parseable way: every watch line whose input was chosen from the coordinator's destination carries the exact fact `input inferred from coordinator destination` (keep the existing explanatory fact as well). Inputs read from a stage check, a linked document, a logged event or the stage log's own reason or gate field are not inferred. Go through every `stage_input` clause and `review_verdict` branch and classify each; list the classification in the report.
2. `foreman tally` reports, for the last 5 followed builds, how many agreed changes had an inferred input, as its own line (for example `last 5 watched builds — agreed on inferred inputs: N of M changes`). Do not change what counts toward the bar: whether inferred agreements count is the owner's call, and I will ask with your numbers.
3. `tdd`, red first: a replay test showing the marker on an implied verdict and its absence when the review check is recorded; a tally test showing the new line and its count.
4. README: one sentence under the Phase W section saying what the line means.

Also merge nothing and rebase nothing: publish merges main, which now includes `foreman.model.check` in `mix precommit` (fm-0v5.3, merged as `e2bac0e`). If you want to run the gate against merged main before reporting, do it in a throwaway worktree or a local merge you do not commit; say in the report what you ran.

Done when is unchanged, plus: the two new tests seen red first, the classification list in the report, and the gate recorded at the new HEAD.

## Read first
- `~/dev/utils/skills/docs/specs/factory-runner.md`: decisions 7, 8, 20, 23, 29, 32 and 35, acceptance checks 11 to 14, the verification plan, and "Ask-first boundaries". Breakdown: `factory-runner.tickets.md` item 10.
- `~/dev/utils/skills/docs/specs/factory-runner.design.md`: the Data section's `- Runner:` line (its example `watch` line is the shape to write), and the flow "Watching a coordinator (phase W)".
- Ticket `fm-0v5.6` and epic `fm-0v5`; tickets fm-0v5.7 to fm-0v5.10 for what is left to them (`docket show <id>` in the main checkout).
- This repo's `README.md`, `AGENTS.md`, `lib/foreman/runner.ex` and `lib/foreman/runner/` (poller, per-repo process, per-build process, `records.ex`, `repo_facts.ex`, `commands.ex`, `lines.ex`), `lib/foreman/repo_machine.ex`, `lib/foreman/build_machine.ex` (generated), `lib/foreman/build_guards.ex`, `lib/foreman/command.ex`.
- The real shapes, read-only (house rule 9: probe, don't guess): `python3 ~/dev/utils/skills/skills/dispatch/scripts/loop_record.py runner --help` and `tally --help`, the source of `loop_record.py` for the fields each `runner` kind requires and what `tally` already prints; real `builds/*/loop.md` stage logs and event lines in `~/dev/utils/skills` for what coordinators log today; `docket new --help` for a bug with `--discovered-from`.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.6

## Skills
- `tdd`, red first, highest seam first, all in scratch repos under a temp directory per test with the fake dispatch folder the suite already uses. Seams:
  1. watch line per stage change: given a scratch repo in watching whose `loop.md` gains a coordinator stage change, the next read appends exactly one `watch` call to the (stub) `loop_record.py runner` with `entry_at`, `from`, `coordinator_to`, `runner_to`, `agree`, `facts`, `runner_version` and `factory_digest`; a second read of the same records appends nothing (no duplicate line, also after a runner restart, because what is already recorded is read back from `loop.md`);
  2. agreement is judged on the table: for a replayed log, `runner_to` is the destination of the row `Foreman.BuildMachine` takes from the state the build was in with the facts read at that point, and `agree` is `runner_to == coordinator_to` at the factory-stage level; cover at least one agreeing change at each stage a normal skills build passes through, select to end;
  3. the seeded disagreement (acceptance 13): a coordinator step the table has no row for writes `runner_to: null`, `agree: false`, and files one docket bug in the watched repo from the fixed template, discovered from the build's ticket; a second read files no second ticket;
  4. the count: tally over fixture `loop.md` files reports followed builds from select to end and the agreed run; a disagreement resets the run of 5; a build followed from partway is not counted as select to end; the count comes from `watch` lines only, never from tickets;
  5. `foreman tally` on the built release prints that report for a repo path (acceptance 12's wording: 10 followed, last 5 agreed, bar met or not);
  6. acceptance 14 as a tally check: in the last 5 watched builds each review has its own entry time and no review exit shares a second with review entry, and logged recovery, fallback and hold events are counted;
  7. watching only: a watching repo with a ready Go ticket gets watch lines for a coordinator's build and no claimed step, launch or docket write other than the bug ticket; a driving or paused repo gets no watch line.
- No `Process.sleep` in tests; use the injected clock and tick, `start_supervised!`, monitors and messages.
- You may start scratch Herdr terminals only where a check needs a real one (the built release): `hc run --bg --label scratch=1 --label ticket=fm-0v5.6 ...`, and you must kill and remove each. No other child sessions.


## Decisions already made
- Watch lines are written only by running `loop_record.py runner <ticket> watch '<json>'` in the watched repo's main checkout through `Foreman.Command.run/2`, declared may-act. The runner never edits `loop.md` itself (decision 7, 23).
- Tally: `loop_record.py tally` already parses runner lines. `foreman tally` runs it and reports the bar; reimplement nothing the script already computes. If the script lacks a number the bar needs (for example select-to-end coverage or the reset), report that as new skills work and compute only that part here from the lines, saying so at the top of the report.
- The disagreement ticket is filed with `docket new` in the watched repo's main checkout, type bug, discovered from the build's ticket, from one fixed template kept as a file in this repo (decision 29). The body must carry docket's seven approval headings. One ticket per disagreeing stage change; whether one was already filed is read back from the records, not kept in memory.
- "Followed from select to end" means the runner has a watch line for every stage change in that build's stage log from its first line to `end`.
- The facts at each stage change come from the records as they stood (stage log, events, report and review documents, the ticket's labels), never from screen text (decision 32). Where a fact a row needs cannot be recovered from the records for a past change, the watch line says so in `facts` and `agree` is false only if the destination differs; say in the report which facts were not recoverable.
- Guards: implement in `Foreman.BuildGuards` the guards the watched rows need to be judged; guards you do not need must still raise. Do not change rows, states, events or their order, and do not edit `factory.pin`.
- Row 37 (`recovery_resume`) is being narrowed in skills (sk-xr6.36) and a pin bump will follow in its own ticket. Judge a recovery resume as agreeing only when the coordinator resumed at the interrupted state; do not work around the row otherwise.
- No new process tree: watching hangs off the existing per-repo and per-build processes and the poll. No database, no state file.


## Scope and boundaries
- Allowed: `lib/foreman/` (runner modules, `build_guards.ex`, a `tally` entry point for the release), `lib/foreman/factory_generator.ex` only if guard emission must change, `priv/` or `lib/` for the ticket template, `config/`, `mix.exs`, `test/`, `README.md` and `AGENTS.md` for what a reader now needs (how to run the watcher and `foreman tally`).
- Off limits: `lib/foreman/fsm.ex` and `lib/foreman/fsm/`, `factory.pin`, the rows of the table, `model/` and `lib/foreman/build_model.ex` (sibling build), `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only), `~/.config/foreman`, the `legacy` branch, any push.
- Never against real things in this build: do not start the runner against the real tracked repos, do not run `loop_record.py runner` or `docket new` in a real repo, no `docket park`, `hold`, `--owner` command, `gh` call or pull request, no scratch repo added to the owner's docket config. Starting the watcher on the real skills repo happens after merge and is not this build's step. Read-only docket and script calls are fine.
- Sibling build: fm-0v5.3 (model check of the generated table) is open in its own worktree `~/dev/utils/fm-model-check`. It adds `model/`, `lib/foreman/build_model.ex`, tests for them and one step in the `precommit` alias in `mix.exs`. Keep any `mix.exs` change small so the two merge cleanly.


## Browser checks
None


## Design
None: nothing a user sees changes

## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` set as the README says), and the suite passes twice in a row and once with `--max-cases 1`.
- Each of the seven seams has a test that was seen red first; the report names each test and its red message, and maps acceptance checks 11 to 14 to the tests that show them.
- The built release (not the checkout) runs `foreman tally` on a scratch repo with fixture `loop.md` files and prints the bar; and, started in a scratch Herdr terminal against a scratch repo with the stub scripts, it writes one watch line for a seeded stage change and is killed and removed. The report quotes both outputs.
- The report lists which guards are now implemented, which still raise and which ticket owns them, any fact that could not be recovered from records, and anything `loop_record.py tally` lacked.
- The rows of the generated table are unchanged (regenerating from the pin yields the committed file), `factory.pin` is unchanged, and no file under `tickets/` changed.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.6 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-watch. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
