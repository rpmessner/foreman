---
id: fm-0v5.30
title: "Bump the blueprint pin and act on typed owner abandonment"
type: task
status: closed
priority: 0
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-23
closed: 2026-12-23
close_reason: "Merged PR 35 at a6a47f3: pin f842e27 (digest f409a4d5, equal to the live skills factory.yaml); row 34 guard pending_abandon_for_current_build wired from go-state pending_abandons with re-read before end, one retire, verified retirement, then abandon-outcome confirmed handled in docket; model rule added; watch replay agrees with a recorded abandon. 6 abandonment tests, 13 non-matching cases, 23 model tests pass; mix precommit passed at publish. Not verified: a real docket abandonment with the real retire and outcome commands; serial suite."
stage: "end"
---

## For you
When you accept abandoning a build in docket, the runner acts on that typed record: it retires the build and records the outcome in docket. It no longer relies on its own reading of an abandonment; and with the table current, the skills watcher resumes comparing builds.

## Why now
Skills PR 342 (sk-xr6.65, merge f842e27) changed `factory/factory.yaml`: the wildcard `abandoned` row gains guard `pending_abandon_for_current_build`, and its source is the accepted typed record from `docket instruction list --json`. The live table hashes to f409a4d5…, the compiled digest is 1b6295ee…, so the watcher is skipping every comparison again and the count toward fm-0v5.11 is paused.

## Touches
factory.pin (new skills commit and digest); the regenerated lib/foreman/build_machine.ex and docs/machines/build_machine.md; lib/foreman/build_guards.ex for `pending_abandon_for_current_build`; lib/foreman/runner/repo_facts.ex, records.ex and build.ex where the owner's abandonment is read today (`Records.owner_abandonment`, `abandonment_end`), now fed from `pending_abandons` in `go-state.py`; drive.ex or hold.ex for recording the typed outcome with `instruct.py abandon-outcome` after retirement is verified; model/Runner.tla and lib/foreman/build_model.ex with their tests; lib/foreman/runner/replay.ex so the watcher agrees with a coordinator's abandon move.

## Leaves alone
Every other row; stop, resume and ordinary instructions (fm-0v5.23); the retirement itself (`closeout.py retire --keep --abandon`); who may accept an abandonment in docket; skills' scripts.

## How to check
mix precommit passes: the generator check is clean against the new pin with no drift warning, TLC holds the rules on the regenerated table, and the compiled digest equals the SHA-256 of the live `factory/factory.yaml`. Runner tests in a scratch repo: a pending typed abandonment for the current brief and terminal logs end, retires once, verifies the worktree, branch and terminal are gone, then records one `abandon-outcome` and reads back `state: handled`, including across a restart at each step. A record for another ticket, an earlier brief or terminal, one already handled, or an unreadable list does nothing. If retirement cannot be verified, no outcome is written. A watch replay of an abandon agrees.

## Risk or cost
Medium. Abandonment deletes a worktree and branch, so a wrong match is costly: the guard must require the same ticket, current brief and effective terminal and a pending record, re-read just before acting. The outcome must be recorded only after retirement is verified, exactly once.

## Visual change
No

## Details
Blueprint diff: `git diff 4b67e32..f842e27 -- factory/factory.yaml` in the skills checkout. Contract: `docs/specs/factory-runner.md` row 34 and the `pending_abandon_for_current_build` paragraph; `skills/dispatch/go-queue.md` (pending_abandons steps); `instruct.py abandon-outcome <ticket> <question-id> --acceptance … --detail …`; evidence in `~/dev/utils/skills/builds/sk-xr6.65/report.md`. Earlier pin bumps with guard wiring: fm-0v5.24 (PR 28). If skills' scripts cannot run the row as written, the effect stays refusing and the gap is reported as skills work.
