# fm-0v5.21 review, round 1

Reviewed `chore/fm-0v5.21-pin-research-closeout` at `669468b` against base `ab2ea63`, by the coordinator (t5cj). Brief: `builds/fm-0v5.21/brief.md`. Report: `builds/fm-0v5.21/report.md`.

Checked here, not taken from the report: read the whole hand-written diff; `mix foreman.factory.generate --check` (11 stages, 9 workers, 0 errors); the research, watch, generator and TLC tests (37 tests, 0 failures); the SHA-256 of the live skills blueprint equals the pinned digest (`4abb15f3…`; skills main has moved to `8303016` with the blueprint unchanged); dispatch orders reviews by `(created, id)` at `closeout.py:1738`, as the runner does. The full suites and `mix precommit` are the build's runs; the gate receipt pins `669468b`.

## Standards

No Critical or Important findings.

- Minor: `Drive.observe/2` for `:reviewing` never reads a reviewer result for a research-labelled ticket. That matches the blueprint (a research build's review is the owner's), but it is implicit; a comment would help.
- Minor: `Records.read/4` gained a default argument used by one caller.

## Spec

Meets the brief. The row is generated, not hand-written. The guard is pure and true only for the exact ticket id with the `wayfinder:research` label. Acceptance needs the latest review for the ticket to be an answered Accept, no review open, and a verified closed ticket, rechecked just before the call. Tests cover an open review, a later Send back, an Accept on an open ticket, an older open review, a closed code ticket, a wrong ticket id, a restart after the end record, and a partial stage log. The model adds `CloseoutRequiresMergeOrResearchAccept`, and research edges are allowed only for research tickets. No file outside the allowed list changed; nothing under `tickets/`.

## Risk

The fact it is safe because of: a code build cannot reach close-out without a merge. Shown by the TLC invariant, by the guard test, and by the code-ticket runner test, which makes no `closeout.py` call.

- Minor, accepted: an owner action between the runner's recheck and dispatch's own check is not covered; dispatch checks again itself, and an end the runner cannot match becomes a hold.
- Not verified by anyone: a live owner Accept on a real research build. The scratch run stubbed docket stage writes and terminal cleanup.

Verdict: pass. Standards 2 Minor, Spec 0, Risk 1 Minor.
