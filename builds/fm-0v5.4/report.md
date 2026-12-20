# fm-0v5.4 — Command runner

## What changed

- `lib/foreman/command.ex` adds `Foreman.Command.run/2`. The caller supplies Bash text, a working directory, a positive millisecond deadline, and `:read_only` or `{:may_act, lookup_target}`. The call returns outcome data; it does not make holds or write docket records.
- Each attempt runs pi’s destination check and both house shell hooks before it starts the command. A refusal, missing hook, crash, invalid response, or timeout prevents the command from starting.
- `lib/foreman/command_watchdog.py` enforces the deadline outside the BEAM. It uses Python’s standard library to create a new OS session and SIGKILL only its recorded group. It keeps the leader unreaped until signaling to avoid hitting a recycled group ID, and on Linux reaps adopted children. The port’s EOF also triggers cleanup. There is no Mix dependency or release-time source-file lookup.
- A may-act timeout or crash returns `{:result_unknown, "result unknown: check <target>"}` without retry. A successful read-only lookup that returns JSON `mergeable: "UNKNOWN"` gets up to three guarded attempts. Ordinary failures are not retried.

## Evidence

The focused test command was `ERL_FLAGS='+S 4:4' nice -n 19 mix test --max-cases 4 test/foreman/command_test.exs`. The final focused run had 13 tests and zero failures. The required red observations were:

| Test | Red observation |
| --- | --- |
| `a hook refusal keeps the command from writing its marker` | Match failed: expected `{:refused, "block-sensitive-commit.sh", "refused by policy"}`, got `{:failed, :unimplemented}`. |
| `a missing hook fails closed` | Match failed: expected `{:hook_unavailable, "block-dangerous-shell.sh", reason}`, got `{:ok, %{stdout: "", stderr: ""}}`. |
| `a crashing hook fails closed` | Match failed: expected `{:hook_unavailable, "block-sensitive-commit.sh", reason}`, got `{:ok, %{stdout: "", stderr: ""}}`. |
| `a timed-out command kills both recorded PIDs without blocking a concurrent command` | `Task.await` returned `{:ok, %{stdout: "", stderr: ""}}` instead of `:timeout`. On green the second command completes while the first task is pending, and `kill -0` confirms both recorded PIDs are gone after timeout. |
| `a publish that acts then hangs returns result unknown and acts once` | Returned `:timeout` instead of `{:result_unknown, "result unknown: check PR 42"}`. On green the marker has exactly one append and both recorded PIDs are gone. |
| `an acting command killed by a signal has an unknown result` | Returned `{:failed, %{status: -9, stdout: "", stderr: ""}}` instead of result unknown. |
| `a transient lookup retries through the hooks before returning a settled answer` | Returned `{:ok, ...}` with `mergeable: "UNKNOWN"` rather than `"MERGEABLE"`; exhaustion similarly returned `:ok` instead of `:transient_exhausted`. `a real failure is not transient even if it prints UNKNOWN` passed before and after the retry change, with exactly one attempt. |

Additional checks: an unexpected destination-check response stopped the command; a separate test BEAM was killed by its verified OS PID and both PIDs in its command group disappeared before their 8-second deadline; excessive output from a may-act command returned result unknown. No `foreman-command-*` scratch directories remained under `/tmp` after the gates.

### Hook contract and merge refusal

The live destination checker took `{command, cwd}` JSON on stdin. `printf safe` exited 0 with `allow` on stdout; a harmless payload naming an approval-store destination was refused on stderr with exit 1. Both live shell hooks took `{tool_name: "Bash", tool_input: {command}, cwd}` JSON on stdin and exited 0 for `printf safe`. The dangerous-shell hook returned exit 2 and a `BLOCKED:` diagnostic for an inert invalid merge payload. The sensitive-commit hook returned exit 5 for malformed JSON. None of the probed payloads were executed as shell commands.

For acceptance 4, the test used a real `git init` and `docket init` under temporary HOME and XDG config/data directories. It exercised the real `block-dangerous-shell.sh`, which called `merge-approval.py` and returned exit 2 with `No approval on record … Wait for owner approval of the current head.` The `docket` stub supplied `pull checkout` (tracked scratch path) and `pull show` (version 1, pinned head, approved false, reason missing). The `gh` stub’s marker never appeared. Read-only live CLI probes against the fictional URL showed the same response shapes with reason `unconfigured`; a live-CLI merge refusal was not exercised. No scratch repo registration, real merge, push, or owner action ran.

## Review findings

- **Standards — ready.** Checked root and local rules, the Mix formatter, and the review baseline. No open Critical or Important findings. `step/3` and the build machine are untouched; the watchdog is OS plumbing behind the command seam, not a second stage machine. The test waits are bounded and do not use `Process.sleep`.
- **Spec — ready for this slice.** Checked decisions 31–32 and the command seams of acceptance 4, 6, and 7. No open Critical or Important findings. Build holds, lookup-before-resume orchestration, and routing future runner effects through this seam belong to later slices. The module never retries a may-act command on its own.
- **Risk — ready on the tested Linux host.** Proof level 4: the public call tests verify guard refusal with no side effect, timeout isolation, group cleanup on timeout and abrupt BEAM death, and no repeated acting attempt. Commands that deliberately start a new process group are outside the group cleanup contract. macOS execution was not verified. No concurrent shared config, repo data, or ticket files were changed.

## Commit and final gates

Passing HEAD: `eb1ef05d1cb06e25f944d68be0316427e6507065`. The worktree is clean and `git diff` against the brief’s base lists no `tickets/` changes. No Herdr test terminals were started.

```sh
cd ~/dev/utils/foreman
ERL_FLAGS='+S 2:2' nice -n 19 python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-0v5.4 --gate 'mix precommit' --gate 'mix test --max-cases 4' --gate 'mix test --max-cases 4' --gate 'mix test --max-cases 1'
```

Output: `check_gate fm-0v5.4: ok` and `gates feat/fm-0v5.4-command-runner: ok`. `builds/fm-0v5.4/gates.json` records exit 0 for all four commands at that HEAD. The visible precommit run reported 53 tests, zero failures, and no compile warnings.
