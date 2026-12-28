# fm-2hj, slice 3: The Docket connection process

## What changed

- `Foreman.Connect.Session` opens `Foreman.Runs`, sends `hello` to the child, and calls `Connect.step/3` for each complete line within the size limit. It saves the run before adopting the snapshot, writing to the child, or dispatching the effects. A failed save reports `unavailable` and sends no acknowledgement.
- The session reconnects without stopping or rewriting runs. It waits for Docket's matching `hello` before replaying the outbox. The version 1 schema and conversation pin are unchanged. No supervisor, command, or live effect handler starts the session.
- `Connect.step/3` rejects a local request that reuses a pending frame ID. `RunLife` refuses a `merged` finish unless the last answer was `approved` or `merged` for that exact commit.

## Choices

| Topic | Choice |
| --- | --- |
| Process | A GenServer runs the effects from the `Foreman.Fsm` session table. `Foreman.Connect.Transport` lets tests replace the Erlang port adapter. The adapter starts the executable without a shell. |
| Connection | The caller supplies the child's working folder. The default is `docket connect`. Backoff doubles from 250 ms to 30 seconds and resets after a successful hello. An unsupported version uses the same backoff. A null-ID grant diagnostic can reach the handler before hello, but run effects cannot. |
| Framing | The limit is 1 MiB before a newline. Partial lines survive across reads. The session discards over-limit bytes until the next newline and reports one `invalid` problem. It numbers every newline-ended line per child, starting at 1. No version 1 refusal goes on the wire. |
| Retry | One configurable 5-second timer retries pending frames in run and outbox order. `unavailable` leaves a frame pending. A persisted acknowledgement or permanent refusal removes it. Stale child and timer messages are ignored. |
| Local request | `Session.request/3` takes a frame without an ID and returns `{:ok, id}` once saved and written. An unavailable connection rejects new work. A failed child write reports `queued?: true` and the ID if the frame is already saved. The caller supplies ask IDs and context facts. |
| ID allocation | The session reserves `foreman-N` in `.frame-id` with a synced temp file and rename before a frame can use it. The counter stays with the runs folder and does not shrink after acknowledgements. Gaps are allowed. Run snapshots retain their original format. |
| Handler | `{:offer, frame}` asks for a decision without applying the offer. Only `:accept` admits it. No decision yields a saved `failed` finish. `{:start, frame}` follows the save and the acknowledgement attempt. Unreadable snapshots reach the handler and stay in place. Handler and pure step exceptions are logged. |

## Evidence

The five focused files passed with 43 tests and no failures:

```sh
env ERL_FLAGS='+S 4:4' nice -n 19 mix test test/foreman/connect_session_test.exs test/foreman/connect_invariants_test.exs test/foreman/connect_test.exs test/foreman/connect_conversations_test.exs test/foreman/runs_test.exs --max-cases 4 --warnings-as-errors
```

- `/var/tmp/fm-2hj-session-{hello,reconnect,persist,framing,request,retry,port}-red.log` record the initial failures for hello, reconnect, failed-save reporting, framing, decline, requests, retries, and port output.
- `/var/tmp/fm-2hj-session-replay-red.log` shows each recorded conversation failing when answer and stop effects are withheld. It also shows the unreadable snapshot and raising-handler tests failing without their error handling. Replay substitutes the IDs allocated by Session. The first progress acknowledgement crosses the recorded duplicate in transit. The missing-run probe is refused locally before the test feeds in Docket's recorded refusal.
- `/var/tmp/fm-2hj-session-{invariants,machine,crash,risk}-red.log` show the missing ID and merge guards, a changed lifecycle row, missing replay after a killed session, and regressions in save ordering, backoff reset, and ID allocation. All mutations were reverted.
- `/var/tmp/fm-2hj-session-green.log` records the last focused run. A killed session leaves an outbox that replays only after peer hello. The real port uses `head -n 1` to prove newline and UTF-8 delivery and exit handling. The new tests do not use `Process.sleep`, fire real timers, or start live Docket.

## Review notes

- **Standards: ready.** `SessionLife` and `RunLife` use the house DSL. A new test checks the generated session matrix and diagram. The existing run lifecycle matrix agrees with the added guard row. No critical or important findings. The legacy runner was outside scope.
- **Spec: ready.** All three pinned conversations run through the session. The two pure fixes refuse duplicate pending IDs and unapproved merge reports. The diff leaves the snapshot format, wire pin, and release activation paths unchanged. No critical or important findings. Live activation was outside scope.
- **Risk: ready.** The review replaced `:nosuspend` writes with normal port backpressure so a busy pipe cannot cause a reconnect that endlessly replays the same prefix. The main safety fact is that Foreman cannot acknowledge an unsaved change. This is level 4 proof: moving the write first produced an ACK in the test that breaks the real `Runs.put/2`. Reverting it restored the test. Reopening after a killed session and after a lost answer ACK also passed. No critical or important findings remain.

## Not verified or remaining

No live Docket connection, merge, Herdr agent launch, or release activation was exercised. The tests do not cover power loss, competing writers, a peer that never drains its stdin, or a burst large enough to fill the port queue. The session rescues pure step exceptions, but the tests force an exception only at the handler. The version 2 pin, wire refusals, and live handler belong to later slices.

## Commits and gate

- `03359d3645608db88c837df768ce72837caf2455` adds the durable session and the two protocol fixes.
- `84e9ae1cef7bba9f8dad1f772ba01274d2b55650` lets the port apply backpressure during replay. This is the passing HEAD.

Ran `mix deps.get` in the build worktree and left `deps/` there. The first gate ran 409 tests with one failure. An existing `Foreman.FactorySpecTest` got `Waiting for lock on the build directory` ahead of the expected CLI diagnostics. The factory spec and snapshot tests both spawn Mix against `_build/test`. With seed `352083`, the two files reproduced the extra Mix line in a different exact-output assertion at `--max-cases 4` and passed all 20 tests at `--max-cases 1`. No existing tests were changed. See `~/dev/utils/foreman/builds/fm-2hj/gate-fail-3.log` and `/var/tmp/fm-2hj-session-lock-{parallel,serial}.log`.

Passing gate command, in order:

```sh
(cd ~/dev/utils/foreman && python3 ~/dev/utils/skills/skills/dispatch/scripts/closeout.py gate fm-2hj --gate-timeout 7200 --gate 'env FOREMAN_SKILLS_CHECKOUT=$HOME/dev/utils/skills HOUSE_GUARD_CHECK_FILE=$HOME/dev/utils/skills/pi/house-guard/check-file.py ERL_FLAGS='"'"'+S 2:2'"'"' nice -n 19 mix precommit --max-cases 1')
```

Gate terminal `t1095` exited 1 on the first run. Terminal `t1098` exited 0 on the serial rerun. No read-only test sessions were started. The receipt is `~/dev/utils/foreman/builds/fm-2hj/gates.json`. The worktree is clean.

```text
check_gate fm-2hj: ok
gates feat/fm-2hj-session: ok
```
