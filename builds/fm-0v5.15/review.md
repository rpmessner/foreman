# Review: fm-0v5.15 round 1

Reviewed `fc22799` on `chore/fm-0v5.15-tally-source` against base `75905fc` (8 files, 221 added, 174 removed). Reviewer: repo coordinator `t5cj`. The source diff (`lib/foreman/tally.ex`, one line in `lib/foreman/runner/commands.ex`) was read in full.

## Standards

- **Important: none.** `Foreman.Tally` now decodes `loop_record.py tally --json` and renders it; the followed-build total, agreed streak, bar verdict, review timing and event counts are no longer computed here. One source for the Phase W numbers.
- **Minor:** the inferred-inputs line is still computed locally from loop history, because the script does not report it. Two sources remain for that one line.

## Spec

- Output for ten followed builds is byte-identical to the fm-0v5.6 report, from the built release against the real script.
- Invalid JSON, a wrong shape, a negative or non-integer count, or a failed script prints no report and exits 1.
- An absent `phase_w` object prints zeros and `Phase W bar: not met`.
- No scope creep; `tickets/` unchanged.

## Risk

- Read-only. A skills checkout without `tally --json` now fails with a message where it used to compute locally.
- Before removing the local calculation, the build compared it with the script on seven fixtures; no count or verdict differed.

## Merge

Main moved to `1d12701`; one conflict in `commands.ex` (main added helpers above `tally/3`, the branch changed its argv). The coordinator merged main as `d9975b2`, keeping both. The gate runs on that tree at publish.

## Result

Pass. Findings: Standards 0 Important (1 Minor); Spec none; Risk none.
