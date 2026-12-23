## Summary

A watcher whose table is behind the live skills table no longer files false disagreement bugs. It says so once and skips comparisons until the tables match.

```diff
 watch: each new coordinator stage change
+  live factory digest != compiled digest
+    print once per start: "factory digest changed (compiled …, live …); watch comparisons skipped while different"
+    advance past the change: no watch line, no bug
   digests equal
     replay through the table; append the watch line; file a bug on a disagreement

 mix foreman.factory.generate --check
   pinned blob and generated files checked as before
+  live factory.yaml differs from the pin -> "warning: live factory digest differs from the pin (pinned …, live …)", still exit 0
```

- A build with a skipped change has a gap in its watch lines, so the existing tally rule keeps it out of the 10 followed builds; the gap neither extends nor resets the agreement streak.
- Drive mode is unchanged: no new builds while the digest differs.
- No count of skipped changes is shown: the skills recorder accepts only watch lines with a true or false `agree`, so nothing is written for a skip.

## Evidence

Nothing for a person to try by hand; the effect shows the next time skills changes its table while a watcher runs.

- **Before:** on 2026-12-23 a watcher one table change behind filed two false bugs in skills within ten minutes. The new test reproduced it: `assert watch_lines(first) == []` got two false rows for `select` and `prepare`.
  **After:** `mix precommit` passes; 311 tests, 0 failures in the serial run. A compiled-adapter probe in a scratch repo with a deliberately different live table: one notice, 0 watch rows, no docket bugs, tally `followed from select to end: 0 of 10`.
- Existing behaviour kept, shown red by mutation: matching digests agree; a real disagreement with matching digests still files one bug.
- Coordinator's own run: table check clean with no drift warning (live equals pin today); 16 focused watcher, tally and generator tests, 0 failures.
- Not verified: the built release's own discovery and poll loop with a stale table. The scratch run of `bin/foreman` was refused by the installed shell guard and waived; the coordinator checks the real release when restarting the watcher.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

Only the watcher and the generator check's output. The risk is hiding real disagreements: only a successfully read, unequal digest skips a comparison. After a watcher restart, skipped changes are replayed against the restarted release's table.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
