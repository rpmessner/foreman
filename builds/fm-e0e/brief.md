# Brief: fm-e0e — foreman can be left unattended

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read `tickets/fm-e0e.md` in the main checkout, and `tickets/fm-2hj.md` with its notes for how the runner got here.

## This build
- Ticket: fm-e0e
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-e0e-unattended on feat/fm-e0e-unattended
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-e0e/report.md

## Goal
The ticket's three things: a run whose agent terminal has ended without `foreman done` is finished as failed with a plain reason; every `git`, `gh` and `hc` call has a time limit; a merged run's worktree and local branch are removed, and a stopped or failed run's are kept.

## Facts the ticket lacks
- The reviews that found these are `builds/fm-2hj/review-r8.md`, `review-r9.md` and `review-r10.md`. The code is `lib/foreman/connect/` (`run_jobs.ex`, `runner.ex`, `runner_commands.ex`, `execution.ex`, `merge_gate.ex`, `pull_request.ex`, `session.ex`) with the tables `RunLife`, `ChildLife` and `MergeLife`; commands go through the `RunnerCommands` behaviour, doubled in tests.
- Dead terminals: a run has a stack of agents (root, children). Any of them can die: the program crashes, the owner closes the terminal, Herdr restarts. Decide what a dead child means (I would fail the run with the stage and worker named, since a parent cannot redo a child's stage without a new entry) and say so. A terminal that foreman itself is ending is not dead. A Herdr that cannot be reached is "unknown", never "dead": do not fail runs because `hc` failed or the daemon is restarting. `docs/probes.md` has what was learned about `hc ls`, `hc get` and `hc events`; probe before relying on anything new and add what you learn there.
- Time limits: `RunnerCommands.System` uses `System.cmd` with no limit. A limit that fires must end the child process, not leave it running. The merge call is special: after a timed-out PUT the outcome is unknown, so it goes down the existing "dispatched, read back, never write twice" path, not a retry. Whether limits are settings or constants is yours; keep the settings file small.
- Worktree removal: only after foreman has confirmed the merge and saved the finish, only the run's own recorded worktree and branch, and never a worktree with uncommitted changes or a branch with commits not in the merged head (say what foreman does then: keep it and print one line). The old remote branch is left alone.
- The base branch is fixed as `main` in two places. A setting for it may ride along only if it is small; otherwise leave it and say so.
- What the owner sees is the `foreman run` screen: one timed line per event, ticket id first, the reason on the same line (`lib/foreman/run_console.ex`). New events follow that.
- Update the README's last paragraph, which lists what foreman does not do yet.
- Never run `foreman run` against the real `docket connect`. Use a stand-in `docket` first on `PATH`, scratch Herdr terminals labelled `scratch=1` and throwaway repos; remove them afterwards.
- Send your plan to the coordinator before building, then carry on unless told otherwise.
- Fetch deps in your own worktree (`mix deps.get`). `mix precommit` is the done gate.
- No script may be added to the repo.

## Done when
- Tests cover: root terminal dead; child terminal dead; a terminal foreman is ending itself; Herdr unreachable (no run failed); restart with a terminal that died while foreman was down; a command exceeding its limit and its process ended; a timed-out merge call followed by read-back only; worktree and branch removed after a merge; kept after stopped and failed; kept with uncommitted changes.
- The ticket's How to check, done with the built release against stand-ins and real Herdr, with the screen output in the report and the steps to repeat it.
- The report says what was tested, what was not, and each choice this brief left to you.
