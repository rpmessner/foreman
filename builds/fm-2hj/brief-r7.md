# Brief: fm-2hj, slice 7 — start and stop a run's agent through Herdr

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read `tickets/fm-2hj.md` in the main checkout, the whole ticket with its notes.

## This build
- Ticket: fm-2hj (stays open after this slice; this is one slice of it)
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-start-agent on feat/fm-2hj-start-agent
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r7.md

## Goal
When docket offers a run, foreman can take it: it makes the run's worktree and branch, starts the factory's first worker as an agent in a Herdr terminal there, records the run's workspace, and tells docket the run is working. When docket says stop, or the run finishes, foreman ends the run's terminals. Foreman is still not switched on: nothing in production starts the session against the real `docket connect` in this slice, and nothing merges.

## Facts the ticket lacks
- The accepted design is docket's `docs/specs/foreman.md` (`git -C ~/dev/utils/docket show origin/main:docs/specs/foreman.md`). The wire is version 2; foreman's vendored copy is in `priv/docket_connect/`.
- What exists on main (slices 2 to 6): `Foreman.Connect.Session` declines every `start` with `failed` unless its handler returns `:accept` to `{:offer, frame}`; the handler behaviour is `Foreman.Connect.Handler` and runs inside the session process, so it must return quickly; effects it sees include `{:start, offer}`, `{:stop, frame}` and `{:answer, frame}`. `Session.record_workspace/3` saves a run's `terminals`, `worktree`, `base_commit` and `branch`; `Session.run_for_terminal/2` finds a run from a terminal. `foreman stage|ask|done` (slice 6) are what the started agent uses, and they find foreman through `$HC_TERMINAL_ID`.
- The real factory is `~/dev/utils/skills/factory` (`factory.yaml`, blueprint worker `foreman`; `build` then `merge`). Read it and its worker files to see what a worker definition gives you for starting an agent. Where the spec or the factory does not say which program or model runs a worker, that is foreman's own setting: make it one setting with a default, and say what you chose. The house default for build agents is `pi --model openai-codex/gpt-6.2-sol`; never default to a top-tier model.
- Herdr is driven with the plain `hc` command (`hc --skill` documents it). Terminals foreman starts carry the labels `ticket=<ticket>` and `herdr.space=<name>`; docket reads `ticket=` to know something is live. Foreman only ends terminals it started and recorded for that run.
- The worktree comes from the ticket's repo at current `origin/main`, one worktree and one branch per run. Where worktrees go and how the branch is named are your choice; the existing layout is `<repo>-worktrees/<name>` and `feat/<ticket>-<slug>`.
- What the agent is told at start is composed from the factory (its worker's instructions and the stage it is in) and the run (ticket id, repo, worktree, branch), plus how to use `foreman stage`, `foreman ask` and `foreman done`. No brief file written by a coordinator is involved.
- Starting takes seconds and can fail (git, Herdr, a missing program). The session must not block on it, a failure must end the offered run with `failed` and leave no half-made worktree or stray terminal, and a foreman restarted mid-start must not start a second agent for the same run.
- Out of this slice: child runs for stages owned by another worker, delivering answers to the agent, foreman's own merge ask, merging, settings for which factory to run, and the command that switches foreman on.
- Tests use doubles for `git` and `hc`, the same way slice 6 doubled `git` and `gh` behind a small behaviour. The release run in the report may use real `hc` in scratch terminals (label them `scratch=1`) and a throwaway git repo in your scratch folder, with a stand-in for docket; never the real `docket connect` and never a real ticket.
- Fetch deps in your own worktree (`mix deps.get`). `mix precommit` is the done gate.
- No script may be added to the repo.

## Done when
- Tests cover: an offer accepted and the agent started with the workspace recorded; each way starting can fail, with `failed` sent and nothing left behind; stop ending the recorded terminals; finish ending them; a restart during and after a start not producing a second agent; an offer for a run already started.
- The built release, with a stand-in for docket, takes one offered run in a throwaway repo, starts a real terminal for it, and ends it on stop. The report shows the output and says exactly how to repeat it.
- The report says what was tested, what was not, and each choice this brief left to you.
