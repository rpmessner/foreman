## Summary

Bumps the blueprint pin to skills `1c66e6f` and tables its one new row: an accepted research build ends from review, with no pull request.

```diff
 reviewing
   verdict_pass      -> presenting / writing_pr
   verdict_findings  -> correcting
+  research_accepted -> closing        guard: research_ticket
+                                      effect: retire_research
+                                      (closeout.py retire <id> --review)
```

```text
research_accepted is raised only when
  the ticket read from docket has this id, status closed, label wayfinder:research
  the latest docket review for the ticket is an answered Accept
  no review for the ticket is open
retire_research rechecks all of that, runs dispatch once,
  then requires dispatch's own review -> close-out -> end records;
  anything else becomes the existing result-unknown hold
```

The other 966 state and event choices in the generated table are unchanged. The watcher agrees with a coordinator's recorded research acceptance and disagrees with the same move on a code ticket.

## Evidence

Nothing to try by hand: no repo is in drive mode, and the change needs an accepted research review.

- **Before:** `mix foreman.factory.generate --check` against the live blueprint: `lib/foreman/build_machine.ex differs from pinned generation`; a release from main selected no new build.
  **After:** `factory: 11 stages, 9 workers, 0 errors`; the compiled digest equals the SHA-256 of the live `factory/factory.yaml` (`4abb15f3…`).
- **Before:** accepted, closed research ticket in review: runner state `:held`.
  **After:** one `closeout.py retire <id> --review`, stage log `review -> close-out -> end`, no `gh` call. Refused and unchanged: open review, later Send back, Accept on an open ticket, closed code ticket, wrong ticket id.
- TLC: 5,162 distinct states, eight invariants hold, including the new `CloseoutRequiresMergeOrResearchAccept`; removing the guard breaks it.
- `mix precommit` exit 0 at `669468b`; 261 tests, 0 failures in two parallel runs and one serial run.
- The real `closeout.py retire x-1 --review` ran once in a scratch repo. Not verified: a live owner Accept on a real research build.

## Merge Danger

**Door:** two-way

Revert the commit to restore the old pin; no stored data changes shape.

**Blast Radius:** small

No repo runs in drive mode, so the new row cannot fire yet. A wrong guard would let a code build end without a merge; the model, the guard test and a runner test each refuse that.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
