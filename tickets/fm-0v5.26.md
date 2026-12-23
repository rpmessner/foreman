---
id: fm-0v5.26
title: "Watcher refiles a disagreement bug after it is retitled"
type: bug
status: in_progress
priority: 1
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-23
closed: null
close_reason: null
stage: "review"
---

## For you
When a coordinator retitles a bug the watcher filed, the watcher no longer files the same disagreement again.

## How to check
mix precommit passes. Runner test in a scratch repo: a disagreement files one bug; after that bug is retitled (and separately, closed) further polls and a watcher restart file nothing more for the same build and stage change; a different stage change of the same build still files its own bug; a bug for another ticket with the same change number does not suppress it. The existing test that a real disagreement files one bug stays green.

## Visual change
No

## Details
Found 2026-12-23: skills retitled sk-xki (filed for sk-xr6.88 stage change 7) and the watcher refiled it as sk-1mn on the next poll. `lib/foreman/runner/disagreement.ex` treats a bug as already filed only when `type == "bug"`, `discovered_from == ticket` and the title equals the generated title exactly. Identify the filed bug by something a retitle does not change: `discovered_from` plus a stable marker for the stage change (ticket, stage-log index and `entry_at`) that the watcher writes into the body from `priv/watch_disagreement.txt` and looks for on later polls; fall back to the old exact title so bugs filed before this change still match. Probe what `docket show --json` / the ticket list the watcher already reads returns for body text before choosing; do not add a new store. Touches only `lib/foreman/runner/disagreement.ex`, `priv/watch_disagreement.txt`, the watcher's ticket read if the body is not already available, and tests. Leaves the comparison, the watch lines and the tally alone.

## Notes
- 2026-12-23 user: [instruction 82f4da773d49] Owner said in owner chat, 2026-12-23, about the open question fm-q-955ffa7211dda6d6 (Build model limit): "we'll have to start using claude code proper for builds, we're out of tokens everywhere else". Target: the stopped fm-0v5.26 build and later foreman builds. Change he wants: builds run in Claude Code instead of pi on Codex. Constraints: launch.py has only the Pi and agy: harnesses today, so there is no Claude Code build harness to switch to; the planning record for it is skills decision sk-0kq.4 (default harness and fallback per session type, still open). fm-0v5.26 already has a commit, so models.md says ask him before any harness change; do not relaunch by hand. He has not answered the question itself; it is still his to answer.
- 2026-12-23 user: [instruction 82f4da773d49 acting] Owner answered fm-q-955ffa7211dda6d6 in docket: "start using claude code proper for builds". No harness change and no hand relaunch: the stopped pi terminal t7q0 was ended with a recorded reason and the coordinator (Claude Code) took over the committed build with docket doc takeover, per closeout.md Takeover, to run the gate, review and publish. Later foreman builds run as launch.py --self builds in the coordinator until skills has a Claude Code build harness (sk-0kq.4).
