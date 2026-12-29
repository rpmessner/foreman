# fm-2hj round 11: merged worktree cleanup

Commit `94e9e5c` on `feat/fm-2hj-merged-cleanup`. The worktree is clean; nothing was pushed.

## Change and choices

Removed `--ignored=matching` from the status check in `Foreman.Connect.MergedWorkspace`. That flag made ignored build output look like uncommitted changes and stopped Foreman before it called `git worktree remove`. Tracked changes and unignored untracked files still stop cleanup with the same message. The registered worktree, branch, tip and merged-head checks are unchanged.

Git 2.56.1 deleted both an ignored file and a populated ignored folder with `git worktree remove -- <path>`, without `--force`. The status probe printed `!! _build/` and `!! ignored.txt` with the old flag and nothing without it. Foreman leaves deletion to Git. If Git refuses, Foreman reports the Git error as `Workspace cleanup stopped: …`, does not delete the branch, and does not retry with force or manually clean the files.

## Verification

- On main's production code at `cefcad9`, the new CLI test reached a confirmed merge and printed `Workspace cleanup stopped: The worktree has uncommitted changes.` The test failed because it expected removal. The test uses real temporary Git worktrees, stand-ins for `docket`, `hc` and `gh`, and a separate lock.
- To rerun the cleanup cases: `mix test test/foreman/run_command_test.exs:239`. All five passed after the fix. The ignored-only and clean worktrees and their branches were removed. Tracked changes, an unignored untracked file and a new commit each kept their worktree and branch.
- `mix precommit` passed with 202 tests and no failures. `git diff --check main...HEAD` was clean. Self-review found no standards or scope issues.

## Not tested

No release, live docket, Herdr session or live GitHub merge was used. The standalone Git probe ran only on the installed version and did not simulate a Git refusal; the fallback described above is the existing error path. The second live trial and the separate docket notification fix are outside this build.
