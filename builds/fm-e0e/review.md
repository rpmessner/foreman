# Review: fm-e0e — foreman can be left unattended

Reviewed `c0cfc66` and the follow-up `c8e1ac6` (which also merges main with PR 54) on `feat/fm-e0e-unattended` by the coordinator (t109g). Read every changed file under `lib/` in the first commit and the fix round's changes to `run_command.ex` and `runner_commands.ex`. Did not run the tests myself; the full checks run once, just before the merge.

## Standards
No critical or important findings left.
- Commands still go through one boundary (`RunnerCommands.System`), now with a time limit each. No script, no new setting.
- Found and fixed in `c8e1ac6`: foreman gained a dependency on GNU `timeout`, and without it the failure named the wrong program. It is now in the start-up check and reported as itself.
- Minor: the limits are constants (git 60 s, gh 15 s, hc 5 s). A first `git fetch` of a large repo on a slow line could exceed 60 s; the run would fail at start with "git fetch timed out." and can be started again.

## Spec
No critical or important findings left.
- Dead agents: every 5 s foreman asks Herdr about each active agent by address. Only `finished` for that address, or Herdr's explicit `not_found`, fails the run, with the worker, stage and terminal in the reason. Any other reply, error or timeout changes nothing. A child that has handed back, a stopping run and a root that has handed over to the merge gate are not checked. A dead child fails the whole run.
- Time limits: on expiry the whole process group is killed. A timed-out merge call keeps the saved "about to merge" state and goes to read-back only; the tests show exactly one PUT.
- Cleanup: after a confirmed merge and the saved finish, foreman removes the run's worktree and local branch only when the worktree is registered for that branch at its tip, has no uncommitted, untracked or ignored files, and the branch tip is contained in the merged head. It never forces. Otherwise it keeps both and prints why. Stopped and failed runs keep theirs. Remote branches are untouched.
- Found and fixed in `c8e1ac6`: the "could not check agent" line repeated on every sweep while Herdr hung; it now prints once until a lookup succeeds.
- The base branch stays fixed as `main`, as the brief allowed.

## Risk
- Failing a live run by mistake is the risk the ticket names. The rule is strict (same address reported finished, or not found), and Herdr being down is treated as unknown. Not proven against a real Herdr daemon restart: if a restarted daemon forgot its terminals it would answer `not_found` and runs would be failed. The build simulated outage only at the command boundary.
- Deleting: the branch delete is conditional on the tip it checked (`git update-ref -d <ref> <tip>`), and the worktree removal is unforced.
- Not proven: a real model, a real GitHub merge, power loss.

Findings: Standards 0 critical, 1 important (fixed), 1 minor. Spec 0 critical, 1 minor (fixed). Risk: one open question (Herdr daemon restart) to try before relying on it.
