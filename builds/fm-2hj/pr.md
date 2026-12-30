## Summary

Foreman no longer has a switch for the docket-uba.11 behaviour, and it now corrects a finish that docket refuses for missing after-merge steps instead of leaving it for a person. Owner instruction dd0da79179ac, parts 1 and 2.

```diff
 settings
-  "docket_uba_11": true|false     # off: no checks, records or after_merge sent
+  (key removed; foreman always sends checks, runs the records round and sends after_merge.
+   A settings file that still has the key is refused, like any unknown key.)

 finish after a merge
-  sent -> run marked finished locally, approval dropped
-  refused (not_allowed, missing after-merge commands) -> shown on the console, nothing more
+  sent -> the run stays open until docket acknowledges it
+  refused (not_allowed) -> read the trailing `missing: "<command>"` lines
+    run each missing command in the project checkout by the install's rules (30 min, never forced)
+    new finish: new frame id, same approved head, after_merge = every command run so far
+    at most two correction rounds; a repeated command or a third refusal is not retried
+  a step fails, times out, or foreman was interrupted while it ran
+    one owner question on the ticket: "A step after the merge could not be finished"
+    then finish failed with the same words
```

The reader also accepts docket's current message form (a Rust debug set) until docket-uba.12 is installed; that decoder is deleted afterwards.

Tickets: fm-2hj

## Evidence

- **Before:** a refused finish produced no corrected frame and foreman went on to clean the workspace; replaying docket's recorded corrected finish (`f-16`) was asserted impossible.
  **After:** `mix precommit` at the head: 258 tests, 0 failures (run by the coordinator).
- Real temporary git repos cover: the corrected finish with the cumulative list, the two-round cap, no repeat of a completed command, exit status and output tail, a timeout, an unrelated refusal, correction from an empty first list.
- Restart tests cover: a saved first finish, a saved refusal before dispatch, a shell command in flight, the corrected finish, the owner question before and after its acknowledgement, and the failed finish.
- Docket's recorded conversation with the refused and corrected finish replays in full.
- `git grep docket_uba_11` finds the key only in round 16's build report.
- Nothing can be tried by hand yet: foreman stays off. Not verified: a real `docket connect`, a live forge, a real project's install, a built release in Herdr.

## Merge Danger

**Door:** two-way

**Blast Radius:** foreman

Foreman now runs command strings that docket names in a refusal, in the project's main checkout. It takes only exact JSON strings from the `missing:` lines and never anything else from the message.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
