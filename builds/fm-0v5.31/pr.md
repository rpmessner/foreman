## Summary

The runner starts no build in a project whose settings differ from its template. The coordinator runs those builds instead. It says why once, and picks the project up again when the settings match.

```diff
 a build is ready to start (Go, slot, not held)
+  ask docket: docket settings show --json
+    a setting differs from the template   -> start nothing, say why once
+    the project has custom steps          -> start nothing, say why once
+    no usable answer                      -> start nothing, say why once
   start the build
 a build the runner already drives
   carries on (not asked)
```

The line it prints:

```text
foreman: leaves new builds in skills to its coordinator: try_it differs from the project's template (docket settings show)
```

- The ticket says "stages". The check counts every setting docket lists (Go, design pick, design, review, try it, approve, the risk checklist) and custom steps, because each changes which stages run or wait and the runner reads none of them yet.
- "No usable answer" covers a failed command, settings docket cannot read, a newer answer format and a project that is not in docket's settings.

Tickets: fm-0v5.31

## Evidence

Nothing to try by hand: no project has changed settings yet, and only you can save a change (`docket settings save --owner`).

- **Before:** with a changed setting the runner called `launch.py prepare demo-1` (five new tests failed).
  **After:** it starts nothing, prints the line once, and starts the build after the settings match again (five tests, one per reason).
- A build already at prepare under the runner is still handled when docket cannot answer (one test).
- Against the installed docket: skills reads as unchanged, so the runner may start builds there; foreman is not in docket's project settings, so it reads as "docket cannot say".

Not verified: a live driven repo with changed settings.

## Merge Danger

**Door:** two-way

**Blast Radius:** runner

On a machine whose docket lacks the `settings` command, the runner starts no builds. Driving repos make one or two more docket reads per poll while a build waits to start.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
