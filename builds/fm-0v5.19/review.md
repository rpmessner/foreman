# Review: fm-0v5.19 round 1

Reviewed `6006003` on `chore/fm-0v5.19-pin-skip-review` against main `135fe1d` (15 files, 407 lines added). Reviewer: repo coordinator `t5cj`. The hand-written source diff (guards, model, `build.ex`, `drive.ex`, `records.ex`, `replay.ex`, `repo_facts.ex`) was read in full; the generated table and its document were checked through the report's row diff and the generator check in the gate.

## Standards

- **Important: none.** The two new rows come from the regenerated table; the guards are pure functions of two facts; `Drive` reads the facts and the table picks the row.
- **Minor:** `Drive.may_still_skip_review?/2` calls `BuildGuards.check/3` itself before publish. It can only produce `no_row` (a hold), never a step the table lacks, so it stands; skills ticket sk-zss.6 adds the proper row back to review.
- **Minor:** `Replay.report_routing/3` matches dispatch's reason text `gates pass; publishing` and re-reads `## Visual change` from the ticket body although `visible` is already computed. It only ever marks an agreement as inferred; anything else disagrees.

## Spec

- Only `building / reported` changes in the compiled table: with `review_required_or_visible` to reviewing as before, with `review_not_required_and_non_visible` to `writing_pr` with `start_pr_writer`.
- Unknown means review: `needs_review` must be a JSON boolean from a successful `docket repo review-routing --json`; a failed read, null, a non-boolean, or an unreadable or unrecognised visibility all take the review row.
- The pin is skills `07ac1ce`, as briefed. Skills main has since moved to `294f39e`; fm-0v5.20 takes those rows. Until then the runner's live-digest check refuses new selections, as it did before this change.
- A correction report still goes to review. No scope creep; `tickets/` unchanged.

## Risk

- The model's rule "publish only a reviewed head" now reads "reviewed, or review waived for this head on a non-visible build". The waiver is set only by the skip row and cleared when the head moves; TLC holds all six rules, and a mutant letting a visible build skip violates two of them. This is the one place a safety rule was loosened, and it follows the blueprint change the owner approved in skills (sk-zss.4).
- This repo's own routing reads `needs_review: null`, so foreman builds still take review. Only a repo whose docket routing says no review is affected, and no repo is set to drive.
- Left open, in skills: `closeout.py` re-reads routing after gates (sk-zss.6).
- The select-to-end scratch test now has a 150-second limit; it exceeds 60 seconds on main under host load (measured by fm-0v5.9).

## Result

Pass. Findings: Standards 0 Important (2 Minor); Spec none; Risk none blocking. Merges cleanly with main.
