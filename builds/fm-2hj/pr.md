## Summary

Foreman now runs a pull request's checks itself at the exact commit and reports the passes on its merge ask, and after a verified merge it runs the project's declared install step before it finishes the run. Docket's half is docket-uba.11 (not merged yet): optional `checks` on the merge ask and `after_merge` on the finish; the wire stays at version 2.

```diff
 lead hands over
-  foreman done '<summary>'
+  foreman done '<summary>' ['<check command>' ...]
+    foreman runs each with `sh -c` in the run's worktree, clean and at the pinned head (15 min each)
+    all pass   -> merge ask with content.checks = those commands
+    one fails  -> no merge ask; the lead gets the command and the end of its output
+    new head   -> the checks run again; a pass at an old head is never reused

 after the forge confirms the approved head merged
+  read .agents/closeout.toml (target, install) at the merge commit
+    none       -> finish merged, as before
+    declared   -> project checkout: on main, fast-forward only, no force, no stash, hooks off;
+                  unrelated local ticket and build records are left as they are
+                  run the install there (30 min)
+      exit 0   -> finish merged, after_merge = [<install>]
+      failed, timed out, or the fast-forward was refused -> finish failed with the reason
+  foreman died mid-install -> reported as unknown, finish failed, never retried by itself
   worktree and branch cleanup as before, whatever the install result

 finish refused by docket (not_allowed: missing after-merge commands)
+  shown on the console with docket's quoted commands; nothing is re-run or re-sent
```

`finish.commit` is always the approved pull request head. New dependency: `toml_elixir`, to read the declaration the way docket's TOML reader does.

Tickets: fm-2hj

## Evidence

- **Before:** `done` rejected extra arguments; a merged finish carried no `after_merge`.
  **After:** `mix precommit` at the head: 230 tests, 0 failures (run by the coordinator).
- Real temporary git repos cover: checks at a clean pin, a new pin that fails, a dirty tree, a timeout and its output tail; the declaration fetched at the merge commit, no declaration, a diverged `main`, install failure and timeout; a restart before and after the install result is saved; the refusal text; cleanup.
- Review fix in this pull request: the install no longer needs a clean project checkout. A modified ticket file and an untracked build file the merge does not touch are byte-identical after a successful install; a local change the merge would overwrite stops the install and is left intact.
- The builder ran the built release in scratch Herdr terminals with stand-in `docket` and `gh`: the check appeared on the pinned ask, the install ran once at the merge commit, and the finish carried `after_merge` and the work head.
- Nothing can be tried by hand yet: foreman stays off, and docket-uba.11 is not installed. Not verified: a real docket connection, a real forge, a real project's install.

## Merge Danger

**Door:** two-way

**Blast Radius:** foreman

`priv/docket_connect/connect.schema.json` is a byte copy of docket-uba.11's draft (`82cb6a0c`); it is re-copied when that merges. No project has a committed `.agents/closeout.toml` today, so no install runs anywhere until one is added. There is no command yet to send a corrected finish after a refusal; a person finishes by hand.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
