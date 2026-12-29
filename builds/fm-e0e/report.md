# fm-e0e — Unattended Foreman

Commit `c0cfc66` on `feat/fm-e0e-unattended`; worktree clean. No push, ticket change, or production Docket connection.

- Every five seconds after the preceding sweep, Foreman checks active agents in saved root/child stacks by address. Only matching `hc get` `finished` or Herdr's explicit `not_found` fails the run. A dead child fails the whole run and names its worker, stage, and terminal. A child that handed back a result, a stopping run, and a root that handed off to the merge gate are not treated as dead. A failed or timed-out Herdr lookup leaves the run unchanged.
- GNU `timeout` kills the command process group after 60 seconds for Git, 15 for `gh`, and 5 for `hc`. No new settings. A timed-out merge PUT leaves the saved dispatch in place and goes to read-back only for that dispatch. The existing manual reapproval flow and `main` base stay unchanged.
- After saving a confirmed merged finish and ending its agents, Foreman removes only the run's registered worktree and recorded local branch. It checks for uncommitted files and for a branch tip contained in the approved head, removes the tree without force, and deletes the ref only if it still has the checked tip. If any check fails, Foreman stops cleanup and prints why. It keeps started worktrees on stop or failure and does not touch remote branches. Rollback of an unclaimed launch is unchanged.

## Verification

`ERL_FLAGS='+S 4:4' nice -n 19 mix precommit`: **193 tests, 0 failures**. `git diff --check` passed. Before the fix, closing and removing a scratch terminal left the saved run `working`. The focused root test first failed because Foreman never asked Herdr; the process test returned success instead of timing out; the timed PUT test received a notice rather than a read-back; the cleanup integration tests saved the merged finish but never reported cleanup.

The suite covers confirmed dead root and missing child, a probe racing intentional child retirement, unavailable/ambiguous Herdr, a death during shutdown, timeout killing both a shell and its child, one timed-out PUT followed by reads, and real Git cleanup with clean, dirty, diverged, and stopped worktrees. The release checks also verified that failed runs keep both worktree and branch.

Built with `ERL_FLAGS='+S 4:4' MIX_ENV=prod nice -n 19 mix release foreman --overwrite`. Seven release scenarios passed with real Herdr 0.1.23, real Git, stand-in Docket and `gh`, and scratch workers. The hung `gh pr list` was reported about 17 seconds after the agent's `DONE` input (15-second command limit plus CLI/poll time). Foreman reconnected to Docket while it was hung; the `gh` process was no longer running afterward. In the timed PUT case the stub recorded `pr list → pr view → PUT → pr view`, with exactly one PUT. Scratch terminals and repositories were removed.

```text
20:30:46 scratch-e0e-dead: Run failed: Agent root at work (t10f1) ended without foreman done.
20:30:54 scratch-e0e-restart: Run failed: Agent root at work (t10f3) ended without foreman done.
20:30:56 scratch-e0e-stop: Run finished (stopped).
20:31:00 scratch-e0e-merge: Merged e89cbc3.
20:31:00 scratch-e0e-merge: Removed the merged worktree and local branch.
20:31:04 Not connected to docket; trying again.
20:31:04 Connected to docket.
20:31:19 scratch-e0e-hang: Could not finish the run: gh pr timed out.
20:31:38 scratch-e0e-merge-timeout: Could not update the run; trying again: gh api timed out. The merge result is unknown; checking GitHub without another write.
20:31:43 scratch-e0e-merge-timeout: Removed the merged worktree and local branch.
20:31:54 scratch-e0e-hc-timeout: Could not check agent t10fg: hc get timed out.
20:31:55 scratch-e0e-hc-timeout: Run finished (stopped).
```

## Repeat

From the build worktree with no other `foreman run` active. The launcher puts the stand-ins first on `PATH`; do not run the release against the real Docket for this check. The fixture and full screen/wire captures are in `/var/tmp/foreman-e0e-assets.rkSt6H/` (`verified.txt`, `*.screen.txt`, `*.wire.jsonl`, `*.github.jsonl`).

```bash
ERL_FLAGS='+S 4:4' MIX_ENV=prod nice -n 19 mix release foreman --overwrite
assets=/var/tmp/foreman-e0e-assets.rkSt6H
seed=$(mktemp -d /var/tmp/foreman-e0e-seed.XXXXXX)
git -C "$seed" init -qb main
git -C "$seed" -c user.name=Scratch -c user.email=scratch@example.invalid commit -q --allow-empty -m Base
for mode in dead restart stop merge hang merge-timeout hc-timeout; do
  bash "$assets/smoke.sh" "$PWD/_build/prod/rel/foreman/bin/foreman" "$seed" "$mode" || break
done
/usr/bin/rm -rf -- "$seed"
```

Expect `PASS` for all seven modes. `dead` closes a real scratch terminal with `hc kill`; `restart` ends and removes its terminal while the runner is down. `stop` and `hc-timeout` check preservation; `merge` and `merge-timeout` check removal. No real model, GitHub merge, Herdr daemon restart, or power loss was tested. The Herdr outage case was simulated at the command boundary without stopping the shared daemon.

## After review

Merged `origin/main` (`e141f85`, includes PR 54) on `c8e1ac6` and kept `agent_args` working. `foreman run` names GNU `timeout` in its missing-program check; the command boundary reports `Could not find timeout.` if it is missing there. Foreman prints a lookup timeout only once per run until a sweep gets a live reply without another timeout. A live sibling does not reset a still-failing lookup.

`ERL_FLAGS='+S 4:4' nice -n 19 mix precommit`: **200 tests, 0 failures**. The new tests first failed on the repeated warning and the misattributed lookup error. During full checks I also made the restart test wait for the answer notice to be saved as delivered before shutting down, and taught the process test that Linux `/proc` can return `ESRCH` as an exiting process disappears.

The rebuilt release passed the merge check again. `hc-dedup` (run it like the other modes above) produced one warning across repeated hung sweeps, then one new warning after restoring and re-stalling Herdr. See `hc-dedup.screen.txt`; the run stayed live until the explicit stop. The smoke harness initially raced `hc rm` against runner exit; I checked both terminals had finished, removed them, and changed the fixture to wait for `state: finished` before removing the runner. No scratch terminals or repos remain.
