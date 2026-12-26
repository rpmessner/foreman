## Summary

Moves the blueprint pin to skills `27e451b` (PR 382, sk-04s.1), which added five paths (docket pull code, `closeout.py`, `loop_record.py`, `agents/claude-hooks.json`) to the factory table's protected paths. With the pin current, the skills watcher compares builds again.

```diff
 factory.pin
-aa7472c… bab425ac…
+27e451b… b8c9feec…   # equals sha256 of live factory/factory.yaml

 lib/foreman/build_machine.ex
   pin and digest lines only; no transition, guard or effect changed
```

Tickets: fm-0v5.34

## Evidence

Nothing for a person to try: this is a pin and generated lines.

- **Before:** the live table hashed to `b8c9feec…` against a compiled `bab425ac…`, so the watcher skipped every comparison.
  **After:** `mix foreman.factory.generate --check` is clean with no drift warning; `mix precommit` passes at publish.
- Not verified: the watcher on a release built from this pin, which follows the merge.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

🤖 Generated with [Claude Code](https://claude.com/claude-code)
