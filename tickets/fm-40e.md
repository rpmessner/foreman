---
id: fm-40e
title: "Runner checks that a project follows settings before acting on them"
type: task
status: closed
priority: 2
parent: null
blocked_by: ["docket-n0r.10"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-27
closed: 2026-12-29
close_reason: "Not needed (owner instruction 16375e849a90). It fixed settings_refusal in lib/foreman/runner/repo_facts.ex, part of the old runner deleted in PR 47; the new runner reads no project settings, so nothing in it is still useful. Never started."
---

## For you
The runner only acts on a project's saved settings once that project follows settings, and it falls back to the Coordinator label when a project's type can't be read.

## Why now
Docket is moving projects from types to settings (docket-n0r.10, design picked, building). Its build found two gaps in the runner's check, reported by the docket coordinator on 2026-12-27.

## Touches
`lib/foreman/runner/repo_facts.ex` (`settings_refusal/2`, which reads `docket settings show --json` and today judges the rows without asking whether the project follows settings) and its two callers in `lib/foreman/runner/repo.ex` (:69, :180); the docket stub and settings cases in `test/foreman/runner_test.exs`.

## Leaves alone
What the runner does when settings differ from the template (it still leaves new builds to the coordinator); following the settings themselves, which is later work; the factory table and its pin.

## How to check
`mix precommit` passes. New runner tests: a project that does not follow settings is judged by its type, not its saved rows; a project whose type can't be read uses docket's Coordinator label for the Production fallback; a missing or unreadable follows marker still refuses new builds. The exact docket field names come from the docket-n0r.10 report.

## Risk or cost
Medium: this check decides whether the runner starts builds in a project. A wrong read either starts a build the coordinator should own or refuses every build; unknown must keep refusing.

## Visual change
No

## Details
Reported by docket coordinator t805 from docket-n0r.10. Gap 1: `settings_refusal` reads the saved settings rows without checking docket's follows marker (`follows_settings`), so it can act on settings for a project that hasn't moved yet. Gap 2: it doesn't read docket's Coordinator label for the Production fallback used when a project's type can't be read. Wait for the docket-n0r.10 report before building: it names the fields.

## Notes
- 2026-12-27 docket: Backlog: Created without an approved epic
- 2026-12-27 user: From docket coordinator t805 (2026-12-27, docket-n0r.10 publishing): a moved project carries a 'follows' marker in its project settings. Before the move the type still applies. After it, 'docket repo rules' and 'docket pull show' read the followed settings document; pull show --json keeps its shape. Read follows through those two commands, not the file. Not checked on the docket side: the unreadable-type fallback (moves over as Production) against the runner. Exact JSON field names still to be read from the merged docket command output before building.
- 2026-12-29 user: [instruction 16375e849a90] The owner accepted sk-q-c1de45b49169500b on 2026-12-29 (close tickets left over from the deleted workflow scripts and old runner). Foreman: close fm-40e as not needed; it was for the old runner. Check each ticket before closing it. If part of it is still useful, leave it open, note why, and tell owner-chat (t109n). Do not write replacement tickets. This replaces instruction 29cf143af4d8 (leave fm-40e open). fm-2hj is not covered; its own card fm-q-ad8eca7f3b7683e5 is still open.
- 2026-12-29 user: [instruction 16375e849a90 seen] Read 2026-12-29
- 2026-12-29 user: [instruction 16375e849a90 acting] Checked the ticket against main
- 2026-12-29 user: [instruction 16375e849a90 done] fm-40e closed as not needed; lib/foreman/runner no longer exists and the new runner reads no project settings
