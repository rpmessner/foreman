# fm-0v5.36 review

Verdict: pass

Self build by the coordinator (Claude Code, Fable 5.2). Reviewed my own diff on `feat/fm-0v5.36-regate` against `2b212b9`.

Checks run in the build worktree:

- Red first: before the change, "a stale approval whose regate fails goes back to review" ended `:held`, and the second-refusal test saw one `approved` call and no regate.
- `mix compile --warnings-as-errors` clean; `mix test test/foreman/runner_test.exs`: 240 tests, 0 failures.

## Standards

No findings. The table still chooses the row: the runner only measures the regate and steps `approval_gates_stale`; `regate_passes` and `regate_fails` already existed in `Foreman.BuildGuards`. The reroute follows the existing `routing_requires_review` pattern in `Build.transition/3`.

## Spec

No findings.

- Stale refusal ("missing gates", "gates ran against another base") → one `closeout.py regate`, then row 27a (approved again, guarded merge) or 27b (review).
- Any other refusal holds with no regate. A second stale refusal on the regated row holds; the regate is not repeated.
- Watcher: a gate check logged at merge-approval for the published head replays as `approval_gates_stale` with that result.

## Risk

- Minor: the refusal is recognised by its text in `closeout.py` stderr. If skills rewords it, the runner falls back to today's hold, not to a wrong merge.
- Minor: in the watcher, a regate that failed leaves no approval record, so the approved head is inferred from the regate and marked as an inferred input.
- Not verified here: a real stale approval in a live driven project; the tests use the stubbed scripts.

Findings: none blocking.
