# fm-0v5.30 review

Verdict: pass

Self build by the coordinator (Claude Code, Fable 5.2). Reviewed my own diff on `feat/fm-0v5.30-typed-abandon` against `e781097`, axes in order.

Checks run in the build worktree:

- `mix foreman.factory.generate --check`: `factory: 11 stages, 9 workers, 0 errors`, no drift warning. `factory.pin` digest `f409a4d5…` equals `sha256sum` of the live skills `factory/factory.yaml` at `f842e27`.
- Abandonment tests (6): 0 failures. An accepted abandonment of the current build logs end, retires once, records one outcome and writes receipts `attempted, retired, handled`, with no repeat after restart and no hold. The outcome waits while the worktree still exists and is recorded once it is gone. An outcome that docket does not list as handled is not receipted. Power loss after the end write resumes with one retire and one outcome. Thirteen non-matching cases do nothing.
- Model: 23 TLC and model tests, 0 failures, including the new rule `AbandonRequiresPendingAbandonment` and its mutant (guard removed breaks the rule).
- Watch: "watch agrees with a coordinator's recorded abandon" passes; with `replay.ex` reverted it fails (the watcher would have disagreed with every retire without a pull request).
- Watch, replay, tally and every non-runner test file: 143 tests, 0 failures before the last test fix.

## Standards

No Critical or Important findings.

- Minor: the test stub gains a `$stage_fixture` branch that appends a stage line for `loop_record.py stage`, so the full flow runs without a canned evidence string.

## Spec

No Critical or Important findings. The guard requires kind `abandon`, state `pending`, the same ticket, and the brief and first terminal word that `loop.md` names, as skills' `matches_abandon_build` does. Before logging end the runner re-reads `docket instruction list <ticket> --json` and requires the identical row. The outcome is written only after worktree, branch and terminal are verified gone.

- Minor: a reason, id or acceptance containing a line break is refused (it is passed as one argument and logged on one line). Such an abandonment would wait without a notice.
- Minor: two pending abandonments for one ticket are treated as none.
- Minor: watch replay cannot check a past abandon against docket; it takes the recorded end as the fact, as it does for recorded launches, and says so in the watch line.

## Risk

No Critical or Important findings. The costly mistake is retiring the wrong build. It is guarded three times: go-state's own match, the guard on the facts at the transition, and the re-read under the repo lock just before `log_end`; the retire itself still runs only from a recorded end whose evidence passes the same check against the brief. The outcome call is followed by a read of docket's list, and only a `handled` row for the same id and acceptance is receipted, so a crash between the call and the receipt is safe to repeat.

- Not verified: a real abandonment accepted in docket, a real `closeout.py retire --abandon`, and the real `instruct.py abandon-outcome` (stubbed); the serial suite.

Findings: Standards 1 Minor, Spec 3 Minor, Risk 0.
