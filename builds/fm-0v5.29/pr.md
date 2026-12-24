## Summary

Moves the blueprint pin to skills `4b67e32` so the watcher compares builds again. Skills added two Claude Code entries to its fallback model list (sk-xr6.92); no transition, guard or effect changed.

```diff
 factory.pin
-a9b4954… 7aac0ec7…
+4b67e32… 1b6295ee…   # equals sha256 of live factory/factory.yaml

 lib/foreman/build_machine.ex   # regenerated: pin and digest only, no row changes
```

## Evidence

Nothing for a person to try.

- **Before:** `mix foreman.factory.generate --check` warned `live factory digest differs from the pin (pinned 7aac0ec7…, live 1b6295ee…)`, and the running watcher printed `factory digest changed … watch comparisons skipped while different`.
  **After:** the check prints `factory: 11 stages, 9 workers, 0 errors` with no warning; `mix precommit` passes at publish.
- The regenerated machine differs only in its header, `pin/0` and `digest/0`.
- Not verified: the serial suite. The watcher is rebuilt and restarted after merge.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

Pin and digest only. The release must be rebuilt and the watcher restarted for it to take effect.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
