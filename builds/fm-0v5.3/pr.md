## Summary

`mix precommit` now model-checks the generated build machine with TLC. The model's rows are rendered from the compiled table on every run, so there is no checked-in copy to go stale.

```text
mix foreman.model.check            (new step in mix precommit)
  BuildModel.render_pinned!        rows from Foreman.BuildMachine, stages and edges from the pinned blueprint
    + model/Runner.tla             hand-written: variables, what each event and guard means, the six rules
  BuildModelCheck.check            finds TLC 1.7.4 and Java through mise (or TLA2TOOLS / JAVA), runs it in a temp dir
    -> six rules hold, no deadlock, or the gate fails
```

The six rules: `NoBuildWithoutGo`, `StepsFollowBlueprint`, `MergeOnlyApprovedHead`, `PublishOnlyReviewedHead`, `VisibleDesignFirst`, `VisibleTriedBeforePublish`.

One finding along the way. The pinned table's recovery row lets a held build resume at any state one blueprint edge on. TLC showed that this skips the design pick in 4 steps, and also review and try-it. The owner decided (fm-q-b0f991ac71a0aa4f) that recovery resumes only at the interrupted state, and the model encodes that rule. The table and pin are unchanged here: skills narrows the row in sk-xr6.36, and a pin bump follows in its own change. Until then the model is stricter than the pinned row, and the runner's own guard for that row is not written yet (fm-0v5.9).

A new event or guard name in the table with no meaning in the model fails the check by name.

Tickets: fm-0v5.3

## Try it

From the checkout, with `FOREMAN_SKILLS_CHECKOUT` set as the README says:

```sh
mix foreman.model.check
```

You should see TLC finish with "Model checking completed. No error has been found." in about a second.

## Evidence

- **Before:** nothing checked the table against the rules. On the first run the unchanged table broke `VisibleDesignFirst` in 4 steps through the recovery row.
  **After:** TLC 2.19 on the real table, all six rules, deadlock checking on: 63,129 states generated, 1,065 distinct, none left on the queue, depth 26.
- Each mutant is caught by its rule, with the shortest path TLC found:

| Mutant | Rule broken | Steps |
| --- | --- | ---: |
| merge without Approve | `MergeOnlyApprovedHead` | 9 |
| visible skips design | `VisibleDesignFirst` | 4 |
| visible skips try-it | `VisibleTriedBeforePublish` | 11 |
| changed head kept | `PublishOnlyReviewedHead` | 9 |
| report straight to publish | `StepsFollowBlueprint` | 5 |
| select without Go | `NoBuildWithoutGo` | 1 |
| recovery by any edge (the old row) | `VisibleDesignFirst` | 4 |
| recovery by a stage's normal row (first fix tried) | `VisibleDesignFirst` | 6 |

- Both old recovery rules also break `PublishOnlyReviewedHead` and `VisibleTriedBeforePublish`.
- A missing TLC jar or Java fails the check with setup instructions; it never downloads or skips.
- `mix precommit`: 84 tests, 0 failures, no compile warnings.
- Skills' merge-approval check, run read-only from the skills checkout: exit 0, "check: no rule breaks (up to 2 world changes per run)". It exercises skills' own approve and merge guard; the runner's merge step is checked when it exists (fm-0v5.7).
- The generated table, its document, `factory.pin` and `tickets/` are unchanged against the base.

Not verified by this model: the runner's real guard functions, the per-repo `clear` check, and one-writer enforcement. Agent work is abstracted to its result.

## Merge Danger

**Door:** two-way

**Blast Radius:** gate

`mix precommit` now needs Java and TLC installed (through skills' mise tools, or `TLA2TOOLS` and `JAVA`). A machine without them fails the gate with instructions.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
