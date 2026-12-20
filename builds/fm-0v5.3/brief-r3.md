# Brief: fm-0v5.3

## This build
- Ticket: fm-0v5.3
- Coordinator: Herdr terminal t4dz
- Worktree: ~/dev/utils/fm-model-check on feat/fm-0v5.3-model-check
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-model-check
- Base: 7836fb9c3bfbbe3bb065ba155a5bc51a8454f858
- Report: ~/dev/utils/foreman/builds/fm-0v5.3/report-r3.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The generated per-build table (`Foreman.BuildMachine`) is model-checked. A TLA+ model whose transition rows are generated from that table is checked with TLC against the six rules in the owner's words, all six hold, and for each rule a mutant of the table is caught. The check runs in `mix precommit`. The merge-approval verify skill in skills is rerun and its result recorded.


## This round
Your second finding was accepted, and the owner has now decided the final rule (question fm-q-b0f991ac71a0aa4f, replacing the earlier pick): recovery resumes only at the interrupted state. If the next step really happened, the records show it and the normal row moves the build on at the next read. Encode that as the meaning of `return_to_or_edge` in the model, then finish the ticket: all six rules on the real table, the mutants, the unavailable-TLC seam, the precommit step and the merge-approval rerun. Your round 1 and round 2 work is committed on your branch as two work-in-progress commits by the coordinator (`1b705d2`, `54aee86`); build on them and clean up as you see fit in new commits. Write this round's report to the new report path.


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
- Owner pick (fm-q-b0f991ac71a0aa4f), the meaning of row 37's guard `return_to_or_edge` in the model: a recovery resume is a step only when `target` equals the hold's `return_to`. No other target is allowed, whatever the blueprint edges are. The stage-wide witness code from round 2 is no longer the rule; keep it only as far as a mutant needs it.
- The table still lists a wider set of possible destinations for row 37 (`{:data, :target, [...]}`); that is the declared domain, and the guard narrows it. Do not edit the table or the pin. Skills will update the spec text and the row's comment, and may narrow or rename the row, under its own ticket; a later pin bump that changes a guard or event name must fail your name check loudly.
- Two regression mutants for the findings, in addition to the ticket's six: (7) `return_to_or_edge` meaning "any state one blueprint edge away" must break `VisibleDesignFirst` (your 4-step trace); (8) the meaning "one edge on where a normal row from the interrupted stage passes its guards" must break `VisibleDesignFirst` (your 6-step trace). Report each one's rule and shortest path. Also report, from TLC, whether mutant 7 or 8 can break `PublishOnlyReviewedHead` or `VisibleTriedBeforePublish`; a yes or no for each is enough.
- If any rule still fails on the real table with the owner's meaning in place, stop again and report it with TLC's shortest path; do not weaken a rule or the model.
- The transition rows of the model come from `Foreman.BuildMachine` (through `__fsm__/1` or the same parsed rows the generator uses), not from a hand copy. What stays hand-written is only what the table cannot carry: the model's variables, the meaning of each named guard in terms of those variables, what each event does to them, and the six rules. Keep that hand-written part small, in one place, and keyed by guard and event name so a new name in the table with no meaning in the model fails the check with a message naming it.
- The six rules use the pack's names: `NoBuildWithoutGo`, `StepsFollowBlueprint`, `MergeOnlyApprovedHead`, `PublishOnlyReviewedHead`, `VisibleDesignFirst`, `VisibleTriedBeforePublish`. `StepsFollowBlueprint` needs the blueprint's stage edges and each state's stage; read them from the pinned factory through the existing snapshot code, not from a hand copy.
- The rows generated from spec row 35 and the data destinations (`return_to`, `target`) are part of the table and must be in the model. The known question about `held` (an unexpected observed fact runs the hold effects again) is confirmed and belongs to fm-0v5.9; no change here.
- TLC: your way of locating it is accepted (the mise tool IDs skills' stage-log checker uses, no install and no network at gate time). Harden it for landing: a missing Java or jar fails the gate with a message that says what to install or set; it never passes by skipping. No jar is committed.
- The gate step is added to `mix precommit` (spec decision 14). Keep the run bounded as the pack did (at most 3 heads); it should finish in well under a minute.
- The merge-approval rerun: from the skills checkout, read-only, run `python3 .claude/skills/verify-merge-approval/check.py` and record its exit code and last line. The runner has no merge step of its own yet (fm-0v5.7). Say in the report exactly what was rerun and what waits for fm-0v5.7; do not build a merge step here.


## Scope and boundaries
- Allowed: a mix task and small modules under `lib/` for generating and running the model, the hand-written model fragment and its config (a new folder such as `model/` or `priv/`), `test/`, `mix.exs` (precommit alias), `docs/` for a committed result or chart if useful, and `README.md`/`AGENTS.md` for the few lines a reader needs (how to run the check, what it needs installed).
- Off limits: `lib/foreman/build_machine.ex` and `docs/machines/build_machine.md` (generated; leave the table alone), `factory.pin`, the generator's output for the table, `lib/foreman/fsm.ex` and `lib/foreman/fsm/`, `lib/foreman/command.ex`, `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only: no edits, no checkouts that move their HEAD, no worktrees in them), `~/.config/foreman`, the `legacy` branch, any push.
- Sibling build: fm-0v5.5 (rebuild from records, the per-repo machine and the waits) may run at the same time in its own worktree. It may add guard implementations beside the generated table and will also add a line to the `precommit` alias in `mix.exs`; keep your change there to one added line so the two merge cleanly. Do not depend on its work.


## Browser checks
None


## Design
None: nothing a user sees changes

## Done when
- `mix precommit` passes with zero compile warnings and includes the model check, with `FOREMAN_SKILLS_CHECKOUT` set as the README says.
- All six rules hold on the generated table with the owner's recovery meaning, with the TLC state and step counts in the report.
- Each of the six ticket mutants and the two recovery mutants is caught, and the report gives for each the rule it broke and the length of TLC's shortest path.
- Each seam's test was seen red first; the report names each test and its red message.
- The report states how TLC is located and run, what is hand-written in the model, the merge-approval rerun's command, exit code and output line, and what remains for fm-0v5.7.
- `lib/foreman/build_machine.ex`, `docs/machines/build_machine.md`, `factory.pin` and everything under `tickets/` are unchanged by your commits.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.3 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-model-check. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
