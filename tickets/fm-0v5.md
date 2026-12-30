---
id: fm-0v5
title: "Factory runner (phase 2)"
type: epic
status: closed
priority: 0
parent: null
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-19
closed: 2026-12-27
close_reason: "Replaced by fm-2hj: the owner approved a new small runner for a plain Open Factory Spec factory and dropped this approach (instruction 29cf143af4d8). Shipped under this epic: the generated build machine, watch mode and the runner through fm-0v5.37. Not reached: driving any project (fm-0v5.11 to .13 closed unmet). README: not updated here; the old runner is deleted under fm-2hj and the README is rewritten with it."
---

## For you
A deterministic runner in Elixir drives every build from Go to close-out on the shared factory, taking each mechanical step itself and starting a fresh agent for each judgment or writing job. The owner keeps Go, the design pick and Approve.

## Why now
Owner approved the runner breakdown (sk-q-d34936e7a75664a4, 2026-12-19) at P0: factory work ranks first. Phase 2 of the factory (skills epic sk-xr6).

## Touches
This repo: a fresh Mix project on top of the old main (the legacy branch keeps the old code), its gate, and its pull requests. Script additions live in skills under sk-xr6.

## Leaves alone
Docket, Herdr, the ticket format, the dispatch scripts as the implementation of each step.

## How to check
Spec acceptance checks 1 to 23: done when skills, docket and dotfiles each had a runner build from select to end and the last 5 had no missing-rule hold.

## Risk or cost
Large.

## Visual change
No

## Details
Spec: docs/specs/factory-runner.md in the skills repo (merged in PR 234), with its pack factory-runner.design.md. Ticket breakdown: docs/specs/factory-runner.tickets.md in skills.

## Notes
- 2026-12-19 docket: Backlog: Created without an approved epic
- 2026-12-22 user: Coordinator t5cj, 2026-12-22: before any repo is set to drive, sk-xr6.79 must land. The runner's owner-resume guard (fm-0v5.20, row 40) trusts '[instruction …]' notes in the ticket body, and skills confirmed nothing checks who wrote one: docket records every note's author as 'user' and no hook refuses an instruction note from a build session. A build could write itself a resume or an outcome line. Also open in skills: sk-xr6.76 (resume done-before-release cannot be replayed), sk-xr6.80 (JSON read so Foreman drops its copy of the note pattern), sk-xr6.65 (typed abandonment record).
- 2026-12-26 user: [instruction 80bf513dfa05] Owner, 2026-12-26 (docket-q-17473c1bcaec1cde): "Keep foreman (fm-0v5.11 to .13) and all of Home (docket-boo) going. Pause the other 33. Bring the code moves back once docket and dotfiles are on the runner (fm-0v5.13). Land the skills settings work already in progress, then update the runner once before retrying skills. New tooling tickets wait in Backlog unless they unblock foreman, Home, project settings or form-engine, or fix something stopping my work." List: docket builds/docket-n0r/pause.md. Your part: move fm-lvf.1 to .5 to Backlog. Keep fm-0v5.11, .12 and .13 going. fm-0v5.36 and .37 finish. After them, do not bump the blueprint pin for each skills change: wait until the skills coordinator says the sk-04s work in progress has merged, update the runner once, then retry skills on the runner (fm-0v5.11). When fm-0v5.13 closes, tell the docket, skills and dotfiles coordinators to bring back their paused code moves, and bring back fm-lvf.1 to .5. From now on file new tooling tickets in Backlog and leave them there, unless they meet the exceptions in the quote. Do not stop any running build.
- 2026-12-26 user: [instruction 80bf513dfa05 acting] moving fm-lvf.1 to .5 to Backlog; fm-0v5.36 and .37 continue; pin bumps batched until sk-04s merges
- 2026-12-26 user: [instruction 80bf513dfa05 done] fm-lvf.1 to .5 now deferred (docket show); docket check valid; no build stopped. Standing parts kept: no per-change pin bump after fm-0v5.36/.37, one runner update when skills says sk-04s merged, then fm-0v5.11; at fm-0v5.13 close tell docket, skills, dotfiles coordinators and bring back fm-lvf.1-.5; new tooling tickets stay in Backlog
- 2026-12-27 user: [instruction 2bb940941162] Owner started a plan in chat on 2026-12-27 ("Start the plan"): try a short set of rules in place of the fixed build route (skills ticket sk-biw). Foreman would lock in today's route, so pause its move to running builds. (1) Do not switch any project to drive: hold fm-0v5.11, fm-0v5.12 and fm-0v5.13 with the plain reason "waiting for the owner's decision after the sk-biw trial". (2) fm-0v5.38 (update the runner for the skills settings work) only serves that move: let its build stop at a clean committed point, keep its branch, and do not merge or install it. (3) Move fm-lvf and its open children, and fm-40e, to Backlog. (4) Watch mode may stay as it is. (5) Do not file the owner step to end the skills coordinator. Nothing is cancelled or deleted: the owner decides on foreman after the trial. Reply on this note with what you held or parked.
- 2026-12-27 user: [instruction 2bb940941162 acting] holding fm-0v5.11/.12/.13, stopping fm-0v5.38 at a committed point without publish, parking fm-lvf, children and fm-40e
- 2026-12-27 user: [instruction 2bb940941162 reply] Held: fm-0v5.11 and fm-0v5.38 (reason 'waiting for the owner's decision after the sk-biw trial', waits on sk-biw). Refused by docket: holds on fm-0v5.12 and fm-0v5.13 ('hold requires a ready approved ticket'; both are blocked, .12 by fm-0v5.11, so neither can start). Refused by docket: Backlog for fm-lvf, fm-lvf.1 to .5 and fm-40e ('Only the owner can park marked work'; all carry the owner's Go). fm-lvf.2 to .5 and fm-40e are blocked; fm-lvf.1 becomes ready when docket-q9m.2 and fm-0v5.11 close; I start none of them. fm-0v5.38 build t1041 told to stop at its committed head 8a89e12 after the running gate, branch feat/fm-0v5.38-settings-guards kept, no publish, merge or install. No project switched to drive; watcher t8dr left watching; no owner step filed.
- 2026-12-27 user: [instruction 2bb940941162 done] replaced by instruction 29cf143af4d8 (notes of fm-2hj): trial dropped; fm-0v5 and children closed as replaced by fm-2hj
