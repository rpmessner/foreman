## Summary

`foreman tally` no longer keeps its own copy of the Phase W arithmetic. It asks skills' script once and prints what it returns.

```diff
 foreman tally
-  loop_record.py tally <paths>          # text summary
-  compute followed builds, agreed streak, bar,
-  review timing, recovery/fallback/hold locally
+  loop_record.py tally --json <paths>   # read-only
+  validate the shape (integers >= 0, booleans)
+  render the same lines from the response
   compute the inferred-inputs line locally (the script does not report it)
```

- Invalid JSON, an unexpected shape or a failed script prints no report and exits 1.
- A response with no `phase_w` prints zeros and `Phase W bar: not met`.

Tickets: fm-0v5.15

## Try it

Build the release (`MIX_ENV=prod mix release foreman --overwrite`), then, with `FOREMAN_SKILLS_CHECKOUT` pointing at your skills checkout, run `_build/prod/rel/foreman/bin/foreman tally /path/to/repo` on a repo with build records. You should see the same lines as before, ending in the `Phase W bar:` verdict and the two "last 5 watched builds" lines.

## Evidence

- **Before:** `mix test test/foreman/tally_test.exs` printed raw JSON and reported a zero bar when the recorded script result said 10 followed.
  **After:** 7 tests, 0 failures.
- Built release against scratch repos and the real skills script, ten followed builds: stdout is byte-identical to the fm-0v5.6 round 2 report (`followed from select to end: 10 of 10`, `Phase W bar: met`).
- Before the local calculation was removed, it and the script agreed on every count and verdict across seven fixtures.
- Malformed JSON and a failing script: exit 1, empty stdout.
- **Gate:** `mix precommit` exit 0 at `fc22799`; rerun on the tree merged with main at publish.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

Only the `tally` command. It now needs a skills checkout whose `loop_record.py tally` accepts `--json`; an older one fails with a message where it used to work.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
