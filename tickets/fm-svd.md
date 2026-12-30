---
id: fm-svd
title: "Decide how foreman's agents get past permission prompts unattended"
type: decision
status: closed
priority: 2
parent: null
blocked_by: []
related: ["fm-2hj"]
supersedes: []
discovered_from: null
labels: []
created: 2026-12-28
closed: 2026-12-29
close_reason: "Verified in the first real trial on 2026-12-29: foreman run with the real factory's Claude foreman worker in auto mode (agent_args) and Pi builder took fm-f9n from start to PR 56 and its merge with nobody typing into an agent terminal."
---

## For you
Decide how agents started by foreman get past permission and sign-in prompts when nobody is at the terminal.

## Why now
Foreman starts a worker as `claude --model <model> "<prompt>"` or `pi --model <model> "<prompt>"` in a Herdr terminal. A Claude worker opens in its normal permission mode and will stop at its first prompt. Open Factory Spec 0.2.0 gives a worker's harness only `type`, `model`, `reasoningLevel` and `auth`; it has no field for a permission mode or extra arguments, so the factory cannot carry this today.

## Touches
- A decision, then whichever of foreman or the skills factory it lands in.

## Leaves alone
The guards against destructive commands, leaked secrets and unapproved merges. Whatever is chosen runs under them.

## How to check
A foreman run with the real factory's Claude `foreman` worker and Pi `builder` works a small ticket from start to its pull request without anyone typing into an agent's terminal.

## Risk or cost
Medium. A looser permission mode widens what an unattended agent can do; the hooks are then the only check.

## Visual change
No

## Details
Options seen so far: (a) a foreman setting per harness type with the extra arguments to pass (for example Claude's auto mode); (b) an `x-` field on the worker in the factory that foreman reads; (c) rely on each tool's own machine configuration and pass nothing. Foreman also does not pass `reasoningLevel` or `auth` today.

## Notes
- 2026-12-28 docket: Backlog: Created without an approved epic
- 2026-12-28 user: Granted a build slot (282828) after the owner's Go. Not started: it is a decision, so the choice is on the board as fm-q-ce2d6c68f095543d. The build follows the answer.
- 2026-12-28 user: Owner answered fm-q-ce2d6c68f095543d: a foreman setting with extra arguments per agent program. Started: build fm-svd-agent-arguments (Pi on Sol), branch feat/fm-svd-agent-arguments, grant 282914. Default stays no extra arguments; the README shows how to set one.
- 2026-12-28 user: Published as PR 54 (build commit f17c682, Pi on Sol): agent_args in foreman's settings file. Review: no critical or important findings. Not verified: a real Claude worker in auto mode working a ticket without prompts.
- 2026-12-28 user: Merged as PR 54 after the owner's Approve. Full checks on d582161 before merge: mix precommit, 188 tests, 0 failures. Build terminal, worktree and local branch removed. Not closed: the ticket's How to check (a real run with no one typing into an agent's terminal) waits on the owner's trial of foreman run.
