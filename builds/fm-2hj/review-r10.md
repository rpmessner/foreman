# Review: fm-2hj slice 10 — settings and the command that runs foreman

Reviewed `f34d6c5` on `feat/fm-2hj-run-command` against `origin/main` (`92226db`) by the coordinator (t109g). Read every changed file under `lib/`, the release command and the README; ran `mix test test/foreman/run_command_test.exs` (5 tests, 0 failures). The full checks run once, just before the merge.

## Standards
No critical or important findings.
- One new release command (`run`) beside `check`, `stage`, `ask` and `done`. No script, no service, no autostart. Settings are two absolute paths in one JSON file with working defaults; no machine path is committed beyond the default derived from the user's home.
- Minor: the default factory path (`~/dev/utils/skills/factory`) is this machine's layout written into code. It is the "one shared default" the owner accepted; another machine sets `factory` in the settings file.
- Minor: the README's last paragraph lists what foreman does not do yet. Keep it current as the gaps close.

## Spec
No critical or important findings.
- Matches the brief. `foreman run` refuses a factory that does not load (printed like `foreman check`), a missing `docket`, `hc`, `git` or `gh`, and a second instance ("Foreman is already running."), each with exit 1. The second-instance lock is a kernel-held socket name, so it holds whatever the settings say and clears when the process dies.
- Stopping foreman leaves agents alive and a restart picks the run up; the build showed it for Ctrl-C and for a terminate signal with a real Herdr terminal.
- Agents are told the full path of the running release for `stage`, `ask` and `done`, because Herdr starts terminals with its own PATH, where `foreman` is the old ticket tool. The old tool and its `~/.config/foreman` are untouched; the new settings live under `foreman-run`.
- The screen shows one timed line per event with the ticket id first.

## Risk
- Running the command is the switch. From docket's code (docket coordinator, not tested live): while foreman is connected every slot grant in every repo goes to foreman as a start, and coordinators are not notified of those grants. There is no per-project or per-ticket scope. The command was never run against the real docket.
- `docket connect` is started in the folder foreman was started from. Whether docket cares which folder that is has not been tried.
- Not in place for unattended use, as the README says: noticing a dead agent terminal, time limits on stalled `git`, `gh` and `hc`, removing worktrees after a merge, and any handling of agent permission or sign-in prompts. Open Factory Spec 0.2.0 gives a worker's harness only `type`, `model`, `reasoningLevel` and `auth`; it has no field for a permission mode or extra arguments, so that is a decision for the owner, not something the factory can carry today. Foreman passes `type` and `model` only.
- Not proven: a real model as an agent, a real ticket, a real merge.

Findings: Standards 0 critical, 0 important, 2 minor. Spec 0 critical, 0 important. Risk: no blocking finding; switching on is the owner's act.
