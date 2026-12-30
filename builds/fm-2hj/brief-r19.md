# Brief: fm-2hj round 19 — foreman notices an agent that finished its turn and sits idle

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read owner instruction 7fd1d46c6a7f at the end of `tickets/fm-2hj.md` in the main checkout: it is this build, and its words win over this brief where they differ. Read `hc --skill` for how Herdr reports a terminal's native status and turn.

## This build
- Ticket: fm-2hj
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-r19-quiet on feat/fm-2hj-r19-quiet (cut from origin/main)
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r19.md

## What goes wrong
Foreman notices an agent terminal that ended. It does not notice one that is still open after its agent finished its turn without calling `foreman stage`, `ask`, `done`, `ask-lead`, `answer-child` or `abort`. `Runner.terminal_status` reads only live or finished, and the README covers only ended terminals. On 2026-12-30 a build sat idle that way for over an hour while it was reported as working; under foreman nobody would notice at all.

## First
Reproduce it: a test (and, if you can, a scratch Herdr terminal whose program ends its turn and stays open) showing that foreman today does nothing. If reading shows this is already handled, say where and prove it with a test instead of building anything.

## Goal
1. When Herdr reports that a run's agent has finished its turn, and the run is not waiting on the owner (an open ask), on the lead agent (an open lead question from that child), on a child (a lead whose child stage is running is not quiet), or on a foreman step (launch, checks, merge, records, install, a pending notice not yet delivered), foreman tells that agent, in its terminal, to continue or to finish with the right foreman command.
2. If the same agent goes quiet again without progress, foreman reminds it again, up to a small fixed number of tries that you choose and report. "Progress" is a foreman agent command from that terminal or a change you can observe cheaply and reliably; say what you chose.
3. After the last try: if the quiet agent is a child, foreman tells the lead agent, which decides (answer it, wait, or abort). If the quiet agent is the lead, foreman asks the owner once, in plain words, through the run's own question route: which ticket, that its agent stopped responding after N reminders, and that the run waits. No options that foreman would then have to act on beyond what exists; the owner's answer text goes to the lead as any answer does.
4. Survive a foreman restart: the count and what was last sent are saved with the run before the reminder is sent; a restart does not repeat a reminder or the owner question.
5. Do not poll hard. Choose a check interval and say why; a reminder must not be sent to an agent that is working, and a turn that ends for a moment between two tool calls must not trigger one (require the finished state to hold for a stated time).

Look first at `Foreman.Connect.Runner.terminal_status/3`, where `RunJobs` already watches terminals, the notices in `Execution`, and how round 17 asks the owner a question from foreman itself. Use the state tables as the skeleton.

## Limits
- Keep the six docket messages. No docket command except `docket connect`. No script may be added to the repo.
- Never type into, interrupt or end a terminal foreman did not start for that run.
- Never run `foreman run` against the real `docket connect`. If you run the release, use stand-in `docket` and `gh` first on `PATH`, a separate lock and runs folder, scratch Herdr terminals labelled `scratch=1` and throwaway repos; remove them afterwards.
- Fetch deps in your own worktree (`mise exec -- mix deps.get`). `mix precommit` is the done gate. Do not push.

## Done when
- Tests that fail before your change for each numbered goal, including each not-quiet case in goal 1, the restart case, and a brief idle that must not trigger.
- A scratch Herdr trial with the built release: an agent stand-in that ends its turn and stays open gets the reminder; put what you ran and saw in the report.
- The README says in two or three lines what foreman does about a quiet agent.
- The report says what was tested, what was not, each choice this brief left to you, the exact reminder and owner wording, and any sentence the factory's worker files should carry. Send the report path to the coordinator with `hc send t109g`.
