---
id: fm-0v5.32
title: "Run the runner's agents on Claude Code, with agy as the fallback"
type: task
status: closed
priority: 1
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: fm-0v5.11
labels: []
created: 2026-12-25
closed: 2026-12-26
close_reason: "Landed in skills as sk-0kq.12 (PR 385, merge fc07f338): the seven runner agents' worker files name Claude Code with an agy fallback list, and launch.py refuses instead of falling to Codex. Skills' evidence: a real 'launch.py worker writer --scratch' started on Claude Code, read its packet and wrote its result; with Haiku marked limited it started on agy. factory.yaml is unchanged (digest 24c536dc), so no pin bump. Not verified here: an agent started by the runner in a live drive; that comes with fm-0v5.11's second drive."
---

## For you
The runner's own agents run on Claude Code with your Claude subscription. If that hits its limit, they fall back to agy.

## Why now
In the first live drive of skills (2026-12-25), all three recovery agents failed. The Anthropic API account they are set to use is marked out of credit, and the launcher's fallback, Codex, had reached its usage limit.

## Touches
In the skills repo:
- `factory/workers/<name>/worker.md` for the seven agents the runner starts: recovery, reviewer, briefer, answerer, follow-up, writer and presenter. Each moves from pi to claude, keeping its model tier (Opus or Haiku) and reasoning level.
- The fallback these agents use, so a limited Claude Code model leads to agy.
- `docs/specs/factory-runner.md` decision 37 and `skills/dispatch/models.md`, which describe the old choice.

## Leaves alone
- The builder's default model
- Fallback order for ordinary builds
- The missing runner rule for an approved merge that asks for a gate rerun

## How to check
- In a scratch run, each of the seven workers starts on Claude Code, reads its packet and writes a result.
- With the Claude Code model marked limited in a scratch state folder, the recovery worker starts on agy.
- With agy marked limited too, the launcher reports it clearly and does not try Codex.

## Risk or cost
These agents share your Claude subscription limit with your own sessions. This replaces your 2026-12-19 choice of the metered API for the reviewer.

## Visual change
No

## Details
- Found from fm-0v5.11 and fm-q-91b0177d7740121f. The change lands in skills, so the foreman coordinator needs to arrange it there.
- Cause: `launch_worker` in `skills/dispatch/scripts/launch.py` prefers `complexSlice.fallback` (`openai-codex/gpt-6.3-astra`) when a worker's model equals the complex-slice model and is marked limited.
- The shared fallback list in `factory/factory.yaml` has no agy entry, and ordinary builds use it too. Changing worker files alone does not give an agy fallback.
- Three agy models are marked limited in `~/.local/state/dispatch/limited.json` with no end time, though their errors gave resets of about two hours. Confirm agy works before clearing the marks.
- The reviewer choice was sk-q-b2c2b95c77fbcfac. Its Claude Code option said "after checking Anthropic's terms for automated use"; no record of that check was found. Claude Code was allowed for builds on 2026-12-23 (`models.md`).
- Related open planning: sk-0kq and sk-0kq.5.

## Notes
- 2026-12-25 docket: Backlog: Deferred by request
