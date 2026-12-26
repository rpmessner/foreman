## Summary

Moves the blueprint pin to skills `545626f` (PR 381, sk-xr6.106), which added two rows for an approval whose checks are stale. With the pin current, the skills watcher compares builds again. The runner does not take the new rows yet; that is fm-0v5.36.

```diff
 factory.pin
-27e451b… b8c9feec…
+545626f… efcb5f77…   # equals sha256 of live factory/factory.yaml

 lib/foreman/build_machine.ex, docs/machines/build_machine.md (generated)
+  awaiting_approve --approval_gates_stale [regate passes]--> merging
+  awaiting_approve --approval_gates_stale [regate fails]---> reviewing
+  approval_gates_stale anywhere else --> held

 model/Runner.tla
+  approval_gates_stale: no data change; payloads passes / fails

 lib/foreman/build_model_check.ex
+  -Xss16m   # one more row overflowed TLC's default thread stack
```

Tickets: fm-0v5.35

## Evidence

Nothing for a person to try: this is a pin, generated lines and the model's list of events.

- **Before:** the live table hashed to `efcb5f77…` against a compiled `b8c9feec…`, so the watcher skipped every comparison. With only the pin moved, `mix foreman.model.check` failed twice: a Java stack overflow, then "unknown model event approval_gates_stale".
  **After:** `mix foreman.factory.generate --check` is clean with no drift warning; `mix foreman.model.check` reports "No error has been found" (5846 distinct states, the same count as before); `mix precommit` passes at publish.
- Not verified: the watcher on a release built from this pin, which follows the merge.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

Until fm-0v5.36 nothing raises the new event, so a stale approval still holds as a missing rule, as today.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
