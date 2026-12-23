## Summary

If the runner dies after an owner resume is recorded `done` but before the stop hold is released, it now finishes the release itself on restart, once.

```diff
 restart finds: resume done, this build's stop hold still active
-  print "Resume <id> is done but hold instruction:<stop> remains"
-  wait for a manual release
+  recheck stop, terminal, round, note order and the exact docket hold
+  append and read back a receipt (resume-release, attempted:<resume id>)
+  instruct.py outcome <ticket> <id> done      # skills replays the release (sk-xr6.76)
+  hold gone      -> log recovery, continue from the interrupted state
+  hold remains   -> print the same notice once and wait; never a second attempt
```

No table, pin or generated file changes. The runner still never calls `docket release`.

## Evidence

Nothing to try by hand: no repo is in drive mode, and the case needs a crash in a narrow window.

- **Before:** restart from `done` with the hold active: no `instruct.py` call (`left: []`).
  **After:** one `instruct.py outcome demo-1 abcdef123456 done` call, one recovery receipt, back to `:awaiting_approve`.
- **Before the attempt receipt:** four identical outcome calls over two starts and two polls.
  **After:** one call and one notice.
- Wrong stop, round or terminal, a newer stop, an unfinished stop, another instruction's hold, an unrelated hold: zero outcome calls.
- The real `instruct.py` at skills `8303016` in a scratch repo, with the release made to fail once: the rerun cleared the hold and left the notes byte-identical.
- `mix precommit` exit 0 at `682fe43`; 263 tests, 0 failures in two parallel runs and one serial run.
- Not verified: clearing a live docket hold this way.

## Merge Danger

**Door:** two-way

Revert the commit to return to the manual release.

**Blast Radius:** small

Only the owner-resume recovery path in `hold.ex`. No repo runs in drive mode yet. Needs a skills checkout at or after skills PR 331; an older `instruct.py` refuses the rerun and the runner waits as before.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
