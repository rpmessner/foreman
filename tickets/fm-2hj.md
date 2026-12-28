---
id: fm-2hj
title: "Foreman runs a plain Open Factory Spec factory alongside docket"
type: feature
status: in_progress
priority: 2
parent: null
blocked_by: []
related: ["fm-0v5","fm-lvf"]
supersedes: []
discovered_from: null
labels: []
created: 2026-12-27
closed: null
close_reason: null
stage: "review"
---

## For you
Docket and foreman run side by side. Docket holds tickets, questions and approvals. Foreman runs whatever a plain Open Factory Spec 0.2.0 factory describes, and nothing in it copies the old Python scripts.

## Why now
The owner asked for this on 2026-12-27: "don't worry about it matching all these fucking python scripts". Today's foreman replays the scripts' build records and calls them for most steps.

## Touches
- foreman: a new small runner. The old runner code is deleted, not ported.
- The factory folder in skills: a short factory without the `x-runner` table.
- docket: only what is needed to show a run's stage and pass on approvals and answers.

## Leaves alone
Docket's tickets and approvals, Herdr, and the guards against destructive commands, leaked secrets and unapproved merges.

## How to check
Approve one small real ticket. With no coordinator session and no Python script involved, foreman starts it, docket shows its stage, a question reaches the board and its answer reaches the agent, and the work merges only after the owner's Approve.

## Risk or cost
Medium. The spec doesn't say how to store state, retry, start agents or handle git, so those few choices are ours. The first version keeps them minimal.

## Visual change
No

## Details
What the spec says (SPEC.md 0.2.0 and docs/blueprints.md):
- One foreman worker drives the blueprint. It is an agent that uses judgment: conditions between stages are plain language, not code.
- A stage with the same worker runs in that agent's session. A stage with a different worker is a child run.
- A gate pauses the stage until a person's answer satisfies it.
- An automation starts work from a trigger.
- A blueprint is optional.

What the runner does:
- [ ] Reads and validates `factory.yaml`, the worker files and imports, and reports any reference it can't resolve
- [ ] Trigger: a ticket the owner approved, when docket grants a build slot
- [ ] Starts one foreman agent for that ticket in its own worktree, through Herdr
- [ ] Starts a child run when the foreman agent enters a stage with another worker, and hands back its result
- [ ] Gates: a docket question or picture pick, and the owner's Approve on the pull request. The run waits and then resumes the same agent
- [ ] Saves only the run, its current stage, its terminals and any gate it is waiting on, so a restart continues
- [ ] Shows the current stage on the docket ticket

What it does not do:
- Call or imitate `launch.py`, `closeout.py`, `loop_record.py`, `go-state.py`, `instruct.py` or any other dispatch script
- Read or write `loop.md` stage logs, compare itself with coordinators, or run in watch mode
- Carry a transition table of its own, or `x-` keys that define the flow

The first factory is short: build, then merge, with a pictures gate for visible changes and the Approve gate before merging. Review is a separate worker that the foreman agent uses when a change is risky.

Replaces the approach in fm-0v5 (Factory runner, phase 2) and fm-lvf. Close those once the owner approves this. The skills ticket for deleting the scripts is sk-biw.

