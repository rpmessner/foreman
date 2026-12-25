---
id: fm-0v5.23
title: "Read instruction history from instruct.py status"
type: task
status: closed
priority: 2
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-22
closed: 2026-12-23
close_reason: "Merged PR 34 at 06bddd0: instruction history is read from instruct.py status --json (created_order and order); no copy of the note format remains in lib; 22 stop/resume/instruction tests and 13 malformed-history cases pass; mix precommit passed at publish. Not verified: a live Herdr stop and resume; serial suite."
stage: "end"
---

## For you
The runner reads the history of your stop and resume instructions from the tool that writes them, instead of from its own copy of the note format. If skills changes how the notes are written, your resume keeps working.

## Why now
fm-0v5.20 had to copy `instruct.py`'s note format into a regular expression (`RepoFacts.instruction_notes/1`) because no command printed the history. Skills has now merged that command (sk-xr6.80, skills PR 335): `instruct.py status <ticket> --json` prints every instruction in note order with id, kind, status, round, terminal, order and binding.

## Touches
lib/foreman/runner/repo_facts.ex (`instruction_notes/1` and its regular expression are replaced by a verified read of `instruct.py status <ticket> --json`); lib/foreman/runner/hold.ex where `resume_candidates` and `current_resume` take the history; lib/foreman/build_guards.ex only if the facts' shape must change; commands.ex for the call; runner and guard tests and their stub scripts.

## Leaves alone
The table and the pin; what the owner-resume guard requires (same ticket, terminal and round, stop done, resume after the stop in note order, no newer stop, the docket hold on that stop); the replay of an interrupted resume (fm-0v5.22); skills' scripts; who may write instruction notes (sk-xr6.79).

## How to check
mix precommit passes. The existing owner stop, resume, refusal and replay tests pass with the history coming from the command. A probe of the real `instruct.py status <ticket> --json` in a scratch repo shows the fields the runner reads, including a prose resume reported as kind `ordinary`. An unreadable, malformed or wrong-ticket answer means no resume, as an unreadable ticket body does today. No copy of the note format remains in lib/.

## Risk or cost
Low. Same facts from a different source. The one behaviour to pin: `order` is the index of the latest note for a row, so "resume follows the stop, no newer stop" must be re-derived against that definition and every refusal case in the guard tests must stay a refusal.

## Visual change
No

## Details
Contract and evidence: `~/dev/utils/skills/builds/sk-xr6.80/report.md`. The copy to remove: `lib/foreman/runner/repo_facts.ex` `@instruction_note`. Needs a skills checkout at or after skills PR 335; no pin change. This does not address sk-xr6.79 (nothing checks who wrote an instruction note), which still gates setting any repo to drive.
