# Brief: fm-0v5.38

## This build
- Ticket: fm-0v5.38
- Coordinator: Herdr terminal t807
- Worktree: ~/dev/utils/foreman-worktrees/fm-0v5.38-settings-guards on feat/fm-0v5.38-settings-guards
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.38-settings-guards
- Base: be58be2bc0e06248394d495b6846870f79db2f7b
- Report: ~/dev/utils/foreman/builds/fm-0v5.38/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
Bring the runner up to the skills factory table at skills commit `03cb231e47213be7c738b73fec8695fcb15d24d2`: bump the pin, regenerate the machine, and code the six new settings guards with their model so the generator check, the model check and `mix precommit` pass.


## Read first
- `tickets/fm-0v5.38.md` in the main checkout (the guard definitions and model changes are under Details).
- `git -C ~/dev/utils/skills diff 06ffe736 03cb231e -- factory/factory.yaml` (the table change: new rows, guards, `check-start` event, `x-house.models`).
- Skills ticket sk-04s.9: `(cd ~/dev/utils/skills && docket show sk-04s.9)` for the Runner.tla notes.
- `lib/foreman/build_guards.ex`, `model/Runner.tla` (invariants near `PublishOnlyReviewedHead`, `VisibleDesignFirst`, `VisibleTriedBeforePublish`), `test/foreman/build_model_tlc_test.exs` (mutants), `lib/foreman/runner/repo_facts.ex` (`needs_review` from `docket repo review-routing --json` near line 85), `lib/foreman/runner/drive.ex` (writer inputs with `install.json`, near lines 1032-1047).
- A past pin bump for shape: `git show 178b427` (pin and regenerated lines only).


## Tickets
fm-0v5.38

## Skills
Use `tdd`: write each failing runner test in `test/foreman/runner_test.exs` first, through the public runner seam the existing tests use (the docket stub in `test/fixtures/runner/`). Use `verify-before-claiming` before the report.


## Decisions already made
- A second copy for a "before" comparison is built outside the worktree (under `/var/tmp/<build name>/` or the build's scratch folder), never under its `.pi/`.
- `factory.pin` becomes exactly `03cb231e47213be7c738b73fec8695fcb15d24d2 69ed32c268b9114a4209926bd6e2b73856e9e5a5b6cca7a784f0e1ad6ef228f5` (the second value is the sha256 of `factory/factory.yaml` at that commit). Then run `mix foreman.factory.generate`; never edit `lib/foreman/build_machine.ex` by hand.
- Guards read `docket repo rules <ticket> --json`, `answer.stages[]` (`applies`, `why.value` of `never` or `risky`). `review_skipped`: stage review applies false. `review_in_effect`: not `review_skipped`. `try_it_skipped` / `try_it_applies`: the same for stage try-it. `design_skipped` / `design_applies`: the same for stage design.
- Fail closed: a missing, failing or malformed rules answer means review runs, try-it runs and design applies. Never skip on unknown.
- "Review required" uses the rules answer when it has a review row; otherwise the existing `docket repo review-routing --json` read, with `needs_review` literally false.
- Model: the skip flags are fixed at Init. `VisibleDesignFirst` accepts picked or designSkipped. `VisibleTriedBeforePublish` accepts tried or tryItSkipped. `PublishOnlyReviewedHead` allows a visible unreviewed head only after a review skip plus try-it, or with review and try-it both skipped. Add or adjust TLC mutants so each loosened invariant still catches its original fault.
- When install was skipped by settings (a `skipped` event row for install and no `install.json`), leave `install.json` out of the writer's inputs; otherwise unchanged.
- The exact `docket repo rules --json` shape: run it in the main checkout (`docket repo rules fm-0v5.38 --json`) and match what it prints; if it differs from the description above, stop and ask the coordinator.


## Scope and boundaries
Touch only: `factory.pin`, the regenerated `lib/foreman/build_machine.ex`, `lib/foreman/build_guards.ex`, `lib/foreman/runner/` files needed for the rules read and the writer inputs, `model/Runner.tla` (and its cfg if needed), `test/`. Leave alone: `settings_refusal` (fm-0v5.31) and the follows marker (fm-40e), every file in the skills repo, dispatch scripts, tickets. No refactors. If the generator or model check wants a change outside this list, stop and ask.


## Browser checks
None.


## Design
None: nothing a user sees changes.


## Done when
- `mix foreman.factory.generate --check` and `mix foreman.model.check` are clean against the new pin.
- New runner tests pass, each seen failing first: visible build with review skipped goes to try-it; review and try-it both skipped goes straight to the pull request; visible build with design skipped starts building; review passed with try-it skipped goes to the pull request; a missing or failed rules answer runs review and try-it; the writer gets no `install.json` when install was skipped.
- Gate: `mix precommit` with `FOREMAN_SKILLS_CHECKOUT=$HOME/dev/utils/skills` and `HOUSE_GUARD_CHECK_FILE=$HOME/dev/utils/skills/pi/house-guard/check-file.py` set. The machine is often loaded and the full suite can take over 40 minutes: pass `--gate-timeout 7200` to `closeout.py gate`. A single 60-second test timeout under load is not a failure of your change; rerun once and say so in the report.
- The report lists what was not verified (a live driven project is not expected).
- After the final commit, record the listed gates for the paths you touched: `(cd ~/dev/utils/foreman && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.38 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/foreman-worktrees/fm-0v5.38-settings-guards. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
