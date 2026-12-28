# Review: fm-2hj slice 6, `feat/fm-2hj-agent-commands` at `bbda102` against `7e8a51d`

Reviewed by the coordinator (t109g) on 2026-12-28. Read every new file under `lib/foreman/agent/` and the diffs to the session, the conversation, the store and the release start file.

## Standards

No critical or important findings. No script added, no new dependency.

## Spec

No critical or important findings.

- The three commands only build `{:send, :agent, ...}` requests, so the rules already in the run table apply: an agent cannot ask `merge` (the command says so before sending) and can finish only with `done`.
- `foreman done` takes its two facts from `git` and `gh` in the run's recorded worktree, not from the agent, and refuses when either check cannot run.
- A run's terminals, worktree, branch and base commit are saved with the run and survive a restart. One terminal can belong to only one live run.
- Minor: `done` treats any commit not in the starting base as unmerged, even if it was merged some other way. That is the careful side; a run that merged finishes with `merged`, which foreman sends.
- Minor: `foreman stage` sends an empty note. Docket shows the note; a later slice may let the agent supply one.

## Risk

No critical or important findings.

- The fact that makes it safe: the listener is a Unix socket in a folder owned by the user with mode 700, the commands need a session that nothing starts yet, and `foreman check` still runs with no foreman.
- The calling terminal's address comes from `$HC_TERMINAL_ID`, which any program running as the same user can set. So one agent could claim another run's terminal. All agents already run as the owner with the same access, so this is not a new boundary, but it is worth knowing.
- Minor: the socket folder is `/tmp/foreman-agent-<uid>`. If something else made that folder first, foreman refuses to use it and the commands report "Foreman is not running." Fine on a one-user machine.
- Not verified: a live docket, a real ticket, a started agent, an answer reaching an agent, a merge.

Findings: Standards 0 critical / 0 important; Spec 0 / 0; Risk 0 / 0.
