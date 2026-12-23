# fm-0v5.22 review, round 1

Reviewed `fix/fm-0v5.22-replay-resume-done` at `682fe43` against base `b0f099e`, by the coordinator (t5cj). Brief: `builds/fm-0v5.22/brief.md`. Report: `builds/fm-0v5.22/report.md`.

Checked here, not taken from the report: read the whole diff (`hold.ex`, `runner_test.exs`, `README.md`; nothing else changed); ran the four `resume_status` tests and the replay, hold-remains and mismatch tests on the branch (17 tests, 0 failures); traced `observe_resume/1` after a recorded attempt. The full suites, the real `instruct.py` scratch run and `mix precommit` are the build's runs; the gate receipt pins `682fe43`.

## Standards

No Critical or Important findings.

- Minor: `claim_resume_replay/3` verifies its append by comparing the loop file's previous bytes as a prefix. It is strict and fails closed, but it depends on `loop_record.py` appending exactly one `- Runner:` line.

## Spec

Meets the brief. No table, pin or generated file changed. The rerun happens only when `matching_completed_resume?` holds and the docket hold waits on `instruction:<this stop>`, rechecked before and after the attempt receipt. The receipt (`worker: resume-release`, `outcome: attempted:<resume id>`) is written and read back before the call, so a second attempt cannot happen after a poll or a restart, and a crash between receipt and call is treated as attempted. Recovery is logged only after the hold reads back clear. The first-time resume path is unchanged. The runner still never calls `docket release`.

After a failed replay, `observe_resume/1` falls through to the first-time branch, which needs a pending resume instruction; a completed resume is not pending, so nothing fires until the hold is cleared by hand. Covered by the "not retried on polls or restart" test.

## Risk

The fact it is safe because of: `done` is rerun only for a resume that matches this build's own stop hold, at most once. Shown by the mismatch test (wrong stop, round, terminal, newer stop, unfinished stop, another instruction's hold, unrelated hold: zero calls) and the one-call-over-two-starts test.

- Minor, accepted: the loop record and docket are not one transaction; a concurrent outside edit is detected at readback, not prevented.
- Not verified by anyone: clearing a live docket hold this way.

Verdict: pass. Standards 1 Minor, Spec 0, Risk 1 Minor.
