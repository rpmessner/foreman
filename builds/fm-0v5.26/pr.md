## Summary

The watcher no longer files the same disagreement twice when someone retitles the bug it filed.

```diff
 already filed? (bug, discovered_from == ticket, and …)
-  title == "Foreman disagreed on <ticket> stage change <n> (<entry_at>)"
+  title == that generated title                      # bugs filed before this change
+  or the body has the exact line
+    "Foreman disagreement: <ticket>, stage log index <n>, <entry_at>"

 priv/watch_disagreement.txt (bug body, under Touches)
+{{marker}}
```

- No new store: the marker is read from the `docket ls --json` output the watcher already loads, which includes bodies and closed tickets.
- The comparison, the watch lines and the tally are unchanged.

## Evidence

Nothing for a person to try by hand; it shows the next time a watcher-filed bug in skills is retitled.

- **Before:** on 2026-12-23 skills retitled `sk-xki` (sk-xr6.88 stage change 7) and the watcher refiled it as `sk-1mn` on the next poll.
  **After:** new runner tests against a real scratch docket: one bug filed; after a retitle, and separately after a close, further polls and a watcher restart file nothing more. A later stage change of the same build still files its own bug, and a bug discovered from another ticket with the same change number does not suppress it. 7 focused tests, 0 failures; `mix precommit` passes at publish.
- Real docket check: in the skills checkout, `docket ls --json` shows `sk-xki` (retitled) and `sk-1mn` (closed) both with `discovered_from: sk-xr6.88` and a body.
- Not verified: the build stopped on a model usage limit after committing, so there is no build report and its serial suite was not run; the coordinator took over the checks. Not exercised against the running watcher until it is rebuilt and restarted.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

Only how the watcher decides a bug already exists. Bugs filed before this change still match by title only.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
