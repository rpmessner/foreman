# Brief: fm-2hj round 13 — a builder can ask its lead agent, and only one agent edits at a time

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read, in `tickets/fm-2hj.md` in the main checkout, the notes for the second trial (2026-12-29) and owner instruction a5a8d92d31a8 (parts 1 and 2 are this build).

## This build
- Ticket: fm-2hj
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-r13-lead on feat/fm-2hj-r13-lead
- Base: this branch is cut from `feat/fm-2hj-r12-answers` (PR 59, not merged yet), because both rounds touch the agent commands and the start prompts. Do not rebase it.
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r13.md

## What went wrong
In the second trial a child builder had small questions (where to publish pictures, which files were its own, who edits what) and no one to ask: its only route was a card to the owner. The coordinator answered by hand with `hc send`. In the same trial the root (lead) agent edited the worktree while the child builder was working in it.

## Goal
1. A child worker can ask its run's lead agent a question from its own terminal, with one foreman agent command, and get the answer back in its terminal. The lead agent is the worker that owns the stage the child was started from (the root for a first-level child). The lead answers with one foreman agent command. Nothing goes to docket: no wire frame, no card. The lead's start prompt says it answers these itself, and sends the owner a question only for a real choice that is the owner's.
   - The question and its answer are saved with the run before delivery, so a foreman restart loses neither and delivers neither twice (same standard as the existing notices).
   - The child keeps working or waits as it chooses; asking the lead does not change the run's state toward docket and does not block `stage`, `ask` or `done`.
   - Decide and report: what happens to an unanswered question when the child's stage ends, and whether more than one question may be open at once. Prefer the simplest rule.
2. One writer at a time: while a child stage runs, the lead agent does not edit the worktree. Do the simplest thing that makes this hold. At minimum the lead's instructions say so at the moment a child starts and say when it may edit again (when the child's result returns). If you find a cheap, reliable way for foreman itself to notice a lead edit during a child stage, describe it in the report with its cost; do not build a guard unless it is a few lines on something foreman already checks.

Look first at `lib/foreman/agent/cli.ex`, `lib/foreman/agent/commands.ex`, `Foreman.Connect.Execution` (notices, the stack) and the role instructions and prompt in `lib/foreman/connect/runner.ex`.

## Limits
- Keep the six docket messages unchanged. No docket command except `docket connect`. No script may be added to the repo.
- Do not change the answer handling from round 12, the `foreman run` command line or saved-run clearing, post-merge cleanup or install: other rounds own those.
- `stop` is a built-in release command; do not reuse built-in names for agent commands. New agent commands must also be added to `config/release/env.sh.eex`.
- Factory wording lives in `~/dev/utils/skills/factory` and is not yours to edit. If the factory's worker files should say something for this to work, write the exact sentences in the report.
- Never run `foreman run` against the real `docket connect`. If you run the release, use a stand-in `docket` first on `PATH`, a separate test lock, scratch Herdr terminals labelled `scratch=1` and throwaway repos; remove them afterwards.
- Fetch deps in your own worktree (`mise exec -- mix deps.get`; plain `mix` may not find `erl`). `mix precommit` is the done gate. Do not push.

## Done when
- Tests that fail before your change: a child asks, the lead is told, the lead answers, the child is told; a restart between each step loses nothing and repeats nothing; a non-child or a wrong answer id is refused with a plain sentence.
- The lead's and the child's start prompts name the new commands and the one-writer rule; a test pins the wording that matters.
- The report says what was tested, what was not, and each choice this brief left to you. Send the report path to the coordinator with `hc send t109g`.
