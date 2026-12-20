# Brief: fm-0v5.3

## This build
- Ticket: fm-0v5.3
- Coordinator: Herdr terminal t31k
- Worktree: ~/dev/utils/fm-model-check on feat/fm-0v5.3-model-check
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-model-check
- Base: 7836fb9c3bfbbe3bb065ba155a5bc51a8454f858
- Report: ~/dev/utils/foreman/builds/fm-0v5.3/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The generated per-build table (`Foreman.BuildMachine`) is model-checked. A TLA+ model whose transition rows are generated from that table is checked with TLC against the six rules in the owner's words, all six hold, and for each rule a mutant of the table is caught. The check runs in `mix precommit`. The merge-approval verify skill in skills is rerun and its result recorded.


## Read first
- `~/dev/utils/skills/docs/specs/factory-runner.md`: decisions 14, 15 and 20 (rows and the six rules, with the list of what is checked by unit tests and not by the model), acceptance check 3, the verification plan. Breakdown: `factory-runner.tickets.md` item 7.
- `~/dev/utils/skills/docs/specs/factory-runner.design.md`: the State section (rules table with each mutant and its shortest path, "Model files and rerun") and the Appendix, which holds `Runner.tla`, `Runner.cfg` and the view in full. That model was written by hand from the spec rows; yours takes its rows from the generated table.
- `~/dev/utils/skills/.claude/skills/verify-factory-stage-log/` (the "same kind of check" decision 15 names: `check.py`, `tables.py`, `mutants.py`, how it finds and runs TLC) and `~/dev/utils/skills/.claude/skills/verify-merge-approval/SKILL.md`. Read-only.
- Ticket `fm-0v5.3` and epic `fm-0v5` (`docket show <id>` in the main checkout).
- This repo's `README.md`, `AGENTS.md`, `lib/foreman/build_machine.ex` (generated, merged in fm-0v5.2), `lib/foreman/factory_generator.ex`, `lib/foreman/factory_snapshot.ex`, `lib/mix/tasks/foreman.factory.generate.ex`, `docs/machines/build_machine.md`, and `lib/foreman/fsm.ex` (`__fsm__/1` gives rows, choices, sources and notes).
- `~/dev/AGENTS.md` (Elixir house rules).


## Tickets
fm-0v5.3

## Skills
- `tdd`, red first, at these seams:
  1. the model generator as a pure function: the machine's rows in, TLA+ text out, byte-identical for the same input;
  2. the check on the real table: TLC reports that all six rules hold (and no deadlock, as the pack's run did);
  3. one test per mutant: no Approve guard on merge, a visible change skipping design, a visible change skipping try-it, a head change at merge-approval kept without review, report straight to publish, select without Go. Each must be reported as breaking its own rule by name;
  4. a stale committed model (if you commit the generated model) or an unavailable TLC fails the gate with a message that says what to do; it never passes by skipping.
- A mutant is a change to the table's rows applied in the test or the generator's input, never an edit to the committed table.
- No `Process.sleep`. No child sessions are needed; do not start any.


## Decisions already made
- The transition rows of the model come from `Foreman.BuildMachine` (through `__fsm__/1` or the same parsed rows the generator uses), not from a hand copy. What stays hand-written is only what the table cannot carry: the model's variables (for example Go, the current head, the approved head, the reviewed head, visible, picked, tried), the meaning of each named guard in terms of those variables, what each event does to them, and the six rules. Keep that hand-written part small, in one place, and keyed by guard and event name so a new name in the table with no meaning in the model fails the check with a message naming it.
- The six rules use the pack's names: `NoBuildWithoutGo`, `StepsFollowBlueprint`, `MergeOnlyApprovedHead`, `PublishOnlyReviewedHead`, `VisibleDesignFirst`, `VisibleTriedBeforePublish`. `StepsFollowBlueprint` needs the blueprint's stage edges and each state's stage; read them from the pinned factory through the existing snapshot code, not from a hand copy.
- A rule that does not hold on the real generated table is a finding about the table or the blueprint, not something to fix by weakening the rule or the model. Stop and report it with TLC's shortest path.
- The rows generated from spec row 35 (observed fact with no row moves to `held`) and the data destinations (`return_to`, `target`) are part of the table and must be in the model. One known question to answer in the report, not to fix: in `held`, an unexpected observed fact runs the hold effects again.
- TLC needs Java. Find how the skills verify skill and `skills/statechart` obtain and run TLC and reuse that tool from the skills checkout named by `FOREMAN_SKILLS_CHECKOUT`, or state in the report why another way is sounder. No downloaded jar is committed to this repo, and no network is used by the gate.
- The gate step is added to `mix precommit` (spec decision 14). Keep the run bounded as the pack did (at most 3 heads); it should finish in well under a minute.
- The merge-approval rerun: from the skills checkout, read-only, run `python3 .claude/skills/verify-merge-approval/check.py` and record its exit code and last line. The runner has no merge step of its own yet (that arrives with fm-0v5.7, through `Foreman.Command`, whose test already shows the real hook refusing an unapproved merge). Say in the report exactly what was rerun and what part of "against the runner" has to wait for fm-0v5.7; do not build a merge step here.


## Scope and boundaries
- Allowed: a mix task and small modules under `lib/` for generating and running the model, the hand-written model fragment and its config (a new folder such as `model/` or `priv/`), `test/`, `mix.exs` (precommit alias), `docs/` for a committed result or chart if useful, and `README.md`/`AGENTS.md` for the few lines a reader needs (how to run the check, what it needs installed).
- Off limits: `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md` (generated; leave the table alone), `factory.pin`, the generator's output for the table, `lib/foreman/fsm.ex` and `lib/foreman/fsm/`, `lib/foreman/command.ex`, `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only: no edits, no checkouts that move their HEAD, no worktrees in them), `~/.config/foreman`, the `legacy` branch, any push.
- Sibling build: fm-0v5.5 (rebuild from records, the per-repo machine and the waits) may run at the same time in its own worktree. It may add guard implementations beside the generated table and will also add a line to the `precommit` alias in `mix.exs`; keep your change there to one added line so the two merge cleanly. Do not depend on its work.


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes with zero compile warnings and includes the model check; with `FOREMAN_SKILLS_CHECKOUT` set as the README says.
- All six rules hold on the generated table, with the TLC state and step counts in the report.
- Each of the six mutants is caught, and the report gives for each the rule it broke and the length of TLC's shortest path.
- Each seam's test was seen red first; the report names each test and its red message.
- The report states how TLC is located and run, what is hand-written in the model, the merge-approval rerun's command, exit code and output line, and what remains for fm-0v5.7.
- `lib/foreman/build_machine.ex`, `docs/machines/build_machine.md` and everything under `tickets/` are unchanged.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.3 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-model-check. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
