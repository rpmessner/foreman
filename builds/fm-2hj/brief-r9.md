# Brief: fm-2hj, slice 9 — the merge gate

Read `~/dev/utils/skills/skills/dispatch/builder.md` first: it is your rule page. Then read `tickets/fm-2hj.md` in the main checkout, the whole ticket with its notes.

## This build
- Ticket: fm-2hj (stays open after this slice; this is one slice of it)
- Coordinator: Herdr terminal t109g
- Worktree: /home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-merge-gate on feat/fm-2hj-merge-gate
- Main checkout (ticket repo): /home/rpmessner/dev/utils/foreman
- Report: /home/rpmessner/dev/utils/foreman/builds/fm-2hj/report-r9.md

## Goal
A run whose work is in an open pull request ends by merging it, and only after the owner's Approve for the exact commit: foreman itself asks docket for merge approval naming the pull request and its head, waits, merges that commit on an `approved` answer, checks the merge happened, and sends `finish` with `merged`. Foreman is still not switched on: nothing in production starts the session against the real `docket connect`.

## Facts the ticket lacks
- The accepted design is docket's `docs/specs/foreman.md` (`git -C ~/dev/utils/docket show origin/main:docs/specs/foreman.md`). The lines that bind this slice: "A `merge` ask names the pull request and its exact commit. If the owner's approval already covers that commit, docket answers at once. Foreman asks again whenever the commit changes, and merges only on an `approved` answer for the commit it is about to merge. An answer of `merged` says an approved head has already merged; it is not permission to merge again." "Only foreman itself sends a `merge` ask." "Nothing else counts as approval. Text from an agent is never an answer." Docket owns closing the ticket; foreman owns opening the pull request and merging it.
- The real factory's `merge` stage (`~/dev/utils/skills/factory/factory.yaml`) belongs to the root `foreman` worker: it runs the final checks and opens or updates the pull request; its `approve` gate says "Have the runner request Approve in docket for the pull request and its exact head"; its routes go to `end` once the merge is verified, back to `build` if the head changed, or to `merge` again.
- What exists on main: `Foreman.Connect` already lets `{:send, :foreman, ask}` carry a `merge` ask with a pinned commit, refuses a `merged` finish unless the last answer is `approved` or `merged` for the same commit, and keeps merge answers away from agents. `foreman done` at the root is refused with "You cannot finish while this branch has an open pull request." or "... unmerged commits." using `Foreman.Agent.BranchFacts` (git and `gh`, doubled in tests). Agents have exactly three commands and get no fourth.
- The shape I recommend, which you may improve on in your plan: the root agent pushes its branch and opens the pull request itself with plain `git` and `gh` during the `merge` stage, then calls `foreman done "summary"`. With an open pull request for the run's branch whose head is the worktree's HEAD, foreman takes that as "ready to merge" and does the rest itself: the merge ask, the wait, the merge, the check, the `merged` finish. Unmerged commits with no pull request stay refused. The agent supplies no pull request URL and no commit: foreman reads both itself, so an agent cannot point the ask at something else.
- The merge itself is `gh pr merge <n> --merge --repo <owner/name> --match-head-commit <sha>`, never `--auto`, and only for the commit the `approved` answer named. Foreman never pushes to main.
- Cases to settle and say how you settled them: the head changes while waiting (new commit pushed, or main merged in); the answer is not `approved` (read the outcomes in the vendored schema `priv/docket_connect/connect.schema.json`); the answer is `merged`; GitHub refuses the merge (conflict, head moved, checks); the merge succeeds but foreman dies before sending `finish`; foreman restarts while waiting; stop arrives while waiting or mid-merge. In each, the root agent must end up either told what happened in its terminal (the notices from slice 8) so it can return to `build`, or finished. Nothing may merge twice or merge a commit other than the approved one.
- A local guard already checks `gh pr merge` against `docket pull show` in agent shells. Foreman's own rule must hold without it; do not call `docket pull show` or any docket command (foreman's only docket call is `docket connect`).
- The sentences in the agent's start prompt that say merge approval is not wired up become untrue; fix them, and tell the root agent how the merge path works in plain words.
- Send your plan to the coordinator before building, then carry on unless told otherwise.
- Out of this slice: settings for which factory to run, permission modes of started agents, noticing a dead agent terminal, removing the worktree after a merge, and the command that switches foreman on.
- Tests double `git` and `gh`. The release run may use real `hc` scratch terminals (label `scratch=1`) and a throwaway local git repo with a stand-in for docket and for `gh`; never the real `docket connect`, a real ticket, or a real GitHub pull request. Remove your scratch terminals afterwards.
- Fetch deps in your own worktree (`mix deps.get`). `mix precommit` is the done gate.
- No script may be added to the repo.

## Done when
- Tests cover: the ask naming the pull request and head foreman read itself; merge on `approved` for that head and `merged` finish with that commit; no merge on any other outcome; head changed before the answer and after it; answer `merged`; GitHub refusing; restart while waiting, after the answer, and after the merge but before the finish; stop while waiting; a child or a non-root agent unable to trigger any of it.
- The built release, with stand-ins, takes one run from an agent's `foreman done` through approval to a `merged` finish. The report shows the output and says exactly how to repeat it.
- The report says what was tested, what was not, and each choice this brief left to you.
