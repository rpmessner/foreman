## Summary

Moves the blueprint pin to skills `f842e27` and makes the runner act on docket's typed owner abandonment (skills sk-xr6.65). With the table current, the skills watcher compares builds again.

```text
on(poll)
  abandonment = go-state.py pending_abandons for this ticket      # exactly one, else none
  guard pending_abandon_for_current_build:
    kind abandon, state pending, same ticket,
    same brief and terminal as loop.md
  log_end
    re-read docket instruction list <ticket>; require the identical row
    loop_record.py stage --to end --reason "owner abandoned" --evidence {row}
  retire_keep
    receipt attempted -> closeout.py retire --keep <reason> --abandon -> receipt retired
    verify worktree, branch and terminal are gone            # else stop here, retry next poll
    instruct.py abandon-outcome <ticket> <id> --acceptance … --detail …
    require docket to list the row as handled -> receipt handled
```

```diff
 factory.pin
-4b67e32… 1b6295ee…
+f842e27… f409a4d5…   # equals sha256 of live factory/factory.yaml

 model/Runner.tla
+  guard pending_abandon_for_current_build, rule AbandonRequiresPendingAbandonment

 watch replay
+  a recorded abandon stands in for the typed record (noted in the watch line)
```

## Evidence

Nothing for a person to try: drive is not enabled anywhere.

- **Before:** `mix foreman.factory.generate --check` warned that the live table differs from the pin, and the watcher skipped every comparison.
  **After:** the check is clean with no warning; `mix precommit` passes at publish.
- Abandonment tests, 6 of 6 pass: one end, one retire, one outcome, receipts `attempted, retired, handled`, nothing repeated after restart, no hold created; the outcome waits while the worktree still exists; an outcome docket does not list as handled is not receipted; power loss after the end write resumes once.
- Thirteen non-matching cases do nothing: earlier brief or terminal, handled, stale, wrong kind, no acceptance, blank reason, two for one ticket, another ticket's record, and a row that changed, was handled, vanished or became unreadable just before acting.
- Model: the new rule holds on the generated table, and removing the guard breaks it.
- Watch: "watch agrees with a coordinator's recorded abandon" passes, and fails with the replay change reverted.
- Not verified: a real abandonment accepted in docket with the real `closeout.py retire --abandon` and `instruct.py abandon-outcome`; the serial suite.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

The abandonment path deletes a worktree and branch, but only in drive mode, which no repo runs yet. Watch mode gains the pin and the replay change; the release must be rebuilt and the watcher restarted.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
