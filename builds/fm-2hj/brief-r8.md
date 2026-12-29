# Brief: fm-2hj, slice 8 — child runs, and answers reaching the agent

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read `tickets/fm-2hj.md` in the main checkout, the whole ticket with its notes.

## This build
- Ticket: fm-2hj (stays open after this slice; this is one slice of it)
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-child-runs on feat/fm-2hj-child-runs
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r8.md

## Goal
Two things a run's terminals need before the real factory can be worked end to end:
1. When the run's agent enters a stage owned by another worker, foreman starts that worker as a child agent in its own terminal inside the same run, and hands its result back to the agent that entered the stage.
2. When docket delivers the owner's answer to a question or a picture pick, foreman tells the agent that asked, in its terminal.

Foreman is still not switched on: nothing in production starts the session against the real `docket connect`, and nothing merges.

## Facts the ticket lacks
- The accepted design is docket's `docs/specs/foreman.md` (`git -C ~/dev/utils/docket show origin/main:docs/specs/foreman.md`). "Child runs stay inside the one docket run": docket sees one run, one stage path and its asks; it never learns a child exists. "Text from an agent is never an answer."
- Open Factory Spec 0.2.0 is at `/var/tmp/ofs/open-factory-spec` (SPEC.md 5.3 and `docs/blueprints.md`): a stage with the scope's own worker runs in that agent's session; a stage with a different worker is a child run; the scope's worker judges transitions.
- The real factory is `~/dev/utils/skills/factory/factory.yaml`. Its blueprint worker is `foreman`; the first stage `build` belongs to `builder` and holds `pictures`, `implement` (builder) and `review` (reviewer); `merge` belongs to `foreman`. So a real run starts a child at once, and that child's scope can start a child of its own. Use it as the shape to get right; tests use fixtures.
- What exists on main (slices 6 and 7): `foreman stage|ask|done` find the run from `$HC_TERMINAL_ID`; `Foreman.Connect.Runner` starts the blueprint worker's terminal through the `RunnerCommands` behaviour (git and `hc`, doubled in tests), with launch intent saved before anything is made and rollback instead of a second start; stop and finish end every recorded terminal. The run record's `workspace.terminals` lists them. `{:answer, frame}` is already an effect of the connection and reaches nothing yet.
- Children share the run's worktree and branch; one worktree and one branch per run still holds.
- The three commands stay the only things an agent uses. How a child reports its result, how the parent is told, which terminal may move which part of the stage path, and what a child's `foreman done` means are yours to design within that. Constraints: a child must not be able to finish the docket run or move a stage outside its own scope; the parent must not be able to skip a child stage by claiming it; a child's terminal ends when its stage is left; a restart must not start a second child for the same stage entry nor lose a result that was handed back; stop and finish end children too.
- An answer goes to the terminal that asked (a child may ask), as text the agent can act on: the outcome and the chosen option or the owner's text. Delivery must survive a restart between docket's answer and the terminal being told, and must not be delivered twice in a way that reads as two answers. A `merge` answer is not for an agent and is out of this slice.
- Send your plan to the coordinator before building: this slice has real design choices and I want to see them first. Keep it to what you decided and why, then carry on unless told otherwise.
- The sentences in the agent's start prompt that say child runs are not wired up yet are now wrong for children; fix what this slice makes untrue. Merge approval is still not wired up.
- Out of this slice: foreman's own merge ask, pushing, pull requests, merging, settings for which factory to run, permission modes of started agents, and the command that switches foreman on.
- The release run in the report may use real `hc` in scratch terminals (label them `scratch=1`) and a throwaway git repo in your scratch folder with a stand-in for docket; never the real `docket connect` and never a real ticket. Remove your scratch terminals afterwards.
- Fetch deps in your own worktree (`mix deps.get`). `mix precommit` is the done gate.
- No script may be added to the repo.

## Done when
- Tests cover: entering a stage with another worker starts one child and records its terminal; the child's result reaches the parent and the child's terminal ends; a child of a child; each refusal above (child finishing the run, child moving outside its scope, parent skipping a child stage); a child that fails to start; stop and finish with children alive; restart at each point without a second child or a lost result; an answer reaching the asking terminal, once, across a restart.
- The built release, with a stand-in for docket and plain programs as agents, works one run through a child stage and one answered question in real Herdr terminals. The report shows the output and says exactly how to repeat it.
- The report says what was tested, what was not, and each choice this brief left to you.
