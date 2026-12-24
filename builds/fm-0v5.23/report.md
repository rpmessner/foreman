# fm-0v5.23 — Blocked (partial)

`instruct.py status <ticket> --json` cannot distinguish a resume created after the stop completed from one created before it completed. Per the brief, I stopped before changing Foreman. The worktree is clean at base `a154116c8c94da98bea0285d4307d7e7fd652c35`. No commits, tracked file changes, or child terminals.

## Evidence

Ran `bash /tmp/fm-0v5.23-status.45q09T/probe.sh` (exit 0). It seeded notes with real Docket in a scratch Git repo and read them with the real `instruct.py status <ticket> --json` from skills checkout `9f532f24e527a72b6d50d1e93d2c42bb62af9f98`. It did not interrupt a terminal or release a hold. The script asserted byte equality for both pairs below.

| Note index | Valid history (`probe-8uh`) | Premature history (`probe-og6`) |
| --- | --- | --- |
| 0 | Stop created | Stop created |
| 1 | Stop seen | Resume created |
| 2 | Stop acting | Stop acting |
| 3 | Stop done | Stop done |
| 4 | Resume created | Resume seen |
| 5 | Resume acting | Resume acting |
| 6 | Resume done | Resume done |

At index 5, both commands returned:

```json
[{"id": "123456abcdef", "kind": "stop", "status": "done", "round": "2", "terminal": "t2", "order": 3, "binding": true}, {"id": "abcdef123456", "kind": "resume", "status": "acting", "round": null, "terminal": null, "order": 5, "binding": null}]
```

At index 6, both commands returned:

```json
[{"id": "123456abcdef", "kind": "stop", "status": "done", "round": "2", "terminal": "t2", "order": 3, "binding": false}, {"id": "abcdef123456", "kind": "resume", "status": "done", "round": null, "terminal": null, "order": 6, "binding": null}]
```

After adding a later stop and a prose resume to `probe-8uh`:

```json
[{"id": "123456abcdef", "kind": "stop", "status": "done", "round": "2", "terminal": "t2", "order": 3, "binding": false}, {"id": "abcdef123456", "kind": "resume", "status": "done", "round": null, "terminal": null, "order": 6, "binding": null}, {"id": "012345abcdef", "kind": "stop", "status": "recorded", "round": "2", "terminal": "t2", "order": 7, "binding": true}, {"id": "345678abcdef", "kind": "ordinary", "status": "recorded", "round": null, "terminal": null, "order": 8, "binding": null}]
```

The empty ticket `probe-csq` returned `[]`.

## Review notes

- **Standards:** No code diff to review. The probe used real commands in a scratch repo. No replacement note parser was added.
- **Spec (blocking):** `BuildGuards.matching_stop?/1` requires `resume.first > stop.last` for both pending resume and completed resume. Here that comparison is `4 > 3` in the valid history and `1 > 3` in the premature history. Array position can establish whether there is a later stop, but cannot place resume creation relative to the earlier stop's outcome. The existing pure guard test explicitly refuses a resume whose `first` is earlier than `last`.
- **Risk (blocking):** Comparing only `order` would admit the premature history. Binding cannot distinguish the histories either, including when replay would otherwise be allowed by the exact hold. No guard was changed.

## Remaining work

Skills needs to expose a stable creation-note index in the same index space as the existing latest-note `order`. Preserve row order and all existing fields. After that lands, implement the Foreman adapter and start the three failing-first checks from the brief. The skills change is outside this build's scope.

## Not verified

No Foreman implementation, failing-first tests, or final gate run. `mix precommit`, the two parallel suites, the serial suite, and parser removal remain pending. No live Herdr stop or resume was attempted.
