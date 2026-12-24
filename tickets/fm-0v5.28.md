---
id: fm-0v5.28
title: "Use the typed relay fields from skills in the answer relay"
type: task
status: closed
priority: 1
parent: fm-0v5
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-23
closed: 2026-12-23
close_reason: "Merged PR 32 at cd93854: answerer receipt uses typed digest and question_id; answerer packet is JSON with relay_target read through validate_result.py answerer-packet. 43 relay tests and 7 bad-packet cases pass; mix precommit passed at publish; real loop_record.py accepted the receipt. Serial suite not run."
stage: "end"
---

## For you
The runner's answer relay records what it answered and where the answer goes in the typed fields skills now provides, so a change of wording cannot lose who answered or send an answer to the wrong terminal.

## Why now
Skills merged sk-xr6.85 (PR 344): the runner `result` receipt accepts optional `digest` and `question_id`, and `validate_result.py answerer-packet` validates a JSON answerer packet with a structured `relay_target`. fm-0v5.8 shipped with two workarounds for exactly these gaps and a note to drop them when skills landed the fields.

## Touches
lib/foreman/runner/question.ex (receipt fields `outcome` as a plain word plus `digest` and `question_id`; the relay target read from the packet's `relay_target` object through `validate_result.py answerer-packet`, no regex); lib/foreman/runner/packet.ex and drive.ex (`start_answerer` writes the answerer packet as the JSON object in docs/specs/factory-runner.md: ticket, round, head, result, question, inputs, relay_target); records.ex only where the answerer receipt is matched; their tests and stub fixtures; README if it describes the packet.

## Leaves alone
Every other worker's packet; the relay send and the `relay_attempt` / `relay_delivered` receipts; exactly-once rules; the checks of the pin against the live terminal and of the stored digest against the current result bytes; the table and the pin.

## How to check
mix precommit passes. Runner tests in a scratch repo: an answered result writes a receipt with `outcome: "answered"` and a 64-hex `digest`; an owner result writes `outcome: "owner"`, `digest` and `question_id`; neither packs anything into `outcome`. The answerer packet is a JSON file that the real `validate_result.py answerer-packet` accepts, with no `Relay target:` line anywhere; a packet whose `relay_target` is missing, malformed or differs from the live terminal relays nothing. A restart between the result and the relay still relays once from the stored receipt and pin. The real `loop_record.py runner <ticket> result` accepts the new receipt in a scratch repo.

## Risk or cost
Low to medium. The relay's safety rests on the pin and digest comparisons; they must survive the change of format unchanged. Receipts in the old packed form are not read after this change; drive has never been enabled, so none exist outside tests.

## Visual change
No

## Details
Contract: `~/dev/utils/skills/builds/sk-xr6.85/report.md` and docs/specs/factory-runner.md there (decision 18 answerer packet, decision 23 result receipt). Current workarounds: `question.ex` `verify/4` (`"outcome" => "answered:<sha>"` or `"owner:<qid>:<sha>"`), `pinned_target/2` (regex on `Relay target:`), and `drive.ex` `start_answerer` (writes that line into the packet evidence).
