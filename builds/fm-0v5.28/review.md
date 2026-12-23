# fm-0v5.28 review

Verdict: pass

Self build by the coordinator (Claude Code, Fable 5.2). Reviewed my own diff on `feat/fm-0v5.28-typed-relay` against `0b4ca61`, axes in order.

Checks run in the build worktree:

- Red first: with only the tests changed, 4 of 5 targeted tests failed (old packet path and packed `outcome`).
- Green: every test between the question and relay sections of `test/foreman/runner_test.exs` plus the other tests that use the question fixtures: 43 tests, 0 failures, with warnings as errors. Then 7 target tests (three existing, four new packet cases): 0 failures.
- Real skills scripts: the packet test runs the real `validate_result.py answerer-packet` on the packet the runner wrote (exit 0), and every relay test reads the pin back through that real validator. In a scratch docket repo the real `loop_record.py runner probe-1 result` accepted `{"worker","path","outcome":"owner","digest":<64 hex>,"question_id":"demo-q-0123456789abcdef"}` and printed `probe-1: runner result`.

## Standards

No Critical or Important findings.

- Minor: the test stub `dispatch.py` now hands `validate_result.py answerer-packet` to the real skills validator, so the relay tests need `FOREMAN_SKILLS_CHECKOUT`, which the suite already requires.

## Spec

No Critical or Important findings. Receipt: `outcome` is `answered` or `owner`, with `digest` always and `question_id` for an owner answer. Packet: the JSON object from skills' spec at `evidence/runner-answerer-<round>.json`; no `Relay target:` line is written or read.

- Minor: receipts in the old packed form no longer match (`matches_receipt` compares the typed fields), so a build with one would hold as an invalid result. Drive has never been enabled, so none exist outside tests.
- Minor: the packet no longer carries the prose instructions the other workers' packets have; the answerer's instructions live in skills' `factory/workers/answerer/worker.md`, which already tells it to read the packet's question, inputs and result path.

## Risk

No Critical or Important findings. The two comparisons the relay's safety rests on are unchanged: the stored pin must equal the live terminal (`target/2`, before the attempt and again before the send), and the result bytes must equal what was validated. New: the packet's `ticket` and `round` must match, and the file must decode to exactly what the validator printed. Covered by the seven target tests (finished, changed address, replaced process, packet without target, malformed target, another round, prose target): each holds and sends nothing.

- Not verified: a real answerer model reading the JSON packet; the serial suite.

Findings: Standards 1 Minor, Spec 2 Minor, Risk 0.
