## Summary

Adds `Foreman.Command.run/2`, the one entry point for every external command the runner will run. Nothing calls it yet; the build machine that turns its outcomes into holds comes with later tickets.

```text
Foreman.Command.run(command, cwd:, timeout:, effect: :read_only | {:may_act, "what to check"})
  for each attempt
    check-file.py + docket-owner.py        # destination check, as pi's house-guard runs it
    block-dangerous-shell.sh               # includes the merge-approval check
    block-sensitive-commit.sh
      refusal            -> {:refused, hook, reason}          command never starts
      missing / crashed  -> {:hook_unavailable, hook, why}    fails closed
    bash --noprofile --norc -c command     # under an OS watchdog, own process group
      exit 0             -> {:ok, %{stdout, stderr}}
      nonzero exit       -> {:failed, ...}                    not retried
      deadline, read-only -> :timeout                         group killed
      deadline, signal or lost watchdog, may-act
                         -> {:result_unknown, "result unknown: check <what>"}   never repeated
      mergeable UNKNOWN, read-only -> up to 3 attempts, then {:transient_exhausted, ...}
```

The deadline is enforced outside the BEAM by a small Python standard-library watchdog (`lib/foreman/command_watchdog.py`, compiled into the module): it starts the command in its own session, kills the whole group with SIGKILL at the deadline, and does the same if the BEAM dies.

Tickets: fm-0v5.4

## Try it

```sh
mix precommit
mix test test/foreman/command_test.exs
```

Expect 13 command tests passing, 53 in all. There is nothing to see in the running release yet.

## Evidence

- **Before:** no way to run a command; each seam's test was seen red first (for example the hook-refusal test got `{:failed, :unimplemented}`, the hang test got `:ok` instead of `:timeout`).
  **After:** `mix precommit` at `eb1ef05`: `53 tests, 0 failures`, no warnings; also passes twice with `--max-cases 4` and once with `--max-cases 1`. Re-run by the coordinator: `53 tests, 0 failures`.
- Hook refusal: the stub command's marker file is never written.
- Timeout: both recorded PIDs (command and its child) are gone after the deadline, and a second command completes while the first hangs.
- Acts then hangs: returns `result unknown: check PR 42` and the marker shows exactly one append.
- BEAM killed mid-command: the command's group is gone before its own deadline.
- Merge refusal (acceptance 4): the real `block-dangerous-shell.sh` and `merge-approval.py` refuse a pinned `gh pr merge` with "No approval on record"; the stub `gh` is never called.

Not verified: the merge refusal used a stub `docket` answering `pull checkout` (tracked) and `pull show` (not approved), because a scratch project is not in the owner's docket config; a refusal through the live docket CLI was not exercised. macOS was not run.

## Merge Danger

**Door:** two-way

New module with no callers; reverting removes it.

**Blast Radius:** tests

`mix precommit` now needs Python 3, the installed house hooks in `~/.claude/hooks` and the skills checkout's `pi/house-guard/check-file.py` at `~/dev/utils/skills` (overridable by config). On a machine where the skills checkout lives elsewhere, commands fail closed until that path is configured.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
