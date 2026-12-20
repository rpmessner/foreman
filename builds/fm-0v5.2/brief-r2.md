# Brief: fm-0v5.2

## This build
- Ticket: fm-0v5.2
- Coordinator: Herdr terminal t31k
- Worktree: ~/dev/utils/fm-generated-machine on feat/fm-0v5.2-generated-machine
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-generated-machine
- Base: c6ebdb99d706882426200a3963bffc191af71d78
- Report: ~/dev/utils/foreman/builds/fm-0v5.2/report-r2.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The runner's per-build machine is generated, not hand-written. A mix task reads the `x-runner` rows of `factory/factory.yaml` at a pinned skills commit and writes the Elixir table (a `Foreman.Fsm` machine) carrying the blueprint digest. The golden matrix and Mermaid for that machine are committed. `mix precommit` regenerates the table and fails on any difference, and runs skills' own `scripts/check_factory.py` on the pinned factory, so the runner and skills agree on what is valid.


## This round
The owner answered question fm-q-d1ef0e1dcc613215: extend the state machine helper in this build. One pull request carries the helper changes and the generator. Your blocker report was checked against the compiler and the pinned rows and accepted; build on it. `lib/foreman/fsm.ex` and `lib/foreman/fsm/` are now in scope for exactly the changes under Decisions. Write this round's report to the new report path.


## Read first
- `~/dev/utils/skills/docs/specs/factory-runner.md`: decisions 12, 13, 14 and 20 (the per-build machine and its rows), acceptance checks 1 and 2, the verification plan's generator seam (golden files), and "Ask-first boundaries". Breakdown: `factory-runner.tickets.md` item 6. Pack: `factory-runner.design.md`.
- Ticket `fm-0v5.2` and epic `fm-0v5` (`docket show <id>` in the main checkout).
- `~/dev/utils/skills/factory/factory.yaml`, the `x-runner` key (merged in skills pull request 246, commit `82c2f470fbc7cfda7088d7bba3d2c1c4e6a0656b`), and `~/dev/utils/skills/scripts/check_factory.py` with its tests, for the row shape and the house rules it already enforces. Read at that commit with `git -C <skills checkout> show <sha>:<path>`; the skills working tree has unrelated local edits.
- This repo's `AGENTS.md`, `README.md`, `lib/foreman/fsm.ex`, `lib/foreman/fsm/` (compiler, renderer, runtime) and `lib/mix/tasks/foreman.fsm.docs.ex` for how a machine is declared, coverage-checked and rendered to Mermaid and a matrix.
- `~/dev/AGENTS.md` (Elixir house rules; state machine skeleton).


## Tickets
fm-0v5.2

