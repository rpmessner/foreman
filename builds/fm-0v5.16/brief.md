# Brief: fm-0v5.16

## This build
- Ticket: fm-0v5.16
- Coordinator: Herdr terminal t5c7
- Worktree: ~/dev/utils/fm-watch-catchup on fix/fm-0v5.16-watch-catchup
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-watch-catchup
- Base: 1556ac50115c54e186af5ce1361bac446a1c6f7f
- Report: ~/dev/utils/foreman/builds/fm-0v5.16/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal

The watcher stops reporting a false disagreement when a coordinator's move from merge-approval to integrate was logged after the merge by the close-out script. Small.


## Read first

- `docket show fm-0v5.16` (the ticket; its Touches list is the scope).
- `lib/foreman/runner/replay.ex`, `stage_input(%{"from" => "merge-approval"} …)` near line 247, and `@approval_reasons`, `inferred/1`, `pull/1`, `head/1` in the same file.
- The real record, read-only: `~/dev/utils/skills/builds/sk-xr6.33/loop.md`, the stage rows at `2026-12-21T02:29:00Z` and the `Runner:` watch lines after them. Copy the rows into a test fixture; never write to that checkout.
- Read-only, to learn which script writes that row and its exact reason text (probe, don't guess): in `~/dev/utils/skills/skills/dispatch/scripts`, grep `closeout.py` and `launch.py` for `merge verified on the base branch`.
- README section "Watch builds and check Phase W".


## Tickets
fm-0v5.16

## Skills

Use `tdd`. One seam, the replay of a stage log into watch lines (the existing watcher tests in `test/foreman/runner_test.exs` and any replay tests):

1. red: a fixture made from the sk-xr6.33 rows produces `agree: false` at merge-approval → integrate today; green: it agrees, and the watch line's facts carry the inferred-input marker (`input inferred from coordinator destination`, the same marker `inferred/1` adds) plus a fact naming the catch-up row;
2. a catch-up row whose pull request differs from the published one stays `approval head unrecoverable` and disagrees;
3. a row logged by `closeout.py approved` behaves exactly as before (not marked inferred).

Then `verify-before-claiming` and `code-review` on your own diff.


## Decisions already made

- The approved head for the catch-up row is the published head. The house merge guard only lets the pinned merge through with docket's approval, and the script verified the merge on the base, so this is an inference; that is why the line is marked inferred and counted on the tally's inferred line.
- Match the script's exact reason string and require the same pull request URL as the publish row. No looser match.
- No call to the forge or to `docket pull show` for a closed pull request: it returns `closed`.
- The baseline rule stays as built: builds already in flight are followed from their next stage change and never count toward the 10.


## Scope and boundaries

Only `lib/foreman/runner/replay.ex`, its tests and fixtures, and one README sentence saying which builds the watcher follows (in flight: from their next change; only builds seen from select count toward the 10). Do not touch the table, `factory.pin`, generated files, guards, drive code or `tickets/`. A sibling build, `fm-0v5.7` (branch `feat/fm-0v5.7-drive`), is in review and changes `lib/foreman/runner/{drive,integration,build,repo,records,commands}.ex` and `test/foreman/runner_test.exs`; keep your test additions in one contiguous block to make the merge easy. `fm-0v5.15` is prepared and will change `lib/foreman/tally.ex`. Do not restart or touch the running watcher terminal `foreman-watch`.


## Browser checks

None.


## Design

None: nothing a user sees changes.


## Done when

- The three tests above were seen red (1) or pinned (2, 3) and pass.
- The report shows the before and after watch line for the fixture.
- Gate: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.16 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/fm-watch-catchup. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
