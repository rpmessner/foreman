## Summary

fm-e0e: three gaps that kept foreman from being left running on its own.

```text
every 5 s, for each active agent of each run
  hc get <address>
    finished, or Herdr says not_found  -> finish: failed
                                          "Agent <worker> at <stage> (<terminal>) ended without foreman done."
    anything else, an error, a timeout -> nothing changes

every git, gh and hc call
  runs under GNU timeout: git 60 s, gh 15 s, hc 5 s; the whole process group is killed
  a timed-out merge call -> the merge is "unknown": read GitHub back, never call again

after a confirmed merge and the saved finish
  worktree clean, on the run's branch at its tip, tip inside the merged head
    -> remove the worktree (unforced) and the local branch
  otherwise keep both and print why
  stopped and failed runs keep theirs; remote branches are untouched
```

`foreman run` now also requires `timeout` on PATH and names it at start if missing.

## Evidence

- **Before:** closing an agent's terminal left the run `working` for ever; a hung `gh` hung the run; merged worktrees piled up.
  **After:** the build's `mix precommit` passed: 200 tests, 0 failures (after merging main with PR 54).
- The ticket's check, from the built release with real Herdr and git and stand-ins for docket and `gh`. The owner's screen:

  ```text
  20:30:46 scratch-e0e-dead: Run failed: Agent root at work (t10f1) ended without foreman done.
  20:30:54 scratch-e0e-restart: Run failed: Agent root at work (t10f3) ended without foreman done.
  20:30:56 scratch-e0e-stop: Run finished (stopped).
  20:31:00 scratch-e0e-merge: Merged e89cbc3.
  20:31:00 scratch-e0e-merge: Removed the merged worktree and local branch.
  20:31:19 scratch-e0e-hang: Could not finish the run: gh pr timed out.
  20:31:38 scratch-e0e-merge-timeout: Could not update the run; trying again: gh api timed out. The merge result is unknown; checking GitHub without another write.
  20:31:43 scratch-e0e-merge-timeout: Removed the merged worktree and local branch.
  20:31:54 scratch-e0e-hc-timeout: Could not check agent t10fg: hc get timed out.
  20:31:55 scratch-e0e-hc-timeout: Run finished (stopped).
  ```

  The timed-out merge case recorded `pr list, pr view, PUT, pr view`: one PUT. The stopped run kept its worktree and branch.
- Review sent back two things, both fixed: a missing `timeout` program was reported as a different program, and the "could not check agent" line repeated on every sweep.
- The full checks run once more on the final code just before the merge.
- Nothing to try separately: it shows only while `foreman run` is running. `builds/fm-e0e/report.md` has the steps to repeat the release check.
- Not verified: a real Herdr daemon restart (if a restarted daemon forgets its terminals it answers not_found, and those runs would be failed), a real model, a real GitHub merge, power loss.

## Merge Danger

**Door:** two-way

No saved format or wire change.

**Blast Radius:** small

Applies only while `foreman run` is running. It can fail a run and, after a merge, delete that run's clean worktree and fully merged local branch.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
