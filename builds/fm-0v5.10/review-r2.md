# fm-0v5.10 follow-up review (round 5)

Verdict: pass

Reviewed `cf7646dcc2b721d3bebd787a33245a2e3826f809` on `feat/fm-0v5.10-design-question-tryit` against `a154116c8c94da98bea0285d4307d7e7fd652c35`. Coordinator review, axes run in order.

Checked by the coordinator in the build worktree:

- `mix foreman.factory.generate --check`: 11 stages, 9 workers, 0 errors.
- 12 focused tests in `test/foreman/runner_test.exs` (design question, pick, revision, try-it, route-back; lines 1292, 1346, 1383, 1391, 2669, 2751, 2883, 2943, 2992, 3161, 3231): 0 failures, seed 571280.
- Real `closeout.py` at skills `9f532f2`: the refusal is printed as `failed at gates <target>: no review recorded for this head; run review before publishing` with exit 1, which is what the adapter matches.
- Real `file-design-question.py` prints one JSON object; `closeout.py retire --design-round` writes `Retiring design tip`.

## Standards

No Critical or Important findings.

- Minor: `drive.ex` `publish_with_brief_gates` recognises the missing-review refusal by comparing the first stderr line with a sentence copied from `closeout.py`. If skills rewords it, the refusal falls back to the generic gate failure (a fix round), which is safe but wrong. A typed refusal from skills would remove the copy.
- Minor: the design-question steps are stored in the result receipt's `outcome` string (`design-filing`, `design-open:<id>`, `design-retiring`, `design-retired`), the same packing used for answer relay. Same follow-up as sk-xr6.85.
- Minor: `build.ex` handles `{:error, :routing_requires_review}` from the publish effect by firing the `routing_requires_review` event. The table still picks the next state (row from `writing_pr`), so the rule holds, but it is one more adapter special case.

## Spec

No Critical or Important findings. Rows wired as the ticket asks: writer after mockup pass, filing, retirement after a confirmed open question, pick to real brief with `prepare --from`, PR writer after a current try-it, route-back on a moved head.

- Minor: `build.ex` `next_event` lets `filing_design_question` proceed while any question is open for the ticket, not only its own design question. A build question raised at that moment would not pause the retirement.

Declined to judge: grouped design (several tickets in one round) is outside the ticket and refused by the `Tickets == ticket` checks.

## Risk

No Critical or Important findings. The two facts the change is safe because of:

- An attempted filing or retirement never authorises a second call: the attempt receipt is written before the script runs, and a restart with an attempt but no confirmation holds as result-unknown. Covered by the restart tests.
- A try-it for an older head never authorises publish: `try_head` returns stale and the table routes back to review. Covered by the test at line 3161.

- Minor: not exercised with a real writer model, a real owner pick, or a real `pr-assets` push. The end-to-end release run used stub dispatch scripts.

Findings: Standards 3 Minor (worst: copied refusal sentence), Spec 1 Minor, Risk 1 Minor.
