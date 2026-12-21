## Summary

The pin moves to skills `07ac1ce`, whose blueprint splits the build stage's exit. The runner now follows both rows:

```diff
 building --reported-->
-  reviewing                      [log_review, start_reviewer]
+  reviewing    if review_required_or_visible
+                                 [log_review, start_reviewer]
+  writing_pr   if review_not_required_and_non_visible
+                                 [start_pr_writer]
```

```text
on(report from a stopped builder)
  needs_review = docket repo review-routing --json   # must be a JSON boolean
  if needs_review is false
    visible = docket show <ticket> --json            # existing visibility mapping
  skip only when needs_review == false and visible == false
  anything unknown, failed or visible -> review

on(writer finished on the skip path)
  read both facts again
  if the skip is no longer justified -> hold, never publish
```

- `factory.pin`, the generated table and its document: regenerated, only `building / reported` changes.
- Model: "publish only a reviewed head" becomes "reviewed, or review waived for this head on a non-visible build"; the waiver is set only by the skip row and cleared when the head moves.
- Watcher: a recorded build to publish move agrees, marked inferred, only for a non-visible ticket with dispatch's skip reason and a head; any other skip disagrees.
- The select-to-end scratch test gets a 150-second limit. It runs 65 to 83 seconds on main under host load and was failing gates at ExUnit's 60.

Not taken: skills `294f39e` (owner resume, abandon retirement), which is fm-0v5.20.

Tickets: fm-0v5.19

## Evidence

Nothing to try by hand: no repo is set to drive, and this repo's own routing reads `needs_review: null`, so its builds still take review.

- **Before:** against the live blueprint, `mix foreman.factory.generate --check` failed with `lib/foreman/build_machine.ex differs from pinned generation`.
  **After:** `11 stages, 9 workers, 0 errors`; the compiled digest `44f709c8…2bb5` equals `sha256sum` of `factory/factory.yaml` at `07ac1ce`.
- **Before:** `a non-visible no-review report starts only its selected worker` expected `:writing_pr`, got `:reviewing`.
  **After:** passes; null, malformed, non-boolean and failed routing replies, and visible or unknown visibility, all start the reviewer.
- **Before:** `restart holds a direct-path writer if routing is no longer known` expected `:held`, got `:publishing`.
  **After:** passes; no publish call is made.
- **Model:** TLC holds all six rules, 1,906 distinct states, no deadlock. Widening the skip guard to admit a visible build violates `PublishOnlyReviewedHead` and `VisibleTriedBeforePublish`.
- **Gate:** `mix precommit` exit 0 at `6006003`.

Not verified: no live launch, publication or merge ran on the skip path; the false route was exercised through scratch scripts only.

## Merge Danger

**Door:** two-way

Reverting restores the previous pin and table.

**Blast Radius:** contained

A wrong guard would let a build reach its pull request without review, in a repo whose docket routing says no review and only once a repo is set to drive. `closeout.py` re-reads routing after its gates; if routing changes in that window it can record review stages no reviewer ran. That is skills work (sk-zss.6), not fixed here.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
