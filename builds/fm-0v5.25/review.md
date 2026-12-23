# fm-0v5.25 review

Verdict: pass

Reviewed `0d7fb171b2d405fd9a413857de0f67d6ecb36913` on `fix/fm-0v5.25-stale-watch` against `8a96f07`. Coordinator review, axes run in order.

Checked by the coordinator in the build worktree:

- `mix foreman.factory.generate --check`: 11 stages, 9 workers, 0 errors, no drift warning (live skills table equals the pin today).
- `test/foreman/runner_test.exs:318:334:545:736`, `tally_test.exs`, `factory_snapshot_test.exs`: 16 tests, 0 failures.

## Standards

No Critical or Important findings.

- Minor: `Watch.compare/7` passes `status == :matches` to replay, so an unreadable live table (`:unavailable`) is compared with the digest guard false. A start to select move would then be recorded as a disagreement and filed. Rare (the skills file would have to be unreadable), but it is the same false-bug shape this ticket removes for the stale case.

## Spec

No Critical or Important findings. Stale changes are skipped with one notice naming both digests, no watch line and no bug; matching digests behave as before; the generator check warns without failing. The no-line fallback and the missing stale count were agreed with the coordinator after the real `loop_record.py runner` refused a non-boolean `agree`.

- Minor: the skip is held only in the running watcher's cursor. After a restart the skipped moves are replayed against whatever table the restarted release pins. Correct when that pin is the table the moves were made under; wrong if the table changed twice in between. Stated in the README.

## Risk

No Critical or Important findings. Safe because only a successfully read, unequal digest suppresses a comparison, and with equal digests a real disagreement still writes a line and files a bug (test at line 545, kept green and shown red by mutation).

- Not verified: the built release's own discovery and poll loop with a stale table. The build's scratch run was refused by the shell guard and waived; the coordinator checks the real release at watcher restart.

Findings: Standards 1 Minor, Spec 1 Minor, Risk 0 (worst: unreadable live table still compared).
