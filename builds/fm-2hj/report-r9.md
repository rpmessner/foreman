# fm-2hj slice 9: merge gate

Commit `2d7f039` on `feat/fm-2hj-merge-gate`. No push, ticket changes, or production activation.

## What Foreman does

- The active root worker calls `foreman done '<summary>'` at a blueprint exit. For work that needs a merge, the worker pushes its run branch and opens the pull request first. Foreman reads the run's branch and GitHub origin itself. It requires one same-repository pull request into `main` with a head that matches the checked-out branch. The command takes no pull request or SHA arguments. A child still returns its result to its parent. With no open pull request, Foreman sends `done` only when the branch contains no commits of its own relative to the run's starting base.
- Foreman saves and sends an ask for that URL and SHA. Only a matching `approved` answer permits a write. If Docket answers `out_of_date`, or GitHub shows a new head when Foreman checks an approval, Foreman asks about the new SHA if it matches the worktree. If it does not, the root gets a notice and can return to build. An `out_of_date` answer for an unchanged head, `answered`, `withdrawn`, `unanswered`, and permanent ask refusals also give the root a notice. A temporary `unavailable` refusal leaves the original ask pending. A wrong-pin approval does not satisfy the ask.
- The write is `gh api --hostname github.com --method PUT repos/<owner>/<repo>/pulls/<n>/merge -f sha=<approved-head> -f merge_method=merge`. The coordinator chose the [direct GitHub endpoint](https://docs.github.com/en/rest/pulls/pulls#merge-a-pull-request) over `gh pr merge`. In [`cli/cli/pkg/cmd/pr/merge/merge.go`](https://github.com/cli/cli/blob/trunk/pkg/cmd/pr/merge/merge.go), the `shouldAddToMergeQueue()` branch says `payload.auto = true` even without `--auto`. The direct endpoint checks the SHA at the write and does not support a merge queue. Foreman reports errors such as 409 for a later head change or 405 for a blocked merge. It does not switch merge methods, enqueue, or retry the write automatically.
- An HTTP success alone is not a finish. Foreman reads the same pull request back and requires `MERGED`, a merge commit, and the approved head SHA. A Docket answer of `merged` takes the read-only path and never authorizes a write. The `merged` finish names the approved **head**, not the merge commit.
- A restart while waiting replays any unacknowledged ask. A restart after an answer resumes the check. Once Foreman records permission to dispatch, recovery only verifies the PR. It does not repeat an interrupted PUT. If the only evidence after restart is that the PR is still open, the root gets a notice instead of an automatic retry. Foreman retries failed readback after a dispatched write, without repeating the write. If it already saved the finish, the existing outbox replays that finish until Docket acknowledges it.
- Stop before dispatch cancels the attempt. Foreman reconciles `stopping` from Docket's greeting before it resumes approval work. Once Foreman records permission to dispatch, Stop cannot recall the in-flight request. Foreman waits and sends `merged` if it can confirm the approved head merged, or `stopped` if the merge was refused or not confirmed. An unreadable GitHub result after dispatch leaves Foreman waiting for readback rather than guessing. Foreman saves root notices before delivery and reuses their IDs on retry.

## Verified

`ERL_FLAGS='+S 4:4' nice -n 19 mix precommit --seed 537815`: **175 tests, 0 failures**. The first merge test failed on the old open-PR refusal before the change. The final tests cover exact pinning, rejection of the wrong pin, all answer outcomes, head changes at both answer and write, GitHub refusal, a missing merge commit on readback, restart before and after dispatch, Stop at both points, the no-PR finish guard, and root/child permissions. An earlier run hit the startup test helper's 100 ms wait for a `progress` frame. The isolated test passed, and the full suite passed with the same seed after giving the helper the same 1 s bound as the other Herdr command assertions.

The final built release ran in scratch Herdr `t10ch`, with an ordinary worker terminal `t10cj`, real Git against a local bare repo, and stand-ins for Docket and GitHub. No API write appeared before the test approved the ask. The trace at `/var/tmp/foreman-r9-repeat.pFHKHr/` shows:

```text
Opened scratch PR #42
Foreman is checking the branch. Wait for its notice or for the run to finish.
ask foreman-3   https://github.com/acme/app/pull/42  aabdc311e1ad9fa7793e14affd8e68495b977540
answer          approved foreman-3                 aabdc311e1ad9fa7793e14affd8e68495b977540
GitHub calls    view, one PUT for that SHA, view
readback        MERGED, head aabdc311e1ad9fa7793e14affd8e68495b977540, merge 99477e8921e54787ecda444fc8574955519dd4e4
finish          merged                             aabdc311e1ad9fa7793e14affd8e68495b977540
snapshot        finished, terminals []
```

Both scratch terminals were removed.

## Repeat the release check

From the branch worktree, build the release and start it in a fresh scratch directory. The stand-ins are outside Git. The `insteadOf` setting makes the GitHub-shaped origin resolve to the scratch bare repo for Git. `PATH` sends `gh` calls to the stand-in.

```bash
export ERL_FLAGS='+S 4:4'
MIX_ENV=prod nice -n 19 mix release foreman --overwrite
src=/var/tmp/foreman-r9.vlpSGE
p=$(mktemp -d /var/tmp/foreman-r9-repeat.XXXXXX)
cp -r "$src"/{peer.py,worker.py,gh,smoke.exs,factory} "$p/"
git clone -q --bare "$src/checkout" "$p/origin.git"
git clone -q "$p/origin.git" "$p/checkout"
git -C "$p/checkout" remote set-url origin https://github.com/acme/app.git
git -C "$p/checkout" config "url.file://$p/origin.git.insteadOf" https://github.com/acme/app.git
rel="$PWD/_build/prod/rel/foreman"
release=$(hc run --json --bg --no-notify --no-parent --label scratch=1 --cwd "$rel" -- \
  env PATH="$p:$PATH" ERL_FLAGS='+S 4:4' RELEASE_DISTRIBUTION=none \
  FOREMAN_AGENT_NAMESPACE="r9-${p##*.}" FM_SCRATCH="$p" FM_RELEASE_BIN="$rel/bin/foreman" \
  bin/foreman eval 'Code.eval_file(Path.join(System.fetch_env!("FM_SCRATCH"), "smoke.exs"))' | jq -er .address)
```

Once `hc read "$release" --lines 8` shows `scratch Foreman ready`, find the one terminal with labels `scratch=1` and `ticket=scratch-r9`. Wait for its `READY` line before sending `LAND`. The worker commits, pushes to the scratch origin, opens the fake PR, and calls the release's `foreman done` command.

```bash
root=$(hc ls --json --label scratch=1 --label ticket=scratch-r9 | \
  jq -er '.terminals | if length == 1 then .[0].address else error("expected one scratch root") end')
hc read "$root" --lines 8
hc send "$root" LAND
```

Wait for the `ask` in `wire.jsonl` before touching `approve`. Check that `gh.jsonl` has no write yet.

```bash
jq -c 'select(.type=="ask")' "$p/wire.jsonl"
jq -e -s 'map(select(.[0]=="api")) | length==0' "$p/gh.jsonl"
touch "$p/approve"
```

Read the artifacts after the root terminal ends. If the snapshot still lists the terminal, repeat the last `jq` before cleanup.

```bash
jq -c '.' "$p/answer.json"
jq -c 'select(.type=="finish")' "$p/wire.jsonl"
jq -c '.' "$p/gh.jsonl"
jq -c '{state,headRefOid,mergeCommit}' "$p/pull.json"
jq -c '{status, last_outcome, terminals: .workspace.terminals}' "$p"/runs/*.json
hc kill "$release"
hc rm "$root"
hc rm "$release"
```

## Not verified

No live Docket, live GitHub pull request, model, or production startup command. The live GitHub behavior is based on the documented endpoint, not a real merge-queue or branch protection test. The crash tests kill the session with command doubles; they do not simulate a power cut, GitHub read-after-write lag, or a stalled external command.
