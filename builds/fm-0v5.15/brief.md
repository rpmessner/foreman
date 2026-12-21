# Brief: fm-0v5.15

## This build
- Ticket: fm-0v5.15
- Coordinator: Herdr terminal t5c7
- Worktree: ~/dev/utils/fm-tally-source on chore/fm-0v5.15-tally-source
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-tally-source
- Base: 75905fc7a14b8b25b6a8370908a893f929991f61
- Report: ~/dev/utils/foreman/builds/fm-0v5.15/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
`foreman tally` takes the phase W numbers from skills' own tally script, so the bar has one source. The script now reports them as JSON; foreman's local copies of those rollups go away. The inferred-input line stays computed here, because the script does not report it.


## Read first
- `lib/foreman/tally.ex`, `test/foreman/tally_test.exs`, `lib/foreman/runner/commands.ex` (`tally/3`), `lib/foreman/runner/history.ex`, `README.md` (the Phase W section).
- In `~/dev/utils/skills` (read-only): `python3 skills/dispatch/scripts/loop_record.py tally --help`, the `phase_w` part of `loop_record.py`, and its tests; run `tally --json` on fixture loops and copy the real JSON shape into the test fixtures (house rule 9: probe, don't guess).
- Tickets `fm-0v5.15` and `fm-0v5.6`, and `builds/fm-0v5.6/report.md` and `report-r2.md` in the main checkout.


## Tickets
fm-0v5.15

## Skills
- `tdd`, red first. Seams: (1) `Foreman.Tally.run/2` reads `phase_w.followed_builds`, `phase_w.agreed_streak`, `phase_w.bar_met`, `phase_w.last5.reviews.{entries,missing_or_repeated_entries,same_second_exits,violations}` and `phase_w.last5.events.{recovery,fallback,hold}` from `loop_record.py tally --json` and prints the same lines as today; (2) no `phase_w` key prints zeros and `Phase W bar: not met`; (3) a script failure or malformed JSON exits non-zero with a message, never a made-up bar; (4) the inferred-input line is unchanged.
- Compare the script's numbers with foreman's current ones on the existing fixtures before deleting anything. If they differ on any fixture (for example how a partway build or a reset is counted), stop and report the case; do not paper over it.
- No child sessions beyond a scratch terminal for the built release if needed: `hc run --bg --label scratch=1 --label ticket=fm-0v5.15 ...`, killed and removed after.


## Decisions already made
- The script is the source for the bar. Foreman keeps only the printing and the inferred-input count.
- Keep the human-readable summary the script prints today at the top of the output; if `--json` replaces it, run what is needed to keep both, or print the same facts from the JSON, and say which.
- The test stub for `loop_record.py` returns recorded JSON taken from the real script.


## Scope and boundaries
- Allowed: `lib/foreman/tally.ex`, `lib/foreman/runner/commands.ex` for the `--json` call, `test/`, `README.md` for one sentence if the source of the numbers is stated there.
- Off limits: the watcher (`watch.ex`, `replay.ex`, `disagreement.ex`), the table, `factory.pin`, `model/`, `tickets/`, `docket.toml`, the skills, docket and dotfiles repos (read-only), any push. Do not run tally with writes or start the runner against real repos; read-only `foreman tally` against a real checkout is fine.
- Sibling builds that may run at the same time: fm-0v5.14 (pin bump: `factory.pin`, generated table, guards, model, `replay.ex`) and fm-0v5.7 (the drive happy path, across `lib/foreman/runner/`).


## Browser checks
None


## Design
None: nothing a user sees changes


## Done when
- `mix precommit` passes with zero warnings.
- The built release's `foreman tally` on a scratch repo with ten fixture builds prints the same bar lines as `builds/fm-0v5.6/report-r2.md` shows, and on a repo with no watch lines prints zeros and bar not met; the report quotes both.
- The report says which local rollups were deleted and confirms the comparison found no difference, or lists the differences.
- No file under `tickets/` changed.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.15 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-tally-source. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
