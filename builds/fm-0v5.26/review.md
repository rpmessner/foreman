# fm-0v5.26 review

Verdict: pass

Reviewed `4178f18` on `fix/fm-0v5.26-bug-dedupe` against `55a2c36`. The pi build stopped on a usage limit after committing; the coordinator took the build over (`docket doc takeover`) and ran the checks below. There is no build report.

Checked by the coordinator:

- Real `docket ls --json` in the skills checkout (the read the watcher already uses) returns `body`, `discovered_from` and closed tickets: `sk-xki` (retitled, in progress) and `sk-1mn` (closed) both still show `discovered_from: sk-xr6.88`.
- `test/foreman/runner_test.exs:545:586:619:637:659`: 7 tests, 0 failures.

## Standards

No Critical or Important findings.

- Minor: `test/fixtures/runner/dispatch.py` gains a `$live_docket_tickets` switch that hands `docket ls` and `docket new` to the real docket in a scratch repo. It is opt-in per test and only reachable from fixtures.

## Spec

No Critical or Important findings. A filed bug is recognised by `discovered_from` plus an exact body line `Foreman disagreement: <ticket>, stage log index <n>, <entry_at>`, with the old exact title kept as a fallback. No new store; the comparison, watch lines and tally are untouched.

- Minor: bugs filed before this change have no marker line, so a retitle of one of those would still refile. Today that is only `sk-xki`, whose duplicate `sk-1mn` keeps the generated title and so already suppresses it.

## Risk

No Critical or Important findings. Safe because the marker must equal a whole body line and the bug must be discovered from the same ticket, so another ticket's bug or a different stage change cannot suppress a filing (tests at lines 637 and 659).

- Minor: deleting the marker line from a bug's body and retitling it would refile. Accepted.

Findings: Standards 1 Minor, Spec 1 Minor, Risk 1 Minor.
