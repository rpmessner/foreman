# Brief: fm-0v5.26

## This build
- Ticket: fm-0v5.26
- Coordinator: Herdr terminal t5cj
- Worktree: ~/dev/utils/foreman-worktrees/fm-0v5.26-bug-dedupe on fix/fm-0v5.26-bug-dedupe
- Main checkout (ticket repo): ~/dev/utils/foreman
- Build name (launch owner): fm-0v5.26-bug-dedupe
- Base: 55a2c3612c206c074df34b39e7cf68032bf28de2
- Report: ~/dev/utils/foreman/builds/fm-0v5.26/report.md
- Test-session model: openai-codex/gpt-6.2-sol

## Goal
The watcher recognises a disagreement bug it already filed even after someone retitles or closes it, so the same build and stage change is never filed twice. A different stage change, or the same change number on another ticket, still files its own bug.


## Read first
- Ticket `fm-0v5.26` (`docket show fm-0v5.26` in the main checkout).
- `lib/foreman/runner/disagreement.ex` (the exact-title match), `priv/watch_disagreement.txt` (the bug body template), `lib/foreman/runner/watch.ex` (where `Disagreement.file/6` is called and where `tickets` comes from), and the watch tests in `test/foreman/runner_test.exs` (around the test that a real disagreement files one bug).
- What happened, read-only in `~/dev/utils/skills`: `docket show sk-xki` (retitled) and `docket show sk-1mn` (the refile), both for `sk-xr6.88` stage change 7.
- Probe, don't guess (house rule 9): in a scratch docket repo, see exactly what the ticket read the watcher already uses returns for a bug (is `body` present, is `discovered_from` kept after a retitle and after a close) before choosing the key.
- `~/dev/AGENTS.md` (Elixir house rules).


## Tickets
fm-0v5.26

## Skills
- `tdd`, red first, through the watcher in a scratch repo:
  1. a disagreement files one bug; retitle that bug; further polls and a watcher restart file nothing more for that build and stage change (red today: a second bug);
  2. the same after the bug is closed;
  3. a later stage change of the same build that disagrees still files its own bug;
  4. a bug with the same change number discovered from a different ticket does not suppress filing;
  5. a bug filed before this change (old body, exact generated title) still counts as filed.
- No child sessions except scratch Herdr terminals where a check needs a real one (`hc run --bg --label scratch=1 --label ticket=fm-0v5.26 ...`, killed and removed after). No `Process.sleep` in tests.


## Decisions already made
- Key on `discovered_from` plus a stable marker for the stage change (ticket, stage-log index, `entry_at`) written into the bug body by the template; keep the exact-title match as a fallback for older bugs. No new store, no change to `loop.md` records.
- If the ticket read the watcher uses does not include the body, prefer one extra verified docket read only when a disagreement has no title match, not a body read for every ticket on every poll. If no offline docket read exposes the body, stop and report it; do not invent a key.
- The marker is one plain line a person can read; it must keep the body's seven approval headings valid for `docket check`.
- Do not start a runner or watcher against any tracked repo. Scratch repos only.


## Scope and boundaries
- Allowed: `lib/foreman/runner/disagreement.ex`; `priv/watch_disagreement.txt`; `lib/foreman/runner/watch.ex` and `commands.ex` only as far as the ticket read needs; tests and fixtures; `README.md` one sentence in the Phase W section if behaviour a reader relies on changes.
- Off limits: `factory.pin` and generated files; `lib/foreman/runner/replay.ex`, `digest.ex`, `drive.ex`, `records.ex`, `hold.ex`; `lib/foreman/tally.ex`; `model/`; `tickets/`; `docket.toml`; the skills, docket and dotfiles repos (read-only); any push; any `gh` call; any docket write outside a scratch repo.


## Browser checks
None


## Design
None: nothing a user sees changes.


## Done when
- `mix precommit` passes with zero compile warnings (with `FOREMAN_SKILLS_CHECKOUT` and `HOUSE_GUARD_CHECK_FILE` set as the README says).
- Each of the five seams has a test; seams 1 and 2 seen red first, with the red message in the report.
- The report shows the real docket output the key is read from and one generated bug body.
- The parallel suite and the serial suite pass on the final tip. No file under `tickets/` changed. The report ends with a "Not verified" section, even if empty.
- Gate, from the worktree root: `mix precommit`
- After the final commit, record the listed gates for the paths you touched: `(cd "~/dev/utils/foreman" && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.26 --gate '<command>')`. Repeat `--gate` in order, one per command, no secrets. It runs in ~/dev/utils/foreman-worktrees/fm-0v5.26-bug-dedupe. Report the exact command list and passing HEAD. If a gate fails, fix it and repeat at the new HEAD.
