# Brief: fm-2hj

## This build
- Ticket: fm-2hj
- Coordinator: Herdr terminal t807
- Worktree: ~/dev/utils/foreman-worktrees/fm-2hj-read-factory on feat/fm-2hj-read-factory
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-2hj-read-factory
- Base: be58be2bc0e06248394d495b6846870f79db2f7b
- Report: ~/dev/utils/foreman/builds/fm-2hj/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
First slice of fm-2hj only: foreman can read a plain Open Factory Spec 0.2.0 factory folder, validate it, and report every reference it cannot resolve. Checklist item 1 of the ticket ("Reads and validates `factory.yaml`, the worker files and imports, and reports any reference it can't resolve"). No agents are started and nothing is run in this slice.


## Read first
- `tickets/fm-2hj.md` in the main checkout: the whole ticket, especially "What it does not do".
- The spec, checked out at the pinned commit (read-only, outside the worktree): `/var/tmp/ofs/open-factory-spec/SPEC.md`, `docs/factory.md`, `docs/blueprints.md`, `docs/workers.md`, and `schemas/*.json`.
- `~/dev/utils/skills/factory/schemas/PROVENANCE.md` for how the schemas are vendored and pinned (commit `131a6e04ef01c287967a0470a55a9cf48b05b907`, MIT).
- This repo's `AGENTS.md`/`CLAUDE.md` and `mix.exs`.


## Tickets
fm-2hj

## Skills
Use `tdd` at one public seam: a function that takes a factory folder path and returns either the loaded factory or a list of problems, plus the command that prints them. Fixtures are small factory folders under `test/fixtures/`. Use `codebase-design` for the module's interface (one deep module, small surface) and `verify-before-claiming` before the report.


## Decisions already made
- A second copy for a "before" comparison is built outside the worktree (under `/var/tmp/<build name>/` or the build's scratch folder), never under its `.pi/`.
- New code goes in a new namespace of its own (suggest `Foreman.Factory.Spec` or similar; pick a name that does not collide with the existing `Foreman.Factory*` generator modules). It must not call, import or depend on any existing `Foreman.Runner*`, `Foreman.BuildMachine`, `Foreman.BuildGuards`, generator or tally module, and must not call Python or any dispatch script. The old runner is deleted in a later slice; do not touch or delete it now.
- Parse YAML and Markdown frontmatter in Elixir. Dependencies `yaml_elixir` and one JSON Schema library that supports Draft 2020-12 (check `jsv`) are approved if needed; confirm the library really validates 2020-12 with `$ref` across the four schema files before relying on it. Any other new dependency: ask first.
- Vendor the OFS schemas you need byte-identical from `/var/tmp/ofs/open-factory-spec/schemas/` into `priv/` with a short provenance file (source, version 0.2.0, pinned commit, MIT). Add the MIT notice where the repo keeps third-party notices, or create `THIRD_PARTY_NOTICES.md`.
- Validation is two layers: schema validation of each file, then reference checks the schema cannot express. Reference checks at least: a stage or blueprint `worker` with no worker definition; a `to` naming a stage that does not exist (`end` is valid); a `prompt.file` that does not exist; an `extends` or `alias/name` reference whose import alias is not declared; a declared import that cannot be found locally. Remote imports are not fetched in this slice: report them as unresolved with a clear message, do not go to the network.
- `x-` keys are allowed by the spec and are ignored by this code; nothing may read flow from an `x-` key.
- A blueprint is optional: a factory without one is valid.
- Every problem is reported in one run (do not stop at the first), each with the file, the location inside it and one plain sentence.
- A command prints the result: `foreman check <factory folder>` in the release and an equivalent mix task. Exit 0 when valid, non-zero with the list when not. If wiring a release command conflicts with the existing CLI entry point, add the mix task only and say so in the report.


## Scope and boundaries
Touch only: the new module(s) and their tests and fixtures, `priv/` schemas and provenance, `mix.exs` and `mix.lock` for the approved dependencies, the notices file, and the CLI entry needed for the command. Leave alone: everything under `lib/foreman/runner*`, the generator, `factory.pin`, `model/`, the existing tests, `docs/machines/`, every other repo. Do not run the skills factory folder through any old code path. If the spec is ambiguous about something this slice must decide, stop and ask the coordinator with the section number.


## Browser checks
None.


## Design
None: nothing a user sees changes.


## Done when
- New tests pass, each seen failing first: a valid minimal factory with no blueprint; a valid factory with a blueprint, two workers and a gate (use the example in `docs/blueprints.md` as the basis); one fixture per reference problem listed above; a file that breaks the schema; several problems in one folder all reported together.
- The command run on the valid fixture exits 0, and on a broken fixture prints each problem and exits non-zero; paste both outputs in the report.
- Also run the command on `~/dev/utils/skills/factory` (read-only) and paste what it reports. That folder is today's long factory and may report problems; do not fix them, just report.
- Gate: `mix precommit` with `FOREMAN_SKILLS_CHECKOUT=$HOME/dev/utils/skills` and `HOUSE_GUARD_CHECK_FILE=$HOME/dev/utils/skills/pi/house-guard/check-file.py` set. The machine is often loaded and the suite can take over 40 minutes: pass `--gate-timeout 7200` to `closeout.py gate`. A single 60-second timeout in an existing runner test under load is not caused by this change; rerun once and say so.
- The report lists what was not verified and every place the spec left a choice to you, with the choice you made.
- After the final commit, record the listed gates for the paths you touched: `(cd ~/dev/utils/foreman && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-2hj --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/foreman-worktrees/fm-2hj-read-factory. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
