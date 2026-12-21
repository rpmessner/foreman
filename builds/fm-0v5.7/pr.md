## Summary

In a repo set to drive, the runner now takes a build with no visible change from select to end without a coordinator. It runs each mechanical step through the dispatch scripts and starts a fresh agent for each writing or judging job. Nothing is switched on by this change: no repo is set to drive, and the README says not to enable it in a live repo before rollout approval.

```text
select    launch.py prepare <ticket> --name <kebab id> --branch <fix|chore|feat>/<ticket>
          launch.py worker briefer        -> fills file
prepare   launch.py fill, launch.py start (the launcher's own 60-second start check)
build     wait for the builder's report
review    launch.py review-start, launch.py worker reviewer -> verdict
            pass       -> stage publish, launch.py worker writer -> PR title and body
            findings   -> launch.py round            (model policy stays in the launcher)
            sent-back  -> launch.py round --sent-back
            stale      -> one fresh reviewer, a second stale verdict holds
publish   closeout.py publish --title … --gate …   (gates read from the brief)
approve   wait for docket's Approve on the current head
merge     closeout.py approved -> the one printed pinned line, after a fresh approval read
            merge fails -> closeout.py regate once; pass retries, fail goes back to review
close-out sync-main.py, closeout.py install, writer -> evidence, closeout.py retire --close
          launch.py worker follow-up -> end
```

```text
lib/foreman/runner/
├── drive.ex          # runs each table effect through a dispatch script
├── integration.ex    # approval read, pinned merge line, regate probe
├── agent_result.ex   # reads an agent's result from its record, terminal state and file
├── packet.ex         # builds each agent's packet from records
└── records.ex, build.ex, repo.ex, commands.ex   # facts and plumbing for the above
```

Decisions made during the build:

- A build name is the ticket id in kebab case (`sk-xr6.39` becomes `sk-xr6-39`), because `launch.py` refuses a dot. The branch keeps the id and takes its prefix from the ticket type.
- On a failed merge the runner runs `closeout.py regate` once and uses the result to choose between rows 29 and 30. The table lists regate after the guard that needs it; skills ticket sk-xr6.39 corrects the wording.
- A script result the runner cannot classify stops the build as `result-unknown`. It is never replayed. Recovery from that stop belongs to fm-0v5.9.

Tickets: fm-0v5.7

## Evidence

Nothing to try by hand yet: every run used a scratch repo and stub scripts, and no real pull request or merge was attempted.

- **Before:** the release could rebuild and watch, but every build effect was unavailable.
  **After:** the production release, run in a scratch repo against stub dispatch scripts and a stub `gh`, takes the bug ticket `smoke-1.7` from select to end and exits 0:

```text
scratch smoke-1.7 start → select (go_ready)
scratch smoke-1.7 select → prepare (go_ready)
scratch smoke-1.7 prepare → build (started)
scratch smoke-1.7 build → review (reported)
scratch smoke-1.7 review → publish (verdict_pass)
scratch smoke-1.7 publish → merge-approval (published)
scratch smoke-1.7 merge-approval → integrate (approved)
scratch smoke-1.7 integrate → close-out (merge_verified)
scratch smoke-1.7 close-out → end (end)
```

- Merge safety, each a runner test that runs no merge command: a merge line pinned to another head; `closeout.py approved` printing no line or two lines; an approval that changes or is revoked between `approved` and the merge; a regate that fails, conflicts, is refused or cannot be classified.
- Reviewer paths: findings start a fix round and a round-2 review; both sent-back reasons use `--sent-back`; a verdict with invalid YAML or the wrong ticket, round, base or reviewer terminal holds and never publishes; past the stuck-review threshold the runner still passes no model.
- Publish paths: a gate failure and a merge conflict each go back to review; any other failure holds, with exactly one publish call across a restart.
- Restart: killing the runner while a reviewer is live starts no second reviewer, and the replacement consumes the verdict when it arrives. A restart at merge-approval repeats no mechanical call.
- One real `launch.py worker reviewer` start, with no packet and removed at once: changing only the model in a scratch copy of the reviewer's worker file changed only the model in its launch arguments, with high reasoning kept.
- `mix precommit` passed at `0696cc8`.

Not verified: a real repo, a real pull request, docket's real Approve, the house merge hook, reviewer token use, and worker fallback selection. Those are the live rollout (fm-0v5.11).

## Merge Danger

**Door:** two-way

**Blast Radius:** none today

No repo is set to drive, so the new code does not run outside tests. The watcher running on the skills repo uses the same release only after it is rebuilt and restarted, and watch mode takes no steps. Before drive is enabled anywhere, skills ticket sk-xr6.40 (a gate process can outlive an outer cancel) must land, and holds, questions, recovery, design and try-it are still unavailable effects that stop the build (fm-0v5.8, fm-0v5.9, fm-0v5.10).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
