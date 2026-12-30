## Summary

Foreman's saved runs can now be listed and ended from the command line, so a run that was stopped by hand is never picked up again. This branch is cut from PR 60's branch, so until PR 60 merges the diff also shows its changes.

```diff
 foreman
   run
+  runs                         # list saved runs: ticket, state, stage, worktree, terminals
+  end-run <run-id> <reason>    # end one saved run; refused while `foreman run` holds the lock

 end-run
+  ends the run's own live Herdr terminals, nothing else
+  refuses if a live terminal outside the run is a child of one of them (Herdr kills children with the parent)
+  writes <file>.json.ended with the reason; the saved file stays on disk
+  prints the worktree, branch and pull request it left behind, and that docket was not told

 foreman run, afterwards
-  hello names the run; its agents are resumed
+  hello leaves the run out; a repeated start for that run id is acknowledged and not started
```

Tickets: fm-2hj

## Try it

After the merge and a release build, with `foreman run` stopped: `foreman runs` lists the two dead trial runs as waiting. `foreman end-run <run-id> 'Second trial stopped by hand'` prints what it left behind, and `foreman runs` then shows that run as ended. The coordinator does this for the two trial runs.

## Evidence

- **Before:** the new tests failed (no list, no ending, no lock refusal, no handling of unknown, finished or unreadable runs).
  **After:** `mix precommit` at the head: 218 tests, 0 failures (run by the coordinator).
- The builder ran the built release against a scratch runs folder with a stand-in docket; the transcript is in `builds/fm-2hj/report-r14.md`. The hello before ending named `run-scratch`; the hello after ending was `{"runs":[],"type":"hello","version":2}`.
- Not verified: the real trial runs, a live GitHub pull request, an interrupted child launch in real Herdr.

## Merge Danger

**Door:** two-way

**Blast Radius:** foreman

Ending is one-way for that run: the marker keeps it out of every later `foreman run`. It deletes no worktree, branch or pull request.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
