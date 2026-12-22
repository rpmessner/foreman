# Review: fm-0v5.20 round 1

Reviewed `1246276` on `chore/fm-0v5.20-pin-owner-resume` against main `8c522bd` (20 files, 1,622 added, 226 removed). Reviewer: repo coordinator `t5cj`.

Depth: read in full: `build_guards.ex`, `repo.ex`, `repo_facts.ex`, `effects.ex`, the `drive.ex` diff. In `hold.ex` (472 changed lines) read the stop, resume and fact-building paths (`instruct_stop`, `instruct_resume`, `continue_stop`, `current_resume`, `resume_candidates`) and where abandonment is verified; the rest, and `build.ex` and `records.ex`, at the level of which function decides what. The generated table and its document were checked through the report's row list and the generator check in the gate.

## Standards

- **Important: none.** Row 36's stop call is now the table's `instruct_stop` effect (a no-op for a plain docket hold, the real `instruct.py stop` for a stop instruction); the adapter-only path from fm-0v5.9 is gone. Rows 8 and 11 keep their adapters, as directed.
- **Minor:** `RepoFacts.instruction_notes/1` parses instruction notes from the ticket body with a regular expression copied from `instruct.py`. The same wire format now lives in two repos. It fails closed on anything it does not recognise (`ambiguous_instruction_history`). A JSON read from `instruct.py` would remove the copy (passed to skills).
- **Minor:** neither that parser nor `instruct.py`'s own checks who wrote an instruction note. The runner adds three independent conditions before a resume (the resume is in the pending-instructions read, the docket hold waits on this build's stop instruction, the stop is recorded done for this terminal and round), so it is no weaker than the script it mirrors; the authorship question belongs to skills and docket (passed on).

## Spec

- Pin `4ab2ad2`; compiled digest equals the blueprint's SHA-256 at that commit.
- `matching_owner_stop` is a pure function: same ticket, terminal and round; the hold's fact names the stop; the stop is done; the resume follows it in note order; no newer stop; the docket hold waits on that stop; the return target equals the hold's recorded state. Anything missing is false.
- `instruct_resume` re-reads and re-checks all of that before each outcome step and never calls `docket release`.
- Abandon runs only on a verified abandonment fact for this build; none can be produced live yet (sk-xr6.65), so it was exercised with a synthetic fact.
- New rows 7, 7a, 7b, 22's writer and 24a are tabled and modelled; their effects refuse by name and each refusal becomes a recorded hold.
- Scope: `repo.ex` was added with the coordinator's agreement (three claims). `design.ex`, `question.ex`, `tickets/` untouched.

## Risk

- The load-bearing fact is that a build resumes only on the owner's typed resume after this build's completed stop. Two model mutants (no guard; wrong return target) violate `OwnerResumeMatchesStop`; the guard test covers eight refusals; restart tests cover each recorded outcome.
- Known gap, in skills (sk-xr6.76): `instruct.py` records a resume done before releasing the hold and cannot replay done. Reproduced with the real script. The runner waits, prints one diagnostic and takes no step.
- An abandon whose retirement attempt was recorded but not confirmed is held for inspection, not retried.
- Suites 248 of 248 (twice parallel, once serial); scratch release smoke; `mix precommit` exit 0 at `1246276`, based on the current main.

## Result

Pass. Findings: Standards 0 Important (2 Minor); Spec none; Risk none blocking.
