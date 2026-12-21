## Summary

The runner named a new build by flattening the ticket id (`fm-0v5-17`), which the real launcher refuses: it wants the id verbatim followed by a slug.

```diff
 launch.py prepare <ticket> --name <name> --branch <kind>/<ticket>
-  name = "fm-0v5-17"                    # id with dots replaced
+  name = "fm-0v5.17-the-runner-names"   # id verbatim + up to three title words
+  name = "fm-0v5.17-build"              # title has no ASCII words
```

The branch name is unchanged. The stub launcher in the tests now checks the name the way the real one does.

Tickets: fm-0v5.17

## Evidence

Nothing to try by hand: the name is only used when the runner drives a repo, and none is set to drive.

- **Before:** with the stub checking names like the real launcher, all three dotted-id tests entered `:held` with `launch: expected build name <ticket id>-<slug> with a lowercase kebab-case slug`.
  **After:** 5 tests, 0 failures; punctuation-only, empty and Japanese titles give `build`.
- Real `launch.py prepare` in two scratch repos with generated names: exit 0, `Build name: fm-0v5.17-the-runner-names` and `Build name: sk-xr6.39-runner-rows-29`, each with its worktree.
- **Gate:** `mix precommit` exit 0 at `d68278a`.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

One argument to one launcher call, for new builds only.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
