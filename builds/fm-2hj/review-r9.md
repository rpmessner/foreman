# Review: fm-2hj slice 9 — the merge gate

Reviewed `2d7f039` and its fix `0661eb5` on `feat/fm-2hj-merge-gate` against `origin/main` (`7b81776`) by the coordinator (t109g). Read every changed file under `lib/` in both commits; ran `mix test test/foreman/connect_runner_test.exs test/foreman/connect_test.exs` on the first commit (75 tests, 0 failures). The full checks run once, just before the merge.

## Standards
No critical or important findings left.
- The merge attempt is its own table (`MergeLife`: discovering, waiting, checking, dispatched) with matrix and diagram fixtures. Git, `gh` and `hc` stay behind `RunnerCommands`. No script was added. Foreman calls no docket command.
- Minor: the base branch is fixed as `main` in `PullRequest.parse`. A repo with another default branch would be refused with a plain sentence. Fine for the first version; a setting later.

## Spec
One important finding, fixed in `0661eb5`.
- Found in `2d7f039`: after a successful merge call, a readback that still said open, or merged with no merge commit yet, was treated as a failure. The gate was dropped and the root told to retry; the retry found no open pull request and could never finish. A merged run would have stayed unfinished with its ticket open. It could not cause an unapproved merge.
- Fix: the readback is tried three times (at once, then twice at the session's retry interval, 5 seconds by default), reading only. The approved pull request and its answer are saved separately (`merge_approval`), so a later `foreman done` reads that pull request directly: merged at the approved head ends the run `merged` with no new ask or write; still open asks again. Tests cover lag that clears, a missing merge commit that appears, a restart with a lagging readback, the open state that does not clear, and `done` after the pull request already merged.
- Matches the brief otherwise: the agent supplies no pull request and no commit; foreman reads one same-repository pull request from the run's branch into main whose head is the worktree's HEAD. A child or inactive terminal cannot start it.

## Risk
This slice is the code that merges.
- The only write is `gh api --method PUT repos/<owner>/<repo>/pulls/<n>/merge -f sha=<approved head> -f merge_method=merge`. It is reached only through `permit_merge`, which requires the connection up, the run working, and the last answer to be `approved` for this ask and this commit (`MergeGate.dispatch`). The saved `merge_approval` is read only to verify an already-merged pull request and to allow the `merged` finish; it cannot reach the write.
- Before the write foreman re-reads GitHub (open, same pull request, same head) and the worktree (same branch, same HEAD). GitHub checks `sha` again at the write.
- Deviation from the house rule's literal command (`gh pr merge --merge --match-head-commit`): decided by the coordinator on the build's question, because `gh pr merge` sets `auto = true` by itself when the base branch requires a merge queue. The endpoint refuses instead. The owner should confirm or reverse this.
- Once permission to write is saved, a crash is followed by reads only, never a second write. A stop before that cancels; a stop after it waits for the result.
- Not proven: a real GitHub pull request, branch protection or a merge queue, a stalled `gh` process (no timeout on it), power loss. Foreman does not run the repo's checks itself before merging; that is the root agent's job in the factory's `merge` stage, and GitHub's own required checks if any.

Findings: Standards 0 critical, 0 important, 1 minor. Spec 0 critical, 1 important (fixed). Risk: no blocking finding; one decision for the owner.
