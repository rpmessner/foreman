## Summary

A set-aside question and a sent-back pull request now return a foreman run to work. Before, the run stayed `waiting` for good. Docket's half is docket-uba.10; both arrive on the existing `answer` frame with outcome `unanswered`, so the wire stays at version 2.

```diff
 answer(unanswered) on a question ask
-  agent told "outcome: unanswered"
+  agent told: the owner set it aside; go on with your recommendation,
+  or `foreman abort '<reason>'`

 answer(unanswered) on a merge ask
-  run fails: "Merge approval ended with unanswered"
+  no merge is attempted; merge intent and any saved approval are dropped
+  run re-enters the blueprint's one retry stage with the owner's comments
+    root owns the stage  -> notice to the root
+    child owns the stage -> comments in the child's saved start prompt
+    no single route      -> root is told to choose or abort
+  next merge ask: new ask id, refused while the head is the sent-back one

 agent commands
   stage | ask | done
+  abort '<reason>'   # active worker only; finish with outcome stopped
```

Tickets: fm-2hj

## Evidence

- **Before:** on `origin/main`, `mix test test/foreman/{connect_runner,agent_cli}_test.exs` with the new tests: 5 failures (question notice had no instructions, no local stop command, a send-back gave the root a generic error).
  **After:** `mix precommit` at the head: 206 tests, 0 failures (run by the coordinator).
- The session tests crash the runner after the answer is saved and before any agent delivery, reconnect and replay, then restart again after delivery. A replayed answer gets only an acknowledgement.
- A test proves an `unanswered` merge answer, and a late approval of the old ask, never lead to a merge.
- Nothing can be tried by hand yet: foreman stays off until the next trial, and docket-uba.10 has not merged. Not verified: a real run against docket, GitHub or Herdr.
- Known gap: a crash during the `hc send` itself can repeat one notice as a labelled reminder, because Herdr has no idempotency key. This was already so.

## Merge Danger

**Door:** two-way

**Blast Radius:** foreman

Foreman is not running for everyday use. After docket-uba.10 merges, `priv/docket_connect/connect.conversations` must be re-copied from docket and the line-indexed replay tests updated.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
