# fm-0v5.8 part 2 review (answer relay)

Reviewed `feat/fm-0v5.8-relay-answers` at `04b2a7b` (implementation `01ff8e9`, merged with main `dbd8bd8`) by the coordinator (t5cj). Brief: `builds/fm-0v5.8/brief-r3.md`. Report: `builds/fm-0v5.8/report-r3.md`.

Checked here, not taken from the report: read the whole `lib/` and README diff; ran all of `test/foreman/runner_test.exs` on the branch (183 tests, 0 failures, 1256 s); checked that only allowed files changed and that no table, pin, model or ticket file did. The three full suites (287 tests), the mutation run, the built-release scratch runs and `mix precommit` are the build's runs; the gate receipt pins `04b2a7b`.

## Standards

No Critical or Important findings.

- Minor: the answerer's result receipt packs the outcome, the docket question id and a SHA-256 into the receipt's one `outcome` string (`answered:<sha>` or `owner:<id>:<sha>`), because skills' receipt format has no fields for them. It is compared whole against a recomputed value, never parsed loosely, so it fails closed. Typed fields are skills' to add.
- Minor: the relay target pin is a `Relay target: {json}` line inside the answerer packet's evidence text and is read back with a regular expression. A forged line cannot redirect a send, because the pin must equal the live terminal at the loop record's own address, worktree and ticket label. A structured packet field would be cleaner; also skills'.
- Minor: `Hold.read_ask/3` became public for reuse by `Question`.

## Spec

Meets the brief. Rows 15 and 16 relay and return to `building`, `correcting` or `designing`. `relay_attempt` is appended and read back before `hc send`; `relay_delivered` only after a confirmed reply. An attempt without delivery rebuilds as `result-unknown` and holds; nothing resends. The owner's text is accepted only from the question the answerer named, with matching ticket, kind `text` and `asked_by.address` equal to the answerer's terminal, and is read again before the send. Hold, owner stop and pending instruction are checked before the attempt and again before the send. Records with an invalid or out-of-order relay history are refused. The start-answerer change (pinning address, cwd, pid and creation time) is outside the brief's letter, inside its intent, and was reported before it was made.

- Minor: a second question after a delivered answer in the same phase is covered at the record-rebuild level (`answerer-2` in "the loop alone rebuilds every answerer checkpoint") but has no end-to-end test of ask, relay, ask again, relay again.

## Risk

The fact it is safe because of: a send happens only after this run's own locked attempt record, to the pinned terminal, and an attempt can be recorded once per question. Shown by the restart and lost-acknowledgement tests (one send, no retry), the terminal tests (changed address, replaced process, finished terminal: no send), and the real `loop_record.py` refusing a second attempt after delivery.

- Minor, accepted: docket and terminal checks are fresh but not atomic with `hc send`; an ambiguous send holds for recovery.
- Builds asked under part 1 have no target pin in their packet and are refused, not guessed.
- Not verified by anyone: a real answerer model, or a relay into a live build. Delivery means the text was submitted to the terminal, not that the build read it.

Verdict: pass. Standards 3 Minor, Spec 1 Minor, Risk 1 Minor.
