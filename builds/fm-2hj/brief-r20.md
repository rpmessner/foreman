# fm-2hj round 20: use each project's own default branch

Owner instruction 0608046d30e1 (2026-12-30). You are a build session. Work only in this worktree:
`/home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-r20-default-branch`, branch `feat/fm-2hj-r20-default-branch`, cut from `origin/main` at `dafee1e`.
Your coordinator is Herdr terminal `t109g`. Send questions and your report path with `hc send t109g "<text>"`.

## The failure

Foreman is switched on for everyday use. At 19:47:09 EST docket offered it dot-p3r in dotfiles and the run failed at once:

```
dot-p3r: Run failed: git fetch failed (128). fatal: couldn't find remote ref refs/heads/main.
```

Dotfiles' default branch is `master`. Foreman assumes `main` everywhere.

## What to build

Foreman uses each project's own default branch everywhere it now assumes `main`. Places seen on `origin/main`:

- `lib/foreman/connect/runner.ex`: `@origin` (line 7), the start fetch (18), the error text (54), and the root prompt wording "open a pull request into main" (about 422).
- `lib/foreman/connect/pull_request.ex`: `"baseRefName" => "main"` (343) and the error text (364).
- `lib/foreman/connect/records.ex`: fetch and rev-parse (79, 81), the text at 172, `--base main` (206).
- `lib/foreman/connect/closeout.ex`: `ready_to_advance` requires `HEAD` to be `refs/heads/main` (85) and its error text (91). This is also the install check.

Check for others (`rg -n '\bmain\b' lib`), including anything reached from `.agents/closeout.toml` handling (`target = "main"` there is the project's own setting; leave its meaning alone).

How to find the default branch is your design choice. Constraints:

- Ask the project's `origin`, not a foreman setting: for example `git ls-remote --symref origin HEAD`, or the local `refs/remotes/origin/HEAD` with a fallback. Say which you chose and why. A project where it cannot be determined fails the step with a plain message; do not silently fall back to `main`.
- A run must use one base branch for its whole life, including after a foreman restart. A saved run from before this change (no base recorded, if you record one) keeps working as `main`. Note `Foreman.Runs.valid_workspace?/1` is strict about the workspace keys.
- Validate the branch name before putting it in a ref or a `gh` argument.
- Keep the six docket messages unchanged. No docket command except `docket connect`. No new scripts. No change to files under `priv/docket_connect/`.
- Smallest change that works. No refactors beyond what this needs.

## Tests (test first)

Reproduce the failure first: a test that starts a run in a project whose `origin` default branch is `master` and fails today with the fetch error. Then cover the full path against a `master` project: start, pull request base, records pull request, and close-out (fast-forward and install check). Keep the existing `main` tests passing unchanged in meaning.

House rules: zero compile warnings, no `Process.sleep` in tests, no `String.to_atom` on input. Plain `mix` cannot find `erl` in some shells; use `mise exec -- mix …`. Run `nice -n 19 mise exec -- mix precommit` before you report.

Update `README.md` only where it tells a reader the base is `main`.

## Do not

- Do not push, open a pull request, or touch any other checkout or worktree. The coordinator publishes.
- Do not run `foreman run`, and do not touch the live foreman in Herdr terminal `t10m1` or its runs folder `~/.local/state/foreman-run`. Any trial uses scratch folders and stand-in docket and Herdr, as the existing tests do.
- Do not run `docket connect` against the real docket.
- `rm` fails in this shell; use `/usr/bin/rm` for throwaway deletes.

## Report

Commit in small steps on the branch. Write `builds/fm-2hj/report-r20.md` in this worktree and commit it: what changed and where, how the branch is found, the red-then-green evidence, the exact `mix precommit` result and head commit, what was not tested, and anything you saw that looks wrong but left alone. Then `hc send t109g` the report path.
