## Summary

Moves the blueprint pin to skills `aa7472c` (PR 376, sk-cmw), which added `docket.toml` and `.agents/closeout.toml` to the factory table's protected paths. With the pin current, the skills watcher compares builds again.

```diff
 factory.pin
-f842e27… f409a4d5…
+aa7472c… bab425ac…   # equals sha256 of live factory/factory.yaml

 lib/foreman/build_machine.ex
   pin and digest lines only; no transition, guard or effect changed
```

Tickets: fm-0v5.33

## Evidence

Nothing for a person to try: this is a pin and generated lines.

- **Before:** the live table hashed to `bab425ac…` against a compiled `f409a4d5…`, so the watcher skipped every comparison.
  **After:** `mix foreman.factory.generate --check` is clean with no drift warning; `mix precommit` passes at publish.
- Not verified: the watcher on a release built from this pin, which follows the merge.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

🤖 Generated with [Claude Code](https://claude.com/claude-code)
