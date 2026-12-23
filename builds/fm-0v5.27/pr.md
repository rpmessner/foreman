## Summary

If the watcher cannot read the live skills factory table at all, it waits instead of filing a false disagreement bug.

```diff
 watch: each new coordinator stage change
   live digest != compiled  -> one notice; skip the change (no line, no bug)
+  live file unreadable     -> one notice per start: "live factory unreadable (<path>: <reason>); watch comparisons wait …"
+                              keep the cursor; compare the same change once the file is readable
-  otherwise                -> replay with digest guard = (status == matches)   # unreadable replayed as a mismatch
+  live digest == compiled  -> replay; append the watch line; file a bug on a disagreement
```

## Evidence

Nothing for a person to try by hand.

- **Before:** the new test, with `factory/factory.yaml` removed, got two disagreement watch lines (`compiled digest currently matches false`, `runner_to: nil`) for a normal start, select, prepare.
  **After:** no watch line, no bug and one notice while the file is missing; after it is restored the same two moves are recorded as agreeing. 4 focused watcher tests, 0 failures; `mix precommit` passes at publish.
- Not verified: the serial suite; the running watcher until it is rebuilt and restarted.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

Only the watcher's handling of an unreadable table file. Drive mode already selected no new build in that case and still does.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
