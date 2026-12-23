# fm-0v5.24 review

Verdict: pass

Reviewed `1c48bc3398e9980ed74346bdfad95867da23f34b` on `chore/fm-0v5.24-pin-send-back` against `45a44e3`. Coordinator review, axes run in order.

Checked by the coordinator in the build worktree:

- `factory.pin` digest `7aac0ec7…` equals `sha256sum` of the live `factory/factory.yaml` in the skills checkout (skills main `758a769`).
- `mix foreman.factory.generate --check`: 11 stages, 9 workers, 0 errors.
- Research, send-back and watch tests in `test/foreman/runner_test.exs` plus the generator, snapshot and TLC test files: 60 tests, 0 failures.

## Standards

No Critical or Important findings.

- Minor: `Records.research_terminal/2` re-parses `loop.md` text by splitting on `- Round HEAD:` and `- Restart:` to mirror dispatch's choice of terminal. It is a second copy of a dispatch rule; it fails closed (no address means not retired).
- Minor: `Records.research_send_back/1` recognises the move by dispatch's reason sentence and evidence prefix. A reworded reason in skills makes the row never fire and the watcher report a disagreement, which is safe and visible.

## Spec

No Critical or Important findings. The row is tabled exactly as skills merged it; 989 existing choices unchanged, 23 new ones all for `research_sent_back`. Accept still retires; a consumed Send back cannot prepare twice.

- Minor: sk-xr6.65 (typed abandon guard) was not on skills main at the gate, so it is not in this pin. The table goes stale again when it merges.

## Risk

No Critical or Important findings. Safe because a prepare needs a current Send back, three resources verified gone, and an attempt receipt written and read back before the script runs; an attempt without dispatch's stage row holds instead of retrying. Covered by the two interrupted-prepare tests.

- Minor: watch replay trusts dispatch's recorded move as proof the old resources were gone, because the live resources may belong to the new build by then. Stated in a comment.
- Not exercised: a real owner Send back, a real builder launch, an owner answer changing during prepare.

Findings: Standards 2 Minor, Spec 1 Minor, Risk 1 Minor (worst: copied dispatch sentences).
