## Summary

After a run's work merges, foreman now saves changed ticket and build records from the project checkout through a records-only pull request, then carries on to the install and the finish. Foreman's copies of docket's schema and recorded conversations are brought up to docket-uba.10 and docket-uba.11 as merged.

```text
work merge verified
  collect changed and untracked regular files under tickets/ and builds/ in the project checkout
    leave out: ignored paths, deletions, files of any ticket with another open foreman run,
               paths that changed on origin/main since
    nothing left -> skip to install
  copy the bytes into a detached worktree on origin/main, commit, push chore/<ticket>-records
  open a pull request, ask docket: merge ask with content {pull, commit, records: true}
    approved (within 60 s) -> merge that exact head, read the merge back
      files in the checkout that still equal the merged bytes are moved aside, then the
      checkout fast-forwards; a file edited since is left exactly as it is
    anything else -> close the pull request, delete the pushed branch, say why, carry on
install (round 15) -> finish at the work head
```

- A records approval can only merge the records head: it cannot merge the work pull request or permit the finish. A records `unanswered` never sends the run back to the build stage.
- A failed records round never fails the run.
- New setting `"docket_uba_11": true` in `~/.config/foreman-run/settings.json` turns on the records round and the sending of `checks`, `records` and `after_merge`. Default off, for a docket older than docket-uba.11.

Tickets: fm-2hj

## Evidence

- **Before:** the first integration test failed because foreman sent `finish` without opening a records pull request.
  **After:** `mix precommit` at the head: 248 tests, 0 failures (run by the coordinator).
- Real temporary git checkouts with a stand-in forge cover: binary and CRLF bytes, an idle ticket, another ticket's live build, ignored and unrelated paths, nothing to save, `unanswered`, stale and refused asks, later edits, and that only the records pin reaches the records merge.
- Restart tests drop the session after the snapshot commit, the push, the pull request, the pending ask, the saved approval, the merge dispatch, the fast-forward and the local cleanup: the same ask id replays and no pull request or merge is issued twice.
- `priv/docket_connect/*` equals docket's fixtures at `b0f0f671` byte for byte (compared by the coordinator). Every recorded conversation replays, except that foreman cannot send the corrected finish after a refused one (lines 99–101): the test asserts it sends nothing.
- Nothing can be tried by hand yet: foreman stays off. Not verified: live GitHub, a real `docket connect`, a built release in Herdr, a writer editing a file during git's own fast-forward.

## Merge Danger

**Door:** two-way

**Blast Radius:** foreman

With the setting on, foreman edits files under `tickets/` and `builds/` in a project's main checkout (only ones whose bytes equal what merged, parked first under the git directory). Known gap: no corrected finish after docket refuses one for missing after-merge commands; a person finishes by hand.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
