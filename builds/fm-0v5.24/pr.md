## Summary

The runner's table matches the live skills blueprint again (it was one change behind), and the runner can act on the new row: a research build whose results the owner sent back, after the earlier build was retired, gets one fresh prepare and one briefer.

```diff
 factory.pin
-1c66e6f… 4abb15f3…
+a9b4954… 7aac0ec7…   # equals sha256 of live factory/factory.yaml

 reviewing (research ticket)
   ticket closed, latest review Accept          -> close-out, retire
+  ticket open, latest review Send back,
+  worktree, branch and terminal all gone       -> record attempt; launch.py prepare; one briefer
+  attempt recorded, no dispatch stage row      -> hold (never a second prepare)
```

- The Send back is read from docket's review question for that ticket, the same source as Accept.
- Watching: a coordinator's recorded review to prepare move agrees on a research ticket and disagrees on a code ticket; a normal start, select, prepare agrees now that the digest matches.
- 989 existing table choices are unchanged; the 23 new ones are all for `research_sent_back`.

## Evidence

Nothing for a person to try: drive is not enabled anywhere and no command or screen changes.

- **Before:** a watcher built from main judged every new skills build a disagreement (`compiled digest currently matches false`) and filed two false bugs in skills on 2026-12-23. The drive test gave `left: :reviewing; right: :briefing`.
  **After:** `mix precommit` passes; 308 tests, 0 failures in the serial run; TLC holds all nine invariants, and removing either new guard violates `ResearchPrepareRequiresRetiredResearch`.
- Real skills scripts in a scratch repo: `closeout.py retire x-1 --review` then `launch.py prepare x-1 …` printed `stage x-1: review -> prepare` and a fresh `brief-r2.md`; the built release replayed that record as `prepare` for research and `review` for code.
- Coordinator's own run: pin digest equals the live file's SHA-256; table check clean; 60 research, generator and model tests, 0 failures.
- Not verified: a real owner Send back, a real builder launch, an owner answer changing during prepare.

## Merge Danger

**Door:** two-way

Reverting restores the old pin and table.

**Blast Radius:** contained

Only the runner. Skills PR 342 (sk-xr6.65) will change the table again when it merges, so this pin goes stale then and needs another bump before any watcher runs.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
