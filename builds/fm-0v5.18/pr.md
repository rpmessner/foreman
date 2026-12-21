## Summary

The runner's compiled table matches the live blueprint again. Skills changed the failed-merge rows (sk-xr6.39, skills PR 288): the regate runs once before a row is chosen, so the passing row no longer lists it as an effect.

```diff
 factory.pin
-e7471494…  0b340d3d…
+72573235…  38529f9b…

 merging --merge_failed [clear and regate_passes]--> merging
-  effects: regate(), approved()
+  effects: approved()
```

The runner already probed the regate once per failed merge and passed the result to both rows' guards, so behaviour does not change. `Drive` loses the handler for the effect that no longer exists. Row 30 is unchanged in the compiled table.

Tickets: fm-0v5.18

## Evidence

Nothing to try by hand: the check is the generator, the model and the runner tests.

- **Before:** with the old pin, the generator check against the live blueprint failed (`lib/foreman/build_machine.ex differs from pinned generation`), and the new test `a passing regate retries approval without a regate effect` failed: the step returned `[regate: nil, approved: nil]`.
  **After:** the generator check passes (`11 stages, 9 workers, 0 errors`) and the step returns `[approved: nil]`.
- The compiled digest, `git show 7257323:factory/factory.yaml | sha256sum` in skills, and the live file all give `38529f9bad57fefe271a927eeea88c5180e7a354eaa11948c9d9872f13a2af3e`.
- The five failed-merge runner tests pass: a passing regate runs `approved, merge, regate, approved, merge` (one regate, one retry); a failing, conflicting, refused or unclassifiable regate runs `approved, merge, regate` with no second merge.
- TLC holds all six rules on the regenerated table (1,065 distinct states) and all eight mutants are still caught.
- `mix precommit` passed at `15a7221`.

Not verified: a real regate or merge; the tests count calls through scratch stubs.

## Merge Danger

**Door:** two-way

**Blast Radius:** watcher

A release built from this pin selects builds again in a driving repo (none is) and writes watch lines with the new digest. The watcher on skills keeps the old digest until its release is rebuilt and restarted.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
