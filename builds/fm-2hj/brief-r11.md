# Brief: fm-2hj round 11 — a merged run's worktree is removed after a real build

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read the last three notes of `tickets/fm-2hj.md` in the main checkout (the first real trial and owner instruction 05d9b9714fee).

## This build
- Ticket: fm-2hj
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-merged-cleanup on feat/fm-2hj-merged-cleanup
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r11.md

## What went wrong
In the first real trial (ticket fm-f9n, PR 56) foreman merged the work, then printed `fm-f9n: Workspace cleanup stopped: The worktree has uncommitted changes.` and left the worktree and local branch behind. The worktree had no tracked or untracked changes. It had only ignored build output: `_build/`, `deps/` and `tmp/`.

Cause, as I read it: `Foreman.Connect.MergedWorkspace.remove_tree/5` (`lib/foreman/connect/merged_workspace.ex`) runs `git status --porcelain=v1 --untracked-files=all --ignored=matching` and requires empty output, so ignored files count as uncommitted changes. Every real build leaves ignored output, so the cleanup can never succeed after real work. Confirm this by reproducing it before you change anything. A plain `git worktree remove -- <path>` succeeded by hand on that same worktree with the ignored folders present.

## Goal
After a confirmed merge, foreman removes the run's worktree and local branch when the worktree holds nothing but ignored files. Tracked changes and untracked, unignored files still stop the cleanup with the existing line. Keep the other guards as they are (registered worktree, branch and tip match, tip inside the merged head, unforced removal).

Say in the report whether git's unforced `worktree remove` deletes ignored files on its own on the installed git, and what foreman does if it does not.

## Limits
- The smallest change that fixes this. No other clean-up of the module.
- Never run `foreman run` against the real `docket connect`. If you run the release, use a stand-in `docket` first on `PATH`, a separate test lock, scratch Herdr terminals labelled `scratch=1` and throwaway repos; remove them afterwards.
- No script may be added to the repo.
- Fetch deps in your own worktree (`mix deps.get`). `mix precommit` is the done gate.

## Done when
- A test that fails on main: a merged run whose worktree has an ignored file and an ignored folder is removed, with its branch. Use a real temporary git repo for it if the existing tests for this module do; a doubled `git` alone would not have caught this.
- The existing kept-with-uncommitted-changes cases still pass, including an untracked, unignored file.
- The report says what was tested, what was not, and each choice this brief left to you. Send the report path to the coordinator with `hc send t109g`.
