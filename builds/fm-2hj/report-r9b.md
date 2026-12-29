# fm-2hj slice 9 review: merge readback

Commit `0661eb5` on `feat/fm-2hj-merge-gate`. No push, ticket changes, or production activation.

Foreman previously treated the first incomplete readback as a failure and discarded the PR target. A later `foreman done` only looked for open PRs, so it could not recover a successful merge.

- After a successful PUT or restart in `dispatched`, Foreman reads GitHub up to three times. The first read is immediate. Two retries use the session's `retry_interval`, 5 seconds by default, for about 10 seconds of waiting plus command time. An `OPEN` read of the pinned head, a `MERGED` read without the merge commit, and read errors get retries. None repeats the PUT. Restart starts a new readback window, not a new write.
- If the window runs out on a working run, Foreman tells the root to check the PR and retry `foreman done`. The latest pinned approval and PR target survive that notice, a failed PUT, and a restart. A later `done` reads the saved PR directly. If GitHub confirms the merge at the approved head, Foreman sends `finish merged` without a new ask or write. If the PR is still open, Foreman checks the worktree and sends a new ask. Another PUT requires a matching `approved` answer and a fresh preflight check. No previously failed or uncertain write is retried automatically.
- The finish guard still requires Docket's answer covering the exact SHA. Saving the approval separately lets a later question answer replace `last_outcome` without erasing proof of approval. If the owner already requested Stop, Foreman finishes `merged` on verified readback or `stopped` after the bound expires without confirmation.

## Verified

`ERL_FLAGS='+S 4:4' nice -n 19 mix precommit`: **178 tests, 0 failures**. Before the fix, both lag regressions failed because the second read never came. The suite now covers `OPEN` then `MERGED`, a missing merge commit that appears on the next read, restart with a lagging read, the bounded `OPEN` case with a fresh ask, and a later `done` after the PR has merged. The last test also sends an unrelated question answer and restarts before retrying `done`.

The built release ran in scratch Herdr `t10ck` with worker `t10cm`, real Git against a local bare repo, and Docket and GitHub stand-ins. The GitHub stand-in recorded one PUT. Its next reads returned `OPEN`, then `MERGED` without a merge commit, then `MERGED` with `6de3997873eebf86c52b544cc9611459653bf185`. Foreman emitted `finish merged` for the approved head `3252839626010405162c46d0a009038ba8bd3af0`. The saved run ended with no terminals. Both scratch terminals were removed.

To repeat, use the commands in [report-r9.md](report-r9.md) with `src=/var/tmp/foreman-r9b.VEnBJ4`. Check `readback.jsonl` for the three replies, `gh.jsonl` for the single PUT, and `wire.jsonl` for the finish. Allow at least 10 seconds after approval for the final read.

No live Docket or GitHub was used. The bound covers gaps between reads, not a stalled `gh` process. The release check simulates lag; the restart and retry cases use command doubles.
