---
id: fm-2uz
title: "Runner repo housekeeping after the first two runner builds"
type: chore
status: closed
priority: 3
parent: null
blocked_by: []
related: []
supersedes: []
discovered_from: fm-0v5.4
labels: []
created: 2026-12-19
closed: 2026-12-19
close_reason: "Merged PR 6 at c6ebdb9: docket.toml tracked; docs/probes.md hc send conclusion corrected with recorded output unchanged; the command runner resolves the destination checker from option, app config or HOUSE_GUARD_CHECK_FILE and fails closed when unset or missing; stale .gitignore entries removed; mix precommit passes (55 tests)."
stage: "end"
---

## For you
The runner repo tracks its docket config, its probe record says what the probe actually showed, and the command runner finds the pi destination checker on a machine where the skills checkout lives somewhere else.

## Why now
Left over from the close-out of fm-0v5.1 and fm-0v5.4 (2026-12-19): none of these blocked those merges, and nothing later in the runner epic picks them up.

## Touches
- docket.toml: commit the file docket init left untracked on main (one line, prefix fm).
- docs/probes.md: the hc send conclusion says there is no one-line-per-message guarantee and to fall back to polling. The recorded output shows single-line sends arrive one line each, in order; only a multi-line send splits. Reword the conclusion to say that a sender that keeps messages to one line gets clean lines.
- lib/foreman/command.ex: the default path to pi check-file.py assumes the skills checkout is at ~/dev/utils/skills. Resolve it without a machine-specific default (for example from an environment variable or the release config), still failing closed when it is not found.
- .gitignore: drop the old Phoenix, deploy and beads entries.

## Leaves alone
The hooks, the watchdog, Foreman.Fsm, tickets.

## How to check
git status on main shows docket.toml tracked. mix precommit passes. A test shows a missing checker path refuses the command and a configured one is used. docs/probes.md conclusion matches its recorded output.

## Risk or cost
Low.

## Visual change
No

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
