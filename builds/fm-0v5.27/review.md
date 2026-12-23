# fm-0v5.27 review

Verdict: pass

Self build by the coordinator (Claude Code, Fable 5.2). Reviewed my own diff on `fix/fm-0v5.27-unreadable-table` against `675500f`, axes in order.

Checks run in the build worktree:

- Red first: the new test at `test/foreman/runner_test.exs:376` failed with two disagreement watch lines (`"compiled digest currently matches false"`, `runner_to: nil`) where it expected none.
- Green: `mix test --warnings-as-errors test/foreman/runner_test.exs:318:334:376:577`: 4 tests, 0 failures (matching digests agree; stale digest skips; unreadable waits then compares; a real disagreement still files a bug).

## Standards

No findings. Three small edits: `Digest.live_status/1` prints one notice per start for an unreadable file; `Watch.compare/7` returns `:unavailable` and the reduce halts without advancing; the stale and matching branches are unchanged.

## Spec

No Critical or Important findings.

- Minor: the ticket said later changes are compared once the file is readable. This does slightly more: the cursor is kept, so the moves made while the file was unreadable are compared too. That is the safer reading (no gap in a build's watch lines) and the test asserts it.

## Risk

No Critical or Important findings. Unlike the stale case, nothing is skipped: an unreadable file only delays comparison. If the file never becomes readable the watcher compares nothing, which the single notice reports.

- Not verified: the serial suite; the running watcher (needs a rebuild and restart).

Findings: Standards 0, Spec 1 Minor, Risk 0.
