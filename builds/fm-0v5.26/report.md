# fm-0v5.26: Recognise a watcher-filed bug after a retitle

Written by the coordinator (t5cj) after taking the build over. The pi build committed `4178f18` and then stopped on a provider usage limit before its gate, serial suite and report. The owner answered fm-q-955ffa7211dda6d6 to use Claude Code for builds; the terminal was ended with a recorded reason and `docket doc takeover fm-0v5.26` was run.

## What changed

`lib/foreman/runner/disagreement.ex` treats a disagreement as already filed when a bug discovered from the same ticket has either the generated title (as before) or, in its body, the exact line `Foreman disagreement: <ticket>, stage log index <n>, <entry_at>`. `priv/watch_disagreement.txt` writes that line into each new bug under Touches. The test fixture `test/fixtures/runner/dispatch.py` gains an opt-in switch so runner tests can use the real docket in a scratch repo for `ls` and `new`.

Commit: `4178f18` on `fix/fm-0v5.26-bug-dedupe`, base `55a2c36`.

## Evidence

- Real docket output the key is read from: in the skills checkout, `docket ls --json` (the watcher's existing read) returned 421 tickets including closed ones, each with `body`; `sk-xki` (retitled, in progress) and `sk-1mn` (closed) both have `discovered_from: sk-xr6.88`.
- Coordinator run in the build worktree: `mix test --max-cases 2 test/foreman/runner_test.exs:545:586:619:637:659`: 7 tests, 0 failures. These cover: one bug filed; no refile after a retitle; no refile after a close; a later stage change files its own bug; a bug from another ticket with the same change number does not suppress filing; an old-style bug with the exact title still counts.
- The builder's screen before it stopped showed the same focused run passing after `mix format --check-formatted`.
- Red evidence for seams 1 and 2 was not recorded by the builder before it stopped. The production behaviour is the red: `sk-1mn` was filed for a change already filed as `sk-xki`.

## Review findings

See `builds/fm-0v5.26/review.md`: Standards 1 Minor, Spec 1 Minor, Risk 1 Minor; nothing Critical or Important.

## Final gates

The recorded gate `mix precommit` runs at publish through `closeout.py publish` (format, compile with warnings as errors, generated table, model, parallel suite).

## Not verified

- The serial suite (`mix test --max-cases 1`) was not run for this tip.
- Seams 1 and 2 were not observed red in a recorded test run.
- Not exercised against the running watcher; it needs a rebuild and restart after merge.
