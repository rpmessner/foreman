## Summary

The watcher no longer reports a false disagreement when a coordinator's merge was logged after the fact by the close-out script.

```diff
 verified merge catch-up row: merge-approval → integrate
-  approval head unrecoverable → disagreement, a bug is opened, the streak resets
+  same pull request as the publish row → use the published head, mark the line inferred
```

A catch-up row naming a different pull request, or with a reason that only resembles the script's, still disagrees. A row logged by `closeout.py approved` still supplies its own head and is not marked inferred. The README now says that builds already in flight are followed from their next stage change and only builds followed from `select` count toward the 10.

Tickets: fm-0v5.16

## Evidence

Nothing to try by hand: the check is a replay of a recorded stage log, and the live watcher was not restarted.

The fixture copies the `sk-xr6.33` stage log from the skills checkout verbatim.

- **Before:** on the base, the seventh stage change reproduces the real watch line (`1 test, 1 failure`):

```text
"agree":false, "coordinator_to":"integrate", "runner_to":"merge-approval",
"facts":[…, "approval head unrecoverable", "published head 99b7cd1100d8f9c3e2a0aa88828cdd4a6d4badba"]
```

- **After:** the same replay agrees and is marked inferred (`1 test, 0 failures`):

```text
"agree":true, "coordinator_to":"integrate", "runner_to":"integrate",
"facts":[…, "approval head 99b7cd1100d8f9c3e2a0aa88828cdd4a6d4badba",
         "published head 99b7cd1100d8f9c3e2a0aa88828cdd4a6d4badba",
         "input inferred from coordinator destination",
         "approval inferred from verified merge catch-up row"]
```

- The mismatched pull request, the near-match reason and the explicit approval were pinned before the change and still pass. Removing the pull-request equality check makes the mismatched-PR test fail with `agree: true`; restoring it returns the test to green.
- `mix precommit` passed at `8398098`.

Not verified: a live watcher run, and the tree after main (fm-0v5.7's drive code) is merged in; publish gates the merged tree.

## Merge Danger

**Door:** two-way

**Blast Radius:** watcher

Only future watch decisions for this exact catch-up row change. Existing watch lines are not rewritten. The watcher on skills uses the change only after the release is rebuilt and restarted.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
