## Summary

Moves the blueprint pin to skills `06ffe736` (PR 394, sk-04s.3), which added `skipped` to the factory table's stage events. With the pin current, the skills watcher compares builds again.

```diff
 factory.pin
-545626f… efcb5f77…
+06ffe736… 24c536dc…   # equals sha256 of live factory/factory.yaml

 lib/foreman/build_machine.ex
   pin and digest lines only; no transition, guard or effect changed
```

Tickets: fm-0v5.37

## Evidence

Nothing for a person to try: this is a pin and generated lines.

- **Before:** the live table hashed to `24c536dc…` against a compiled `efcb5f77…`, so the watcher skipped every comparison.
  **After:** `mix foreman.factory.generate --check` is clean with no drift warning; `mix foreman.model.check` finds no error; `mix precommit` passes at publish.
- Not verified: the watcher on a release built from this pin, which follows the merge.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

🤖 Generated with [Claude Code](https://claude.com/claude-code)
