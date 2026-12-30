# fm-2hj round 17: corrected post-merge finish

Commit `0af2c26` on `feat/fm-2hj-r17-finish`. No push, deployment, or ticket change.

## What changed

- Checks, records, and after-merge attestations use the former on behavior without a switch. The settings loader rejects the old key just like any unknown key. Remove it from `foreman-run/settings.json` before starting an upgraded runner. The README had no off-mode instructions to remove. `git grep` finds the old key only in the round 16 build report.
- Foreman keeps the verified work merge, approval pin, and command results until Docket acknowledges the post-merge finish. A restart replays the exact pending frame. A definite refusal for missing steps retires that frame; the next finish gets a new ID, the original approved head, and every successful after-merge command. Non-merge finishes are unchanged. This does not reconstruct approval or command state that an older Foreman already discarded.
- A correction runs only the exact commands in Docket's refusal, in order, with the install's fast-forward and 30-minute rules. Foreman saves intent before starting each command and saves each success before starting the next. It compares command names after trimming surrounding whitespace, as Docket does, but leaves the executed and reported strings unchanged. Any already named or completed command stops the round before running anything, as does any third missing-steps refusal. An unrelated or malformed terminal refusal is logged and leaves the run open without another attempt. `unavailable` still retries the same frame ID.
- The reader takes commands from the trailing `missing: <JSON string>` lines, or from the complete legacy Rust debug set. Delete the legacy decoder once docket-uba.12 is installed. Current Docket can acknowledge an empty report without sending a missing-steps refusal; correction from an empty first report depends on docket-uba.12. The recorded `f-16` fixture is replayed literally; the real-run tests check the cumulative report.

## What the owner sees

The run files one question on its own ticket, titled **A step after the merge could not be finished**, without options. For example:

> test-1 merged, but this step did not finish: "task verify". It failed (exit 7). Foreman will not try it again by itself.
>
> End of output:
> last line

A timeout says “It ran out of time after 30 minutes.” A restart with no saved result says “Foreman was interrupted while it ran, so the result is unknown.” Foreman includes up to 500 characters from the output tail when available; it cannot recover output that died with the old command job. A repeated command says “Docket asked for a step Foreman has already accounted for.” A third refusal says “Docket asked for another step after two corrections.” If Git cannot reach the required commit, the question includes the checkout failure rather than running the command elsewhere. The run waits for an answer, withdrawal, or set-aside, then finishes `failed` with the same text. The answer is not permission to retry. If Docket refuses the question itself, Foreman logs the refusal and sends the failed finish; if Docket is already stopping the run, it cannot accept a new question and Foreman prints the reason instead.

## Verification

- Red on the original runner: the refused finish produced no corrected frame and attempted workspace cleanup. Replaying the new tests against the base in scratch also failed all six selected regressions, including literal `f-16`, failed/timeout/interrupted corrections, and correction from an empty list. The cap and previously completed-install tests separately went red on the first implementation: it sent another merged finish instead of a question.
- `ERL_FLAGS='+S 4:4' nice -n 19 mise exec -- mix precommit`: **258 tests, 0 failures**, no warnings. `git diff --check` passed. Real temporary Git tests cover the merge checkout, cumulative attestations, the two-round cap, no repeat of completed commands, exit/output tail, the shortened timeout, and an unrelated refusal. Restart tests cover a saved first finish, a saved refusal before dispatch, an in-flight shell command held on a FIFO, the corrected finish, the owner question before and after ACK, and the failed finish. The interrupted shell was allowed to complete, not signalled by Foreman. Cleanup ran only after the finish ACK in the post-merge tests.
- No built-release Herdr trial, real `docket connect`, live forge call, real project install, or host power-loss test. The restart tests replace the Session and keep the saved run folder; they use a stand-in Docket peer and forge. To try the focused cases safely, run `mise exec -- mix test test/foreman/connect_runner_test.exs test/foreman/connect_conversations_test.exs test/foreman/connect_missing_commands_test.exs` in the worktree.
