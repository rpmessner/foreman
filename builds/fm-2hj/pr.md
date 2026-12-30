## Summary

Clean-up after docket-uba.12 was installed: foreman reads the commands a refused finish is missing only from docket's `missing:` lines, and its copy of docket's recorded conversations is current again.

```diff
 Foreman.Connect.MissingCommands.read/1
   trailing lines `missing: "<command>"`  -> the commands
-  `Required after-merge commands not reported: {"a", "b"}.`  -> the commands (old docket)
+  anything else -> not a missing-commands refusal

 priv/docket_connect/
-  connect.conversations   # docket b0f0f671
+  connect.conversations   # docket c7df5355 (refusals carry missing: lines; an absent or empty after_merge is refused too)
   connect.schema.json     # unchanged, still equal to docket's
```

Tickets: fm-2hj

## Evidence

- **Before:** foreman's copy of the conversations differed from docket's main from line 98 on.
  **After:** both files under `priv/docket_connect/` equal docket's at `c7df5355` byte for byte (compared by the coordinator), and `mix precommit` at the head passes: 257 tests, 0 failures (run by the coordinator).
- Every recorded conversation replays, including a refused finish with an omitted and with an incomplete `after_merge`, and the corrected finish with its acknowledgement. Only test line indexes changed to fit the longer file.
- Nothing can be tried by hand: foreman stays off. Not verified: a real `docket connect`.

## Merge Danger

**Door:** two-way

**Blast Radius:** foreman

Foreman no longer understands the refusal wording of a docket older than docket-uba.12; that docket is no longer installed.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
