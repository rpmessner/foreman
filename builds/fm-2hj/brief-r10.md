# Brief: fm-2hj, slice 10 — settings and the command that runs foreman

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read `tickets/fm-2hj.md` in the main checkout, the whole ticket with its notes.

## This build
- Ticket: fm-2hj (stays open after this slice; this is one slice of it)
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-run-command on feat/fm-2hj-run-command
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r10.md

## Goal
The owner can start foreman with one command and stop it with Ctrl-C. Started, it loads its settings, checks the factory, connects to docket with `docket connect`, and works the runs docket offers with everything slices 2 to 9 built. Until someone runs that command nothing changes: this slice installs no service and starts nothing by itself. The README says what foreman now is and how to run it.

## Facts the ticket lacks
- Everything needed is on main but nothing assembles it: `Foreman.Connect.Session.start_link/1` (options in its moduledoc; `runner: []` makes it accept offers and use real git, `gh` and `hc`), `Foreman.Agent.Local` (the socket the agents' `foreman stage|ask|done` reach), `Foreman.FactorySpec.load/1`, `Foreman.Runs`. `Foreman.Application` starts an empty supervisor. Release commands are added in `config/release/env.sh.eex`; `check`, `stage`, `ask` and `done` are there and must keep working with and without a foreman running.
- Settings the owner accepted (instruction 79f7108aae62): "Which factory to run is foreman's own setting; docket never sends it. Start with one shared default." The shared default factory on this machine is `~/dev/utils/skills/factory`. The other setting needed is where runs are saved. Where settings live, their names and their defaults are yours to choose; keep it to what is needed, with defaults that work on this machine with no file at all, and no machine-specific path committed (derive from the user's home and the usual config and state folders). The fallback agent command for a worker without a harness (Pi on Sol) may be a setting; no top-tier model as a default.
- Docket allows one foreman per machine and refuses a second ("One foreman connects per machine, and it covers every project there"; docket's `docs/specs/foreman.md`). Foreman must also refuse to start twice on its own side (two writers on one runs folder were never made safe), say why in one sentence, and exit non-zero.
- A factory that does not load is a refusal to start, printed the way `foreman check` prints problems. A missing `docket`, `hc`, `git` or `gh` is said plainly at start, not discovered mid-run.
- What the owner sees while it runs is new: keep it to plain lines a person can read at a glance (connected or not, a run offered, an agent started, an ask sent, an answer received, a merge, a finish, a problem), one line each, with the ticket id. Today the session reports through its `:handler` notifications and `Logger`; use what is there.
- Ctrl-C or a terminate signal stops foreman, not the agents: the design says "A lost connection stops nothing. Agents keep working", and a restarted foreman picks its runs up from the runs folder. Check that this holds for the release as started by your command (agent terminals are started with no parent for this reason).
- A worker's harness in a factory may carry more than `type` and `model`. Read Open Factory Spec 0.2.0 (`/var/tmp/ofs/open-factory-spec`, SPEC.md and the worker schema in `priv/open_factory_spec/0.2.0/`) for what a worker may declare about how its agent is run (arguments, permissions, environment), and say in the report what the spec offers and what foreman passes on today. Do not invent a setting for agent permission modes in this slice; report the gap so the owner can decide.
- README: rewrite it for a reader who wants to know what foreman is now, how it relates to docket and Herdr, how to run and stop it, its settings, the three agent commands, `foreman check`, and what it does not do yet. Follow the `writing-for-people` skill if you have it; plain words, short.
- Out of this slice: noticing an agent terminal that dies, timeouts on stalled `git`/`gh`/`hc`, removing worktrees after a merge, a service or autostart, and any change to docket or the factory.
- Never run your command against the real `docket connect` on this machine: a connected foreman is offered every approved ticket in every project. For tests and the release run put a stand-in named `docket` first on `PATH` (or use the session's `:command` option under test), a throwaway repo and scratch Herdr terminals labelled `scratch=1`. Remove them afterwards.
- Fetch deps in your own worktree (`mix deps.get`). `mix precommit` is the done gate.
- No script may be added to the repo.

## Done when
- Tests cover: settings defaults and overrides; a factory that does not load; a missing program; a second foreman refused; the command starting a session that accepts an offered run; the agent commands reaching that foreman; stopping foreman leaving the run's terminal alive and a restart picking the run up.
- The built release's command, with a stand-in `docket` on `PATH`, takes one run from offer to a started agent, survives a stop and restart of foreman, and ends the run on stop from the stand-in. The report shows what the owner would see on screen and says exactly how to repeat it.
- The report lists, for the owner, exactly what to run to switch foreman on for real and what they should then see, and what is still missing before it can be left unattended.
