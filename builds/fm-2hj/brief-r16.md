# Brief: fm-2hj round 16 — foreman saves ticket records through records-only pull requests

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read, in `tickets/fm-2hj.md` in the main checkout, owner instruction a5a8d92d31a8 (part 6 is this build) and every note after it that names docket-uba.11 or records: they hold what was agreed with the docket coordinator.

## This build
- Ticket: fm-2hj
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-r16-records on feat/fm-2hj-r16-records
- Base: cut from `feat/fm-2hj-r15-install` (PR 62, not merged yet). Do not rebase it.
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r16.md

## Why
Docket writes ticket and build records into each project's main checkout as plain files: `tickets/<id>.md` and files under `builds/<id>/` (for example `builds/<id>/gate-results.json`, which docket drafts when a merge ask carries passed checks). They are modified or untracked there until someone commits them. Today a coordinator saves them by hand with a records pull request. Foreman must do it.

## Agreed with docket (docket-uba.11; draft at `~/dev/utils/docket-worktrees/docket-uba.11-foreman-close`, read `docs/specs/foreman.md` and the conversations there)
- A records pull request is asked for with the existing merge ask and `records: true` in its content: `{pull, commit, records: true}`. The schema copy from round 15 already allows it.
- Docket answers at once: `approved` at that commit when the pull request holds only files under `tickets/` and `builds/` and no ticket it touches has an open work pull request; otherwise `unanswered` (or `out_of_date` for a stale head).
- A records answer never moves the run ticket's card, never approves a work merge and is never permission to finish. In foreman it must never be read as a sent-back work pull request: an `unanswered` records ask does not return the run to the build stage (round 12's rule is for the work ask only).
- `finish` stays final. So the records round runs after the run's own work merge is verified and before the finish. The run's own closure, which docket writes when the finish arrives, is picked up by a later run's records round.
- Branch name: `chore/<run ticket>-records`, cut from the base branch. The pull request may carry other tickets' records.

## Goal
1. After the work merge is verified and before the install step and the finish, foreman looks in the project checkout for changed or untracked files under `tickets/` and `builds/`. If there are none, nothing happens.
2. It leaves out every file that belongs to a ticket with an open build: `tickets/<id>.md` and everything under `builds/<id>/` for each ticket that has a foreman run that is not finished or ended (other than this run). The run's own ticket is included, since its work has merged.
3. It copies the remaining files, byte for byte, into a fresh worktree cut from the merged base, commits them, pushes `chore/<ticket>-records`, opens a pull request, and sends the records ask at that head. It never commits in, stashes, resets or cleans the project checkout to do this.
4. On `approved` it merges that exact head and verifies the merge, as the work merge does. On `unanswered`, `out_of_date`, a refusal or any failure it closes the records pull request, deletes the branch it pushed and its worktree, says why on the console, and carries on: a failed records round never fails the run and never blocks the install or the finish. One attempt per run.
5. After a records merge the project checkout still has those files as local changes, now identical to what merged. Foreman makes the checkout able to fast-forward without losing a byte: for each file in the records commit, only if the checkout's bytes still equal the merged blob, it drops the local copy (restore a tracked file, remove an untracked one) so the fast-forward in the install step, or a plain fast-forward when there is no install, succeeds. A file docket changed again in the meantime is left exactly as it is. If the checkout cannot fast-forward afterwards, that is reported and left alone.
6. Every step survives a foreman restart: no second pull request, no second ask for an answered one, no lost or doubled merge.
7. The new fields are not sent to a docket that lacks docket-uba.11. Do the simplest thing that keeps an older docket safe and report it; a setting in foreman's settings file that turns the records round on is acceptable, default off.

Look first at how round 15 added states between the verified merge and the finish (`MergeLife`, `MergeGate`, `RunJobs`, `Closeout`) and at `PullRequest`. The state tables are the skeleton.

## Limits
- Never lose record bytes. When in doubt, leave the project checkout untouched and report.
- Only `tickets/` and `builds/`. Never another path, never a file the main checkout ignores.
- Keep the six docket messages. No docket command except `docket connect`. No script may be added to the repo.
- Do not change the checks, the install step, the lead-question commands or the saved-run commands beyond what the sequence needs.
- Never run `foreman run` against the real `docket connect`. If you run the release, use stand-in `docket` and `gh` first on `PATH`, a separate lock and runs folder, scratch Herdr terminals labelled `scratch=1` and throwaway repos; remove them afterwards.
- Fetch deps in your own worktree (`mise exec -- mix deps.get`). `mix precommit` is the done gate. Do not push.

## Done when
- Tests in real temporary git repos that fail before your change: records of the run's ticket and of an idle ticket are published and merged; a ticket with another open foreman run is left out and its files are untouched; nothing to save means no pull request; `unanswered` closes the pull request, removes the branch and the run still installs and finishes; a file changed after the copy is kept; the checkout fast-forwards afterwards; a restart at each step repeats nothing.
- A test proves a records `approved` can never be used to merge the work pull request or to finish, and a records `unanswered` never re-enters the build stage.
- The report says what was tested, what was not, each choice this brief left to you, and what a person does with records foreman left behind. Send the report path to the coordinator with `hc send t109g`.
