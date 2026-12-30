# Brief: fm-2hj round 14 — a saved run can be ended from foreman

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read, in `tickets/fm-2hj.md` in the main checkout, the notes for the second trial (2026-12-29) and owner instruction a5a8d92d31a8 (part 7 is this build).

## This build
- Ticket: fm-2hj
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-r14-end-run on feat/fm-2hj-r14-end-run
- Base: this branch is cut from `feat/fm-2hj-r13-lead` (PR 60, not merged yet), because both touch `config/release/env.sh.eex` and `lib/foreman/runs.ex`. Do not rebase it.
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r14.md

## What went wrong
The second trial was stopped by hand. Docket's side of its two runs was ended with `docket connect end`, but foreman's runs folder (`~/.local/state/foreman-run/runs`, or the `runs` setting) still holds those runs as waiting. Foreman has no command to end a saved run, so the next `foreman run` would offer them to docket again in its hello and try to resume agents that no longer exist.

## Goal
1. A person can list foreman's saved runs from the command line: run id, ticket, state, stage, and whether its worktree and terminals still exist. Read-only.
2. A person can end one saved run by id with a reason. Afterwards a new `foreman run` does not name that run in its hello and never resumes it. The command works while `foreman run` is not running. Decide and report what it does when `foreman run` is running (refusing with a plain sentence that says to stop foreman first is acceptable if ending a live run safely is not small).
3. Ending a saved run ends the Herdr terminals foreman started for it that are still alive, and nothing else. It does not delete the worktree or branch, push, or touch a pull request; it prints what it left behind (worktree path, branch, open pull request if the record names one) so a person can deal with it.
4. Ending a run foreman has no record of, or one already finished, is refused with a plain sentence and changes nothing.

Docket is not told: with foreman not connected there is no wire, and `docket connect end` already exists for docket's side. Say this in the command's output when the record shows docket may still hold the run.

Look first at `lib/foreman/run_command.ex` (settings, the lock), `lib/foreman/runs.ex` (the saved record and its validation) and `Foreman.Connect.Runner.end_terminals/3`.

## Limits
- Do not read or change the files in the real `~/.local/state/foreman-run/runs`; the coordinator clears the two dead trial runs with your command after the merge. Tests use their own folder.
- `stop` is a built-in release command; do not reuse built-in names. New commands must be added to `config/release/env.sh.eex`.
- Keep the six docket messages unchanged. No docket command except `docket connect`. No script may be added to the repo.
- Do not change answer handling, the lead-question commands, post-merge cleanup or install: other rounds own those.
- Never run `foreman run` against the real `docket connect`. If you run the release, use a stand-in `docket` first on `PATH`, a separate test lock, a separate runs folder, scratch Herdr terminals labelled `scratch=1` and throwaway repos; remove them afterwards.
- Fetch deps in your own worktree (`mise exec -- mix deps.get`; plain `mix` may not find `erl`). `mix precommit` is the done gate. Do not push.

## Done when
- Tests that fail before your change for each numbered goal, including: after ending, the hello of a new session leaves the run out; a corrupt or unreadable run file is listed as such and can still be ended.
- The built release runs both commands against a scratch runs folder; put the exact commands and their output in the report.
- The README's command list names the two commands in one or two lines.
- The report says what was tested, what was not, and each choice this brief left to you. Send the report path to the coordinator with `hc send t109g`.
