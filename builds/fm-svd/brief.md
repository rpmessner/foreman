# Brief: fm-svd — extra arguments for the agents foreman starts

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read `tickets/fm-svd.md` in the main checkout with its notes.

## This build
- Ticket: fm-svd
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-svd-agent-arguments on feat/fm-svd-agent-arguments
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-svd/report.md

## Goal
The owner can say, in foreman's settings file, which extra arguments each agent program is started with, so a Claude or Pi worker can be started in a mode that does not stop at permission prompts. With nothing set, foreman starts agents exactly as it does today.

## Facts the ticket lacks
- The owner decided this on 2026-12-28 (question fm-q-ce2d6c68f095543d), picking: "Foreman setting: extra arguments per agent program, in foreman's settings file (for example Claude's auto mode)". Not a field in the factory, and not left to each tool's configuration alone.
- Settings today: `Foreman.RunCommand.settings/2` reads `$XDG_CONFIG_HOME/foreman-run/settings.json` (or `~/.config/foreman-run/settings.json`), accepts only `factory` and `runs` as absolute paths, and refuses anything else with one sentence. The agent's command line is built in `Foreman.Connect.Runner.agent_command/3` from the worker's harness `type` and `model`: `pi --model <m>` or `claude --model <m>`, then the prompt as the last argument; a worker with no harness uses the `:agent_command` fallback (Pi on Sol).
- "Per agent program" means keyed by the program foreman starts (`claude`, `pi`), not by worker and not by ticket. The arguments are a list of strings passed as they are, before the prompt; no shell is involved and none may be introduced.
- The default is no extra arguments. Foreman does not choose a permission mode for the owner; the README shows how to set one, with Claude's auto mode as the example. Check the real flag spelling against the installed `claude --help` and `pi --help` on this machine before writing it into the README, and say what you found.
- A settings file with a wrong shape is refused at start with one sentence naming the key, as today. Foreman must not let these arguments replace the model the factory chose or smuggle in a different program: say how you handle an argument list that itself contains `--model`.
- The settings are read when `foreman run` starts. A run already started keeps the agent it has; children started later use the settings of the foreman that starts them.
- Another build, fm-e0e, is working in the same repo right now (dead agents, time limits, worktree removal) and will also touch `runner.ex`, `run_command.ex` and the README's last paragraph. Keep your change small and local so the two merge cleanly; if main has moved when you finish, I will ask you to merge it in.
- Out of scope: `reasoningLevel`, `auth`, MCP settings, environment variables for agents, and sign-in prompts.
- Never run `foreman run` against the real `docket connect`. Tests double the commands; a release check uses a stand-in `docket` first on `PATH`, scratch Herdr terminals labelled `scratch=1` and a throwaway repo, removed afterwards.
- Fetch deps in your own worktree (`mix deps.get`). `mix precommit` is the done gate.
- No script may be added to the repo.

## Done when
- Tests cover: no setting, command unchanged; arguments for `claude` and for `pi` placed before the prompt, for the root agent and for a child; a wrong shape refused at start; your rule for `--model` in the list.
- The built release, with a stand-in for docket, starts an agent in a real Herdr terminal with the configured arguments; the report shows the command line the terminal was started with (`hc get`) and how to repeat it.
- The README's settings section documents the new key with one example.
- The report says what was tested, what was not, and each choice this brief left to you.
