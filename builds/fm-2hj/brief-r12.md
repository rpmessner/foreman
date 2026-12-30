# Brief: fm-2hj round 12 — a set-aside question and a sent-back pull request return the run to work

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read, in `tickets/fm-2hj.md` in the main checkout, the notes for the second trial (2026-12-29) and owner instruction a5a8d92d31a8 (parts 3 and 4 are this build).

## This build
- Ticket: fm-2hj
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-r12-answers on feat/fm-2hj-r12-answers
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r12.md

## What went wrong
In the second trial the owner set a question aside and docket sent a pull request back. Foreman heard neither, the run stayed `waiting`, and foreman then refused the agent's `done` and `stage`.

Docket's half (docket-uba.10, being built now) will send both on the existing `answer` frame. Agreed with the docket coordinator; wire stays version 2, no new frame, no schema change:

- Set-aside question: `{type: answer, id, run, ask: <the question's ask id>, outcome: "unanswered", text: <what the owner said or that they set it aside, may be null>, option: null, commit: null}`.
- Sent-back pull request: `{type: answer, id, run, ask: <the merge ask id>, outcome: "unanswered", text: <the owner's comments and docket's reason>, commit: <full head of the merge ask that was sent back>, option: null}`.
- After `unanswered` that ask is finished. The next merge ask needs a new ask id at the new commit, as with `out_of_date`. Foreman sends its usual `ack` and nothing more.

Docket's draft of the recorded conversations will appear in `~/dev/utils/docket-worktrees/docket-uba.10-foreman-answers` (`crates/docket-cli/tests/fixtures/connect.conversations`). Build against the agreed frames above; if that draft exists and differs, stop and tell the coordinator rather than choosing.

## Goal
1. A question answered `unanswered` returns the run to working. The asking agent is told the owner set the question aside, with the text, and that it must either go on with its own recommendation or stop the run with a reason if it cannot. Both paths must then work: `stage`, a later ask and `done` are accepted, and stopping with a reason finishes the run.
2. A merge ask answered `unanswered` never counts as approval and no merge is attempted. The run returns to the build stage (the stage that produces the pull request, by the factory's blueprint, including when that stage is a child worker's) with the owner's comments and docket's reason delivered to the agent that builds. When the work reaches the merge stage again, foreman asks again with a new ask id at the new head commit.
3. Both survive a restart of foreman between the answer and the agent's next step, and a reconnect that replays the answer: nothing lost, nothing delivered to the agent twice.

Look first at `Foreman.Connect.RunLife` (`matching_answer?` already lets `unanswered` through for any ask), `Execution.answer/3`, `PullRequest` (line near `Merge approval ended with …`) and `MergeLife`. The state table is the skeleton: change transitions, guards and effects there, not around it.

## Limits
- Keep the six messages. No docket command except `docket connect`. No script may be added to the repo.
- Do not change how a builder asks its lead agent, the role instructions about who edits, the `foreman run` command line or saved-run clearing, post-merge cleanup or install: other rounds own those.
- Never run `foreman run` against the real `docket connect`. If you run the release, use a stand-in `docket` first on `PATH`, a separate test lock, scratch Herdr terminals labelled `scratch=1` and throwaway repos; remove them afterwards.
- Fetch deps in your own worktree (`mix deps.get`). `mix precommit` is the done gate. Do not push.

## Done when
- Tests that fail on main for each numbered goal, including the restart and replay cases, in the style of the existing conversation and session tests. Add the two agreed conversations to the foreman test conversations only if the existing tests keep their own; do not edit `priv/docket_connect/*` (it is a byte copy of docket's files and is updated when docket-uba.10 merges). Say in the report what must be re-copied then.
- An `unanswered` merge answer can never lead to a merge: a test proves it.
- The report says what was tested, what was not, and each choice this brief left to you. Send the report path to the coordinator with `hc send t109g`.
