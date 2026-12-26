## Summary

When main moves after an Approve, `closeout.py approved` refuses the build for stale or missing gates. The runner used to hold that build for a coordinator (as it did for sk-cmw and sk-gmv.5 in the first live drive). It now reruns the checks once and takes the table's new rows.

```diff
 awaiting_approve, approved
   closeout.py approved
-    refused (any reason)                     -> hold
+    refused: missing gates / another base    -> closeout.py regate, once
+        regate passes -> approval_gates_stale -> approved again, guarded merge
+        regate fails  -> approval_gates_stale -> back to review, no merge
+        still refused as stale after regate   -> hold
+    refused: anything else                   -> hold, no regate
```

The watcher replays the same step: a gate check logged at merge approval for the published head is read as `approval_gates_stale` with that result.

Tickets: fm-0v5.36

## Evidence

Nothing for a person to try: it needs a driven project with an approved pull request and a moved base.

- **Before:** "a stale approval whose regate fails goes back to review without merging" ended `:held`; the second-refusal test saw one `approved` call and no regate.
  **After:** `mix test test/foreman/runner_test.exs`: 240 tests, 0 failures, including both refusal texts, a failing regate, a second stale refusal, another refusal, and the watcher's pass, fail and other-head cases. `mix precommit` passes at publish.
- Not verified: a real stale approval in a live driven project.

## Merge Danger

**Door:** two-way

**Blast Radius:** runner

The runner merges after rerunning checks without asking again. The merge line is still pinned to the approved head and goes through the merge guard; a regate never changes the head.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