## Notes
- 2026-12-27 docket: Backlog: Deferred by request
- 2026-12-27 user: Coordinator plan (t807, 2026-12-27): built in slices on this ticket, one pull request each. Slice 1 (build fm-2hj-read-factory, Pi on Sol): read and validate an OFS 0.2.0 factory folder and report unresolved references; new namespace, no old runner code touched, no agents started. Imports are reported unresolved in slice 1 (no local source convention, no fetching). Later slices, in order: run state and restart; start the foreman agent on a granted ticket through Herdr; child runs; gates through docket; stage shown on the ticket; delete the old runner. The short factory in skills and the docket display need tickets in those repos.
- 2026-12-27 user: [instruction 29cf143af4d8] Answer to your question: (a). The owner approved fm-2hj, and its text says to close fm-0v5 and fm-lvf, so close fm-lvf and its children, and fm-0v5 with .11, .12, .13 and .38, as replaced by fm-2hj. Keep the unmerged branch feat/fm-0v5.38-settings-guards. This replaces 2bb940941162; the trial is dropped. fm-40e is not named in fm-2hj, so leave it unstarted and open. Keep the new runner free of the old route: no dispatch scripts, no loop.md, no parity with the old table. Stop the old watcher once nothing needs it.
- 2026-12-27 user: [instruction 29cf143af4d8 acting] closing fm-lvf and children, fm-0v5 with .11/.12/.13/.38 as replaced by fm-2hj; keeping branch feat/fm-0v5.38-settings-guards; stopping the old watcher
- 2026-12-27 user: [instruction 29cf143af4d8 done] closed (docket show): fm-lvf, fm-lvf.1-.5, fm-0v5, fm-0v5.11/.12/.13/.38. Branch feat/fm-0v5.38-settings-guards kept at 8a89e12 with its worktree. fm-40e left open and unstarted. Old watcher t8dr killed and removed. Build terminal t1041 removed after its report.
- 2026-12-27 user: [instruction dc6b4f438c40] The two tickets: (1) skills sk-l7t, a short plain factory that replaces factory/factory.yaml in place, after the launch scripts are deleted. (2) docket docket-xsr, one connection between docket and foreman, designed in docket docs/specs/foreman.md. The owner has not approved that design yet (docket-q-b711fb46747610ed), so do not build against it until they accept. It also proposes foreman stage, foreman ask and foreman done as the only commands agents use. Your slices for run state, starting agents, gates and showing the stage should follow it once accepted. If something in it doesn't fit the Open Factory Spec, note it on fm-2hj and I will change the design.
- 2026-12-27 user: [instruction dc6b4f438c40 acting] read docket docs/specs/foreman.md against OFS 0.2.0 SPEC.md; noting misfits; not building against it
- 2026-12-27 user: Foreman coordinator's read of docket docs/specs/foreman.md (draft 2026-12-27) against Open Factory Spec 0.2.0. It fits overall: the spec leaves triggers, state and human gates to the runtime (SPEC 5.3, 5.4). Five points for the design: (1) finish has outcomes merged, stopped, failed only. A blueprint is optional and a run can reach end with no pull request (SPEC 5.3: end reachable from start in every scope; the spec's own example ends in a handoff answer). A fourth outcome is needed for 'reached end, nothing to merge', and what it does to the ticket. (2) ask has a kind (question, pictures, merge) but an OFS gate has only when, prompt and outputs (SPEC 5.3 gates). Something must pick the kind without an x- key carrying flow: I suggest the agent picks it when it calls foreman ask, and merge is asked by foreman itself, never by an agent. (3) progress carries one stage. OFS stages nest (a stage can be a group or an imported scope) and a stage with another worker is a child run. Stage should be a path such as engineering/implement, and child runs stay inside the one docket run. (4) start carries project and checkout but not which factory to run. Say where foreman finds the factory folder: in the project's checkout, else one named default. (5) foreman stage lets the agent report the stage, which matches the spec (the scope's worker judges transitions in plain language). Foreman will still refuse a stage that is not a 'to' of the current one in the factory file; that is reading the factory, not a table of its own. Not building against the design until the owner accepts it (docket-q-b711fb46747610ed).
- 2026-12-27 user: [instruction dc6b4f438c40 done] five fit notes recorded on fm-2hj; sk-l7t and docket-xsr noted for later slices; nothing built against the unapproved design
- 2026-12-27 user: [instruction 79f7108aae62] The owner accepted the docket and foreman design (docket-q-b711fb46747610ed), so your later slices may build against docket docs/specs/foreman.md. Your five points are settled there: (1) a fourth outcome, done, for work with nothing to merge; it closes the ticket, so foreman must refuse it while the run has unmerged commits or an open pull request. (2) The agent picks question or pictures; only foreman asks merge. (3) The stage is a path, and child runs stay inside the one docket run. (4) Which factory to run is foreman's own setting; docket never sends it. Start with one shared default. (5) Yes, foreman refuses a stage the factory does not allow next and names the ones it does. docket-xsr is still in Backlog until the owner approves the ticket, so agree the message types and recorded conversations with t805 before relying on them.
- 2026-12-27 user: [instruction 79f7108aae62 acting] design accepted; later slices follow docket docs/specs/foreman.md; agreeing wire types with t805 before relying on them
- 2026-12-27 user: [instruction 79f7108aae62 done] owner acceptance read from docket-q-b711fb46747610ed; five settled points noted; t805 asked for the message types and recorded conversations
- 2026-12-27 user: Wire format for later slices: docket-xsr first schema at docket commit 4f02cfeb52aa2cc78eb12edc32154c4492b96688 (branch feat/docket-xsr-connect, not pushed). Copied for foreman's tests, pinned to that commit: /var/tmp/ofs/docket-wire-4f02cfeb/connect.rs (types and frame meaning) and connect.conversations (recorded conversations; stage is a JSON array of path parts, one JSON frame per line, sender-prefixed in the fixture). The JSON Schema comes from 'docket connect --schema' in that worktree; not generated yet on the foreman side. The docket coordinator reports schema changes.
- 2026-12-27 user: Wire format copy updated: docket commit 1dcda98432298c9012ddce8019132e0206dbd4b0 adds the JSON Schema. All three files (connect.rs, connect.conversations, connect.schema.json) and a COMMIT file are in /var/tmp/ofs/docket-wire-1dcda984/; use this copy, not the 4f02cfeb one.
- 2026-12-28 user: Wire format copy for the protocol slices is now /var/tmp/ofs/docket-wire-bae8a014/ (docket PR 656 head bae8a014017887c65593b148c23f3faf4f563d36; schema unchanged since b110e661). Supersedes the 1dcda984 copy. Adds answer outcomes merged and unanswered, declining an offered run with finish stopped or failed, and grant diagnostics as refusal frames with id null.
- 2026-12-28 user: Connection gap found in slice 2: foreman cannot refuse a line from docket (no refusal in FromForeman), and docket's run table lacks offered -> finished. Docket filed both as docket-583 (backlog, needs owner Go). Until it lands and docket sends a new schema commit, foreman logs a bad line locally, sends nothing and does not ack. A later slice adds the refusal frame when the pin moves.
- 2026-12-28 user: Agreed with docket (t805) for docket-583, not final until its schema commit arrives: foreman -> docket refusal {type, id or null, line or null, reason: unparseable|schema|unsupported_version}; line counts every newline-ended line docket wrote on the connection; refusals are not acknowledged and carry no id of their own; hello version goes to 2 and foreman sends refusal only when docket says 2 or more; a refused answer leaves the run waiting and is delivered once more after the next hello. Slice 2 stays on version 1 and sends no refusal.
- 2026-12-28 user: Next wire copy, not yet merged in docket (docket-583, PR awaiting owner Approve): /var/tmp/ofs/docket-wire-2efa7282/ at docket commit 2efa72828a76411028ecc1288cda4533bf172933. Version goes 1 -> 2 and hello requires 2; adds foreman -> docket refusal. Slice 2 is pinned to bae8a014 (version 1). The slice after it moves the pin to this copy once docket-583 merges, before foreman is wired to a live docket.
- 2026-12-28 user: Slice 2 merged as PR 45 (d1f5211). Releasing the close-out hold on docket-583: slice 3 (the process that runs docket connect, saves before sending and reconnects, tested against a stand-in program) does not depend on the schema version. The move to version 2 with foreman's refusals is its own later slice and does wait on docket-583 (docket PR 658).
