## Summary

Two faults from foreman's first day switched on, fixed together.

**1. Foreman assumed every project's base branch is `main`.** Dotfiles uses `master`, so its first run failed at once:

```text
dot-p3r: Run failed: git fetch failed (128). fatal: couldn't find remote ref refs/heads/main.
```

Foreman now asks the project's `origin` for its default branch when a run starts, saves it with the run, and uses it everywhere `main` was written in.

```diff
 start a run
+  base = git ls-remote --symref origin HEAD      # e.g. master
+  if none or not a valid branch name: fail "Could not determine origin's default branch."
-  fetch origin main
+  fetch origin <base>
+  save workspace.base_branch = <base>            # saved runs without it stay on main
 work pull request must be into   -main  +<base>
 records pull request opens into  -main  +<base>
 close-out and install need the checkout on  -main  +<base>
```

**2. Foreman changed the ticket id in the branch name.** `sk-04s.22` became `feat/sk-04s-22-<run>`, docket read the ticket as `sk-04s`, and refused the pull request (`WrongPull`). The id was also cut at 12 characters.

```diff
-branch: feat/sk-04s-22-<run>        # dot replaced, id cut at 12 characters
+branch: feat/sk-04s.22-<run>        # the exact ticket id
+a ticket id that cannot go in a branch name fails the start with a plain message
```

Docket's refusal message now reaches the lead agent, and foreman's own owner question after a failed close-out step:

```diff
-Docket refused the merge request (out_of_date).
+Docket refused the merge request (out_of_date). Cannot read the run's pull request: WrongPull. If you ask the owner, quote Docket's message.
```

Tickets: fm-2hj

## Try it

Nothing to run by hand before the merge: foreman is live and is not restarted onto this until no run would be lost. After that, approve a dotfiles ticket; foreman's screen should show `Worker foreman started in …` instead of the fetch failure, and its branch should carry the full ticket id.

## Evidence

- **Before:** a new test that starts a run in a scratch project whose `origin` default is `master` failed with `git fetch failed (128). fatal: couldn't find remote ref refs/heads/main`. New tests on `sk-04s.22` and `docket-uba.14` showed the rewritten and cut branch names, and the refusal text missing from the lead's notice and the owner question.
  **After:** `mix precommit` at `a51e1a0`: 274 tests, 0 failures, no warnings (run by the coordinator).
- The scratch path uses real Git with stand-ins for docket, GitHub and Herdr: start on `master`, switch origin's default to `main`, restart, reject a pull request into `main`, then the work pull request, records pull request, fast-forward and install all on `master`.

Not tested: a live run, live docket or GitHub, and a real install. The run for sk-04s.22 that is open now keeps its old branch name; this does not repair it.

## Merge Danger

**Door:** two-way

**Blast Radius:** starts

Every new run's start now makes one extra call to the project's remote, and branch and worktree names change shape for new runs. Saved runs keep working as before.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
