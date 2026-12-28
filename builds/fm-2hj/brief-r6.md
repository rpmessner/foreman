# Brief: fm-2hj, slice 6 — the three commands agents use

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read `tickets/fm-2hj.md` in the main checkout, the whole ticket with its notes.

## This build
- Ticket: fm-2hj (stays open after this slice; this is one slice of it)
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-agent-commands on feat/fm-2hj-agent-commands
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r6.md

## Goal
An agent working on a run can tell foreman three things from its own terminal, and nothing else: `foreman stage <path>`, `foreman ask ...` and `foreman done ...`. Each command finds the running foreman, works out which run the calling terminal belongs to, hands the request to the connection session, and prints either success or the refusal's sentence with a non-zero exit. Foreman itself is still not switched on against docket: no command starts the session against a real docket in this slice, no agent is started and nothing merges.

## Facts the ticket lacks
- The design the owner accepted is docket's `docs/specs/foreman.md` (read with `git -C ~/dev/utils/docket show origin/main:docs/specs/foreman.md`). Section "What agents use" is this slice: agents do not speak the protocol or call docket for their run; they work out which run they belong to from the terminal; the agent picks `question` or `pictures` when it asks; only foreman itself sends a `merge` ask; `foreman stage` refuses a stage the factory does not allow next and names the ones it does.
- What exists (slices 2, 3 and 5, on main): `Foreman.Connect.step/3` already enforces those rules for `{:send, :agent, frame}`; `Foreman.Connect.Session.request/3` submits such a request to a live session and returns `{:ok, id}` or `{:error, %{code, message}}`; `Foreman.Runs` keeps one file per run. Nothing yet records which terminals belong to a run, and nothing lets a separate program reach the session.
- The ticket says foreman "saves only the run, its current stage, its terminals and any gate it is waiting on". This slice adds the terminals to what is saved for a run, with a way for foreman's own code to record them (the slice that starts agents will call it). A terminal is a Herdr address; an agent's terminal has `$HC_TERMINAL_ID` set. Child terminals of a run's agent count as the same run only if foreman recorded them; do not guess from Herdr's parent links in this slice.
- How a command reaches the running foreman is your choice. Constraints: same machine and same user only; no network listener reachable by others; no new dependency without asking; the release already has `rpc` and `eval`, and the `check` command shows how a release command is added in `config/release/env.sh.eex`. `foreman check` must keep working with no foreman running.
- When no foreman is running, or the terminal belongs to no run, the command says so in one plain sentence and exits non-zero. It never falls back to calling docket.
- `foreman ask` carries the question the board will show. The content shapes are in the vendored schema `priv/docket_connect/connect.schema.json` (`Question`, `Pictures`). The agent supplies the content; foreman supplies ids. The answer reaches the agent later by another route (a later slice); this command returns once the ask is saved and sent, and says the agent will be told when it is answered.
- `foreman done` carries a summary. The session's rule needs two facts foreman must find out itself, not take from the agent: whether the run's branch has commits that are not merged, and whether it has an open pull request. In this slice, define where those facts come from as a small behaviour with one real implementation using plain `git` and `gh` in the run's worktree, and tests using a double. The run's worktree and base are not saved yet; save what you need alongside the terminals and say so.
- `foreman stage` takes the stage path as the factory writes it, parts separated by `/`.
- The session is still started by nothing in production. For this slice's tests start it under the test supervisor with the transport double. Do not add a command that connects to the real `docket connect`.
- Nothing a user sees changes apart from the three new commands' output. Wording of that output: one plain sentence, no jargon, written for an agent to act on.
- No script may be added to the repo.

## Done when
- Tests cover, through the commands' real entry point where feasible: each command accepted; a stage the factory does not allow, with the allowed ones named in the output; an agent trying a merge ask or a non-`done` finish (not expressible from these commands, or refused); `done` refused while commits are unmerged or a pull request is open; a terminal that belongs to no run; no foreman running; the terminals surviving a restart of the store.
- The built release runs each command against a foreman started in a scratch Herdr terminal with a stand-in for docket, and the report shows the output. Say exactly how to repeat that.
- The report says what was tested, what was not, and each choice this brief left to you.
