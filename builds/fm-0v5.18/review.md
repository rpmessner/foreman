# Review: fm-0v5.18 round 1

Reviewed `15a7221` on `chore/fm-0v5.18-pin-regate` against base `932d5e4` (5 files, 13 lines added, 11 removed). Reviewer: repo coordinator `t5cj`. Small build.

## Standards

No findings. The generated files were regenerated, not edited. The only hand-written change removes a `Drive` clause for the `regate` effect, which the table no longer emits.

## Spec

No findings. `factory.pin` names skills `7257323` and the SHA-256 of its `factory/factory.yaml`, replacing the single line as fm-0v5.14 did. Only row 29 differs in the compiled table (effects `approved` only); row 30 is unchanged because the shared-result note is a comment in the blueprint. No model edit was needed: the model abstracts effects by event. A new test pins the row 29 step output.

## Risk

The removed handler did no work: the runner already probes the regate once before stepping the machine and passes the result to both guards. The five failed-merge runner tests still show one regate call each and no second merge on a failed regate.

## Result

Pass. Not verified: a real regate or merge, per the brief.
