# fm-0v5.35 review

Verdict: pass

Self build by the coordinator (Claude Code, Fable 5.2). Reviewed my own diff on `chore/fm-0v5.35-pin-bump` against `b1ecc3e`.

Checks run in the build worktree:

- `mix foreman.factory.generate --check`: `factory: 11 stages, 9 workers, 0 errors`, no drift warning.
- `factory.pin` digest `efcb5f77…` equals `sha256sum` of the live skills `factory/factory.yaml` at `545626f`.
- `mix foreman.model.check`: "Model checking completed. No error has been found.", 5846 distinct states.
- `mix test test/foreman/factory_generator_test.exs`: 13 tests, 0 failures.
- The generated diff is the two new rows, the new event in the fallback hold row, and renumbered state sets in the doc.

## Standards

No findings.

## Spec

- Minor: wider than the ticket first said. The model fragment and the TLC arguments had to change for the model check to accept the table; noted on the ticket.

## Risk

- The model gives the new event the payloads passes and fails and no data change. `MergeOnlyApprovedHead` still holds because both rows keep the `approve_names_current_head` guard.
- `-Xss16m` only raises a limit; the check's result is unchanged on the old table.

Not verified here: the watcher on a release built from this pin; that follows the merge.

Findings: 1 minor (Spec), no blockers.

Round 2: the first gate failed on `test/foreman/factory_snapshot_test.exs`, which names the appended row by number (47, now 49). Fixed in `21eba1f`; that file passes (4 tests) and the second gate run passed all tests. Reviewed the one-line diff: no findings.
