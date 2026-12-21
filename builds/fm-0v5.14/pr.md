## Summary

Bumps the blueprint pin so the compiled build table matches the live skills blueprint again. The only blueprint change between the two pins is row 37 (recovery resume): it now returns a held build only to the state it was interrupted in.

```diff
 held --recovery_resume (agent)-->
-  guard: return_to_or_edge
-  to:    target        # 16 staged states, plus done and abandoned
+  guard: return_to_only
+  to:    return_to     # the 16 staged states only
   effects: docket_release, log_recovery
```

```text
factory.pin                      # skills e747149, blueprint digest 0b340d3d
lib/foreman/build_machine.ex     # regenerated: pin, digest, row 37
docs/machines/build_machine.md   # regenerated diagram and matrix
lib/foreman/build_guards.ex      # return_to_only replaces return_to_or_edge
lib/foreman/runner/replay.ex     # replay sends the same data through the table for both paths
model/Runner.tla                 # the model's guard, renamed and limited to staged states
test/                            # end-state regression, recovery mutants follow the new row
```

Tickets: fm-0v5.14

## Evidence

Nothing to try by hand: the runner does not act on real repos yet.

- **Before:** after the pin update and before regeneration, `mix foreman.factory.generate --check` failed on the stale generated file. On the old table, `BuildMachine.step(:held, :recovery_resume, %{return_to: :done, target: :done})` returned `{:done, [docket_release: nil, log_recovery: nil]}`.
  **After:** the generate check passes, and the same call returns `{:error, {:invalid_destination, :return_to, :done}}`. A resume at `:reviewing` still returns both effects.
- `mix foreman.model.check`: all six rules hold with no deadlock (63,129 states generated, 1,065 distinct). All eight mutants are still caught, including both recovery mutants.
- The compiled digest equals `sha256sum` of the live `factory/factory.yaml` in the skills checkout.
- `mix precommit` passed at `90ea8f5` (gate receipt in `builds/fm-0v5.14/gates.json`).

## Merge Danger

**Door:** two-way

**Blast Radius:** small

The watcher compares coordinator steps against this table. After this merge a coordinator recovery that resumes at a different state than the interrupted one is recorded as a disagreement; before, a step along a blueprint edge agreed. No record format changes.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
