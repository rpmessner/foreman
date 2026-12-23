## Summary

The runner no longer holds at the two remaining visible-path steps. After a passing mockup review it writes and files the pictured question and retires the prototype; after a try-it at the current head it writes and publishes the PR.

```diff
 design_review
-  pass       -> record the pass, then hold (writer not wired)
+  pass       -> writer drafts the pictured question (JSON)
+ writing_design_question
+  draft      -> file-design-question.py; question read back from Docket
+ filing_design_question
+  confirmed open -> closeout.py retire --design-round -> design_pick
 design_pick
-  owner pick -> briefer; prepare
+  owner pick -> briefer; prepare --from <real fills>; fill; start
+  revision   -> one new mockup round, superseding the old question
 trying
-  presented at current head -> log publish, then hold (writer not wired)
+  presented at current head -> log publish; PR writer gets the try-it evidence
 writing_pr
-  head moved after try-it   -> no row, held
+  head moved after try-it   -> back to review, then a fresh try-it
 publishing
-  closeout "no review recorded" -> generic gate failure
+  closeout "no review recorded" -> back to review
```

- Each filing, retirement and revision launch writes an attempt receipt before the script runs. A restart that finds an attempt without a confirmation holds for recovery; it never runs the script again.
- The runner does not answer the question or pick a design.
- No change to the generated table, the pin, answer relay, holds or research close-out.

## Evidence

Nothing for a person to try: drive is not enabled in any repo, and this changes no command or screen.

- **Before:** five runner tests failed at the base, for example `expected :writing_design_question, got :held with {:not_implemented, :start_design_question_writer}` and `expected :writing_pr, got :held with {:not_implemented, :start_pr_writer}`.
  **After:** 288 tests, 0 failures, in one parallel and one serial run; `mix precommit` passes (format, warnings as errors, generated table, model).
- Production release scratch run reached `design_pick`, waited, consumed a stubbed owner answer and reached `awaiting_approve`. Its call order: prepare, briefer, fill, start, presenter, reviewer, writer, `file-design-question.py`, `retire --design-round`, briefer, `prepare --from`, fill, start, review, try-it, presenter, publish stage, writer, `closeout.py publish`.
- Coordinator's own run: table check clean (11 stages, 9 workers, 0 errors) and 12 focused design and try-it tests, 0 failures.
- Not verified: a real writer model, a real owner pick, a real `pr-assets` push or PR. The release run used stub dispatch scripts; the real scripts were probed separately in scratch repos.

## Merge Danger

**Door:** two-way

Reverting restores the two holds.

**Blast Radius:** contained

Only the runner's drive path, which no repo has enabled. The missing-review route depends on one sentence printed by `closeout.py`; if skills rewords it, that refusal becomes an ordinary gate failure again.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
