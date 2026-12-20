# Brief: fm-0v5.5

## This build
- Ticket: fm-0v5.5
- Coordinator: Herdr terminal t31k
- Worktree: ~/dev/utils/fm-repo-machine on feat/fm-0v5.5-repo-machine
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-repo-machine
- Base: 7836fb9c3bfbbe3bb065ba155a5bc51a8454f858
- Report: ~/dev/utils/foreman/builds/fm-0v5.5/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The runner has its skeleton of processes around the generated build machine. On start it rebuilds every build from the records and holds a build whose records disagree. Each tracked repo is watching, driving or paused, and that is read again before every claimed step. Reads are driven by a poll (60 seconds by default) and by message lines on the runner terminal's input. When the live blueprint digest differs from the compiled one it prints one line, lets in-flight builds finish and selects nothing new. It prints one line per stage change, hold and agent in the agreed shape. All of this is shown in a scratch repo with stub scripts; the real agents and scripts for each row arrive with later tickets.


## Read first
- `~/dev/utils/skills/docs/specs/factory-runner.md`: decisions 7 (the runner runs the dispatch scripts; it does not reimplement them), 8, 9, 16, 20, 26, 27, 31, 32, 34 and 35, acceptance checks 5, 8, 9, 10 and 19, the verification plan (the stub-script seam), and "Ask-first boundaries". Breakdown: `factory-runner.tickets.md` item 9.
- `~/dev/utils/skills/docs/specs/factory-runner.design.md`: the per-repo machine (states, events, the two rules, and the mutant that drops the fresh read), `Repo.tla` in the Appendix, and the Flows section.
- Ticket `fm-0v5.5` and epic `fm-0v5`; tickets fm-0v5.6 to fm-0v5.10 for what is deliberately left to them (`docket show <id>` in the main checkout).
- This repo's `README.md`, `AGENTS.md`, `docs/probes.md` (what `hc send` and `hc events` deliver), `lib/foreman/application.ex`, `lib/foreman/command.ex` (every external command goes through it), `lib/foreman/fsm.ex`, `lib/foreman/build_machine.ex` (generated: states, events, guards and effects as names, `pin/0`, `digest/0`), `lib/foreman/factory_generator.ex`.
- The real shapes the stubs must imitate, read-only: run `python3 ~/dev/utils/skills/skills/dispatch/scripts/go-state.py`, `docket ready --go --json`, `docket coordinator --json`, `docket capacity --json` and `docket pull show <url> --json` in a tracked repo and copy their JSON shapes into fixtures (house rule 9: probe, don't guess); read a real `builds/<ticket>/loop.md` stage log in this repo for the line format; read `.factory/imports/house.yaml` handling in `~/dev/utils/skills/skills/dispatch/scripts/repo_factory.py` for where `x-house` keys live.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.5

## Skills
- `tdd`, red first, highest seam first: the runner against a fake dispatch folder whose commands return recorded exit codes and JSON, in a scratch repo with scratch records, all under a temp directory per test. Seams:
  1. rebuild: from a scratch repo's records (stage log, report and review documents, stub docket and Herdr answers) the runner puts one build at review and another at merge-approval; starting it a second time starts no agent twice and appends no stage-log line (compare `loop.md` before and after);
  2. rebuild hold: records that disagree with no row for it (for example a live reviewer and a verdict already written for the same head) hold that build with cause `rebuild`; nothing is guessed;
  3. the per-repo machine as a pure table: watching, driving, paused, with the pack's events; `DriveOnlyWhenClear` and `NoStepOutsideDriving` as tests over the pure step;
  4. the fresh read: mode, park and coordinator are read again immediately before each claimed step; a test changes one of them between the poll and the step and no step is taken (the pack's mutant);
  5. park and unpark (stub answers) stop claimed steps within one poll and resume them, with a build in a second scratch repo unaffected;
  6. the mode key: no `x-house.runner` key or `watch` means records only; `drive` makes the repo drive by the next poll; `watch` again stops claimed steps by the next poll;
  7. a live repo coordinator (stub `docket coordinator --json`) moves a driving repo to watching within one poll, with no step taken twice;
  8. the digest stop: a live `factory.yaml` whose digest differs from `Foreman.BuildMachine.digest/0` prints one line once, the in-flight build still moves on the compiled machine, and the ready build is not selected;
  9. wakes: a message line on the runner's input triggers a read at once, and the read decides (a message naming a report that is not in the records changes nothing);
  10. the terminal line shapes of decision 16, asserted exactly.
- Time is injected: the poll interval and clock are configuration so tests use a short interval or send the tick themselves. No `Process.sleep` in tests; use `start_supervised!`, monitors and messages.
- You may start scratch Herdr terminals only where a check needs a real one (for example the built release reading a line sent with `hc send`): `hc run --bg --label scratch=1 --label ticket=fm-0v5.5 ...`, and you must kill and remove each. No other child sessions.


## Decisions already made
- One supervisor per tracked repo and one process per build that steps `Foreman.BuildMachine` (decision 27). The per-repo machine is its own small `Foreman.Fsm` table with a pure step. Process names, module layout and the supervisor tree are yours.
- The runner keeps no database and no state file. Everything is rebuilt from the records (decision 8). Never read screen text to decide state (decision 32).
- Effects are data from the table. This ticket supplies the interpreter's seam: a behaviour (or equivalent) that the build process hands each effect name to, with a stub implementation in tests that records calls. The real effect for each row (launching, agents, publish, merge, close-out) belongs to fm-0v5.7 to fm-0v5.10; do not implement them. Where a row's effect has no implementation yet, the runner must not pretend it ran.
- Guards: implement the ones this ticket's behaviour needs, at least `clear` (repo is driving on a fresh read) and `go_unclaimed_slot_free_and_digest_matches`, in a hand-written module that the generated table calls. You may change what the generator emits for guard functions so they delegate to that module, and regenerate; you may not change rows, states, events or their order, and guards with no implementation yet must still fail loudly, not pass.
- Every external command (docket, dispatch scripts, `hc`, git) goes through `Foreman.Command.run/2` with a timeout and its read-only or may-act declaration. Where the scripts and commands live is configuration, so tests point at the fake folder. No home-directory path in a tracked file.
- Tracked repos come from docket's registry (the `ready-repos.py` answer), not a list of the runner's own. In tests that answer is a stub.
- The mode is the `x-house.runner: watch | drive` key in the repo's `.factory/imports/house.yaml`, reread on every poll; a missing file or key means `watch` (decision 35).
- Poll default 60 seconds. Message lines arrive one per line on the runner terminal's standard input (see `docs/probes.md`); a multi-line send arrives split, so each line is handled alone.
- Digest: the live digest is the SHA-256 of the bytes of `factory/factory.yaml` in the skills main checkout's working tree (the live file, unlike the generator which reads the pin). On a difference: one line, in-flight builds continue, nothing new is selected (decision 34). Do not build pin bumping.
- Line shapes (decision 16): `HH:MM:SS <repo> <ticket> <from> → <to> (<reason>)`, `HH:MM:SS <repo> <ticket> HOLD <cause>: <reason>`, `HH:MM:SS <repo> <ticket> AGENT <worker> <address>`.
- Watch lines written to records (`loop_record.py runner`, phase W) are fm-0v5.6; here a watching repo simply takes no claimed step.


## Scope and boundaries
- Allowed: `lib/foreman/` (new modules; `application.ex` for the supervision tree), `lib/foreman/factory_generator.ex` only for how guard functions are emitted, the regenerated `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md` that result, `config/` if needed, `mix.exs`, `test/` (fake dispatch folder, fixtures, scratch repos created under a temp directory per test), `docs/` for the per-repo machine's generated document, `README.md` and `AGENTS.md` for what a reader now needs (how to start it, what it reads, its configuration).
- Off limits: `lib/foreman/fsm.ex` and `lib/foreman/fsm/` (report a needed change instead of making it), `factory.pin`, the rows of the table, `lib/foreman/command.ex` beyond a small fix you report, `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only), `~/.config/foreman`, the `legacy` branch, any push.
- Never against real things: no real `docket park`, `docket unpark`, `docket hold`, `--owner` command, `coordinator-start`, dispatch script with effects, `gh` call or pull request; no scratch repo added to the owner's docket config. Read-only docket and script calls to learn their JSON are fine. The runner you build must not be started against the real tracked repos in this build.
- Sibling build: fm-0v5.3 (model check of the generated table) may run at the same time in its own worktree. It reads the table and adds one line to the `precommit` alias in `mix.exs`; keep your change there small so the two merge cleanly. If you regenerate the table, say so at the top of the report: its model reads the rows, which you must not change.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` set as the README says), and the suite passes twice in a row and once with `--max-cases 1` (no leaked processes, terminals or temp files between tests).
- Each of the ten seams has a test that was seen red first; the report names each test and its red message, and maps acceptance checks 5, 8, 9, 10 and 19 to the tests that show them.
- The built release (not the checkout) starts in a scratch Herdr terminal with no tracked repos configured, prints its start line, handles one message line sent with `hc send`, and is killed and removed; the report quotes what `hc read` showed.
- The report lists every effect and guard name that still has no implementation and which ticket owns it, and says whether the table was regenerated.
- The rows of the generated table are unchanged (regenerating from the pin yields the committed file), and no file under `tickets/` changed.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.5 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-repo-machine. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
