# Brief: fm-2hj

## This build
- Ticket: fm-2hj
- Coordinator: Herdr terminal t807
- Worktree: ~/dev/utils/foreman-worktrees/fm-2hj-connect on feat/fm-2hj-connect
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-2hj-connect
- Base: 78e4bd7a719f9a91f4f8b4feccc747c00c92cfd7
- Report: ~/dev/utils/foreman/builds/fm-2hj/report-r2.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
Second slice of fm-2hj only: foreman speaks docket's connection format and remembers its runs across a restart. It reads and writes the frames docket's `docket connect` uses, keeps one small durable record per run, and after a restart says in `hello` which runs it still holds. No agent is started, no terminal is opened and nothing is merged in this slice: a `start` is accepted and recorded, and the effects foreman would take are returned as data for a later slice to carry out.


## Read first
- `tickets/fm-2hj.md` in the main checkout: the whole ticket and its notes (slice plan, the five settled design points, "What it does not do").
- `~/dev/utils/docket/docs/specs/foreman.md` (read-only): the accepted connection design. Every section, especially "The connection", "Rules both sides rely on", "A run, as docket sees it" and "Keeping the two in step".
- The wire copy, read-only, outside the worktree: `/var/tmp/ofs/docket-wire-bae8a014/connect.schema.json`, `connect.conversations` and `connect.rs` (docket's own side, for meaning only; do not port its structure). Docket merged this unchanged as PR 656.
- `lib/foreman/factory_spec.ex` and `lib/foreman/factory_spec/schemas.ex` from slice 1: the loaded factory shape and how JSV is already used with vendored schemas.
- This repo's `AGENTS.md`/`CLAUDE.md` and the root rule "Complex state → state machine skeleton" (`principles` skill → `state-machine-skeleton`).


## Tickets
fm-2hj

## Skills
Use `tdd` at two public seams:
1. The conversation: a pure function that takes foreman's state and one incoming line from docket and returns the new state, the lines to send back and the effects to carry out, all as data. The tests replay every conversation in `connect.conversations` line by line through this seam and compare what foreman sends with the recorded lines.
2. The run store: open a folder, record changes, close, open again, and get the same runs back.
Use `codebase-design` for the interfaces and `verify-before-claiming` before the report.


## Decisions already made
- A second copy for a "before" comparison is built outside the worktree (under `/var/tmp/<build name>/` or the build's scratch folder), never under its `.pi/`.
- New namespace of its own (suggest `Foreman.Connect` for the frames and conversation, `Foreman.Runs` for the store; pick names that do not collide). It may use `Foreman.FactorySpec` from slice 1. It must not call, import or depend on any `Foreman.Runner*`, `Foreman.BuildMachine`, `Foreman.BuildGuards`, generator or tally module, must not call Python or any dispatch script, and must not read or write any `loop.md`. No watch mode and no table copied from the old runner. The old runner is deleted in a later slice; do not touch it now.
- Vendor `connect.schema.json` and `connect.conversations` byte-identical into `priv/docket_connect/` with a short provenance file (source repo rpmessner/docket, PR 656, commit `bae8a014017887c65593b148c23f3faf4f563d36`, file unchanged at merge). Validate every frame in both directions against the schema with JSV; a frame that fails is answered the way the design says (a refusal with the design's code), never crashed on.
- The run's life is an explicit state machine: states, events, transitions and guards declared as data in one small table of this slice's own, with a pure `step` that returns effects as data. The states and events come from docket's design, not from the old runner.
- Foreman's rules from the owner's acceptance of the design, to be enforced in `step`:
  1. A fourth finish outcome `done` exists for a run with nothing to merge. It closes the ticket, so foreman refuses to send it while the run has unmerged commits or an open pull request. In this slice those two facts are inputs to `step`; nothing queries git or GitHub.
  2. An agent may ask `question` or `pictures`; only foreman itself asks `merge`.
  3. A stage is a path. Child runs stay inside the one docket run.
  4. Which factory to run is foreman's own setting; docket never sends it. Start with one shared default.
  5. Foreman refuses a stage the factory does not allow next and names the stages it does allow. Use the loaded factory's blueprint (`to` targets, `end`) to decide.
- Answer outcomes `merged` (already merged at the approved head; not permission to merge again) and `unanswered` are handled as the design says. A `start` foreman cannot take is declined with a finish of `stopped` or `failed` as the design says. A refusal frame with `id: null` after `hello` is a grant diagnostic: record it, do not treat it as an answer to anything.
- Every frame from docket is acknowledged by its id as the design says, and a repeated frame with an id already handled changes nothing and gets the same reply.
- The store is plain files under one folder given by the caller (one file per run, written atomically: write a temp file, then rename). It holds only what `hello` and `step` need: run id, ticket, stage path, open asks, handled frame ids, and the last outcome. No database, no new dependency. A file it cannot read is reported by name and skipped, not deleted.
- No new dependencies. If you think one is needed, ask first.
- If the design or the recorded conversations are ambiguous or disagree with each other or with the schema, stop and ask the coordinator with the section name and the line. The coordinator settles it with docket; do not guess.


## Scope and boundaries
Touch only: the new modules, their tests and fixtures, `priv/docket_connect/`, and the notices file if the vendored files need a line. Leave alone: `lib/foreman/runner*` and every existing module, `lib/foreman/factory_spec*` except a small read-only helper if the blueprint lookup needs one (say so in the report), `factory.pin`, `model/`, existing tests, `docs/machines/`, the release command list, every other repo. Do not start `docket connect`, do not open a port or socket, do not run `hc`, `git push`, `gh` or `docket` write commands.


## Browser checks
None.


## Design
None: nothing a user sees changes.


## Done when
- New tests pass, each seen failing first: every recorded conversation replays with foreman's lines matching; a frame that breaks the schema gets the design's refusal; a repeated id is harmless; `done` is refused with unmerged commits and with an open pull request, and sent with neither; an agent-asked `merge` is refused; a stage the factory does not allow next is refused and the allowed ones are named; a declined `start`; both new answer outcomes; a grant diagnostic with `id: null`; the store survives close and reopen and `hello` after reopen lists the same runs; an unreadable run file is reported and skipped.
- The report shows the state table as it is in the code and says, conversation by conversation, which recorded lines were replayed.
- Gate: `mix precommit` with `FOREMAN_SKILLS_CHECKOUT=$HOME/dev/utils/skills` and `HOUSE_GUARD_CHECK_FILE=$HOME/dev/utils/skills/pi/house-guard/check-file.py` set. The machine is often loaded and the suite can take over 40 minutes: pass `--gate-timeout 7200` to `closeout.py gate`. A single 60-second timeout in an existing runner test under load is not caused by this change; rerun once and say so.
- The report lists what was not verified and every place the design left a choice to you, with the choice you made.
- After the final commit, record the listed gates for the paths you touched: `(cd ~/dev/utils/foreman && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-2hj --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/foreman-worktrees/fm-2hj-connect. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