## Skills
- `tdd`, red first, at these seams:
  1. the generator as a pure function: factory text in, generated Elixir source and digest out. The same input gives byte-identical output;
  2. the compare step: a committed table that differs from a fresh generation fails with a message naming the file and how to regenerate;
  3. the factory check on a copy of the pinned `factory.yaml` in a temp directory: removing an edge, adding a row across stages with no edge, and leaving a state with no stage each fail with a message that names it (these messages come from skills' `check_factory.py`; assert on them, do not reimplement the rules);
  4. removing one row from the generated table fails compilation with the `Foreman.Fsm` coverage check;
  5. the digest in the generated table equals the digest of the pinned blueprint.
- Helper seams this round, red first, with small hand-written machines in tests (not the generated one): a data destination inside its declared list moves there; one outside the list is reported as a failure; a row whose guard list has one failing guard falls through; row notes appear in the rendered matrix or Mermaid.
- No `Process.sleep` in tests. No child sessions are needed; do not start any.


## Decisions already made
- Owner pick (fm-q-d1ef0e1dcc613215): extend `Foreman.Fsm` so the blueprint rows are expressed as written. Three additions, each general and small, each with its own red-first tests at the helper's public surface:
  1. a destination read from data, limited to a declared list of allowed states, so compile-time checks, the matrix and the Mermaid still enumerate where it can go (`return_to` for rows 15, 16 and 39; `target` for row 37, constrained by its guard). A value outside the declared list is a failure the step reports as data, never a silent move;
  2. a list of guards on one row, all of which must pass;
  3. row notes carried through to the table and the renderer (`via`, `reenter`), with no behaviour of their own.
- Existing machines and tests of the helper keep working unchanged: these are additions, not a change to current syntax or results.
- Already settled by the spec, do not re-ask: `runner` events are claimed; `agent`, `owner` and `world` events are observed, and the row keeps its actor name (decision 20: claimed events name their actor). A state and event pair with no blueprint row is spec row 35: an observed fact with no row moves to `held` from any state but `waiting` and the end states. Generate those fallbacks from that rule and mark them as generated from row 35, not as blueprint rows. A claimed event with no row, and any event in `waiting` or an end state with no row, is invalid or ignored as the helper already allows; say in the report which you chose and why. A guarded-only pair falls back the same way.
- Do not change the blueprint or the pinned rows. If a row still cannot be expressed after these three additions, stop and report that row.
- The pin is skills commit `82c2f470fbc7cfda7088d7bba3d2c1c4e6a0656b` (the merge of the `x-runner` rows). Record the pin and its digest in one small tracked file in this repo; bumping the pin is a one-line change plus a regeneration.
- The blueprint digest is the SHA-256 of the bytes of `factory/factory.yaml` at the pinned commit, written as lowercase hex (you computed `46ff9cc38ef56aeccc40a49d29c1a4561d92bf0c84da92c99dc649477b812bbd`). The generated module exposes it (the runtime comparison with the live file is decision 34 and belongs to a later ticket; do not build it).
- The generator and the gate read the factory with `git show <pin>:factory/factory.yaml` from a skills checkout, never from that checkout's working tree. The checkout's location is configuration; your proposed required `FOREMAN_SKILLS_CHECKOUT` environment variable is accepted. No home-directory path goes in a tracked file. If the checkout or the pinned commit cannot be found, the gate fails with a message that says what to set; it never passes by skipping.
- Guards and effects are names only in the generated table; their code arrives with fm-0v5.5 and later. Generate what `Foreman.Fsm` needs to compile and check coverage, with no behaviour behind the names yet.
- The generated file is committed and marked as generated at its top (pin, digest, "do not edit; run the mix task"). Regeneration must be deterministic: no timestamps, stable ordering in blueprint order.
- The golden matrix and Mermaid come from the existing renderer; committed where the existing docs task puts machine documents, and the gate compares them too.
- Parsing YAML: your proposal is accepted: the pinned checker's standard-library parser through a small JSON adapter, no new dependency.
- The model check (TLC, decision 15) is fm-0v5.3, not this build.


## Scope and boundaries
- Allowed: `lib/mix/tasks/` (the generator task), `lib/foreman/` (the generated machine module and small helpers), the pin file, `mix.exs` (precommit alias), `test/`, `docs/` for the golden matrix and Mermaid, and `README.md`/`AGENTS.md` for the few lines a reader needs (how to regenerate, how to bump the pin, what to set for the skills checkout).
- Also allowed this round: `lib/foreman/fsm.ex`, `lib/foreman/fsm/` and their tests, for the three additions under Decisions only; the helper's moduledoc and `lib/mix/tasks/foreman.fsm.docs.ex` where the additions need them.
- Off limits: any other change to the helper, `lib/foreman/command.ex`, `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only: no edits, no checkouts that move their HEAD, no worktrees in them), `~/.config/foreman`, the `legacy` branch, any push.
- No sibling builds are running in this repo. fm-0v5.3 (model check) and fm-0v5.5 build on this table next: keep the generated module's public surface small and stable (the machine, the pin, the digest).


## Browser checks
None


## Design
None: nothing a user sees changes

## Done when
- `mix precommit` passes with zero compile warnings; it includes the regenerate-and-compare step for the table, the matrix and the Mermaid, and the run of skills' `check_factory.py` on the pinned factory.
- Running the generator on a clean checkout changes no file (`git status --short` is empty afterwards).
- Each of the five generator seams and each of the three helper additions has a test that was seen red first; the report names each test and its red message. The existing helper tests pass unchanged.
- The report states the pin, the digest, how the skills checkout is located, and how each kind of blueprint row maps to the helper (sources, data destinations, guard lists, notes, row 35 fallbacks).
- No file under `tickets/` changed.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.2 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-generated-machine. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
