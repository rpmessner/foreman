---
id: fm-0v5.22
title: "Finish an interrupted owner resume by replaying done"
type: task
status: closed
priority: 1
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-22
closed: 2026-12-22
close_reason: "PR 25 merged (dbd8bd899556ee0ddfde2da1b4f4d9a63cca03cd); mix precommit passed on the published tree; an interrupted owner resume is finished once on restart"
stage: "end"
---

## For you
If the runner dies at the worst moment of your resume (after it is recorded as done, before your stop hold is released), it now finishes the release itself on restart. You no longer have to release the hold by hand.

## Why now
fm-0v5.20 fails closed in that gap because skills' `instruct.py` could not replay "done". Skills fixed that (sk-xr6.76, merged): rerunning `instruct.py outcome <ticket> <id> done` on a completed resume now finishes the stop-hold release and writes no second note. The runner can stop waiting for a manual release.

## Touches
lib/foreman/runner/hold.ex where a restarted runner finds a resume recorded done with this build's stop hold still active: it reruns the same `instruct.py outcome … done` once, then verifies the hold is gone before `log_recovery`; the guard and facts it checks first (lib/foreman/build_guards.ex `matching_completed_resume?`, repo_facts.ex) only as far as that needs; runner tests; README where it describes stop and resume.

## Leaves alone
The table and the pin; the first-time resume path; `docket release` (still never called by the runner); every other hold, recovery and abandon path; skills' scripts.

## How to check
mix precommit passes. Runner tests in a scratch repo against stub scripts: a restart with the resume done and the stop hold still active reruns done exactly once and continues to the interrupted state; if the hold is still there after the rerun, or the done belongs to another stop, round or terminal, the build stays held with one diagnostic and no further call. The real `instruct.py` in a scratch repo, with the release made to fail once, shows the rerun clearing the hold.

## Risk or cost
Low. The rerun is skills' own idempotent call, made only when the same facts that allowed the resume still hold. A wrong condition would rerun done for a resume that does not match this build's stop, so every refusal case from fm-0v5.20's guard test stays a refusal here.

## Visual change
No

## Details
The gap and the current fail-closed behaviour: `builds/fm-0v5.20/report.md` ("Real script probes", "Not verified"). The fix: `~/dev/utils/skills/builds/sk-xr6.76/report.md` and `report-r2.md` (prose resumes too). This needs a skills checkout at or after skills PR 331; it does not need a pin change.
