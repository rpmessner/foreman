# fm-0v5.22: Finish an interrupted owner resume

## Changed

Commit and passing HEAD: `682fe43e607e99a909e7011703a2550bbbef9c77`, based on `b0f099e12f428228e7997a989570a216c4d4dee1`. The worktree is clean. Only `lib/foreman/runner/hold.ex`, `test/foreman/runner_test.exs`, and `README.md` changed. No `tickets/` files, table, pin, or row 8/11 adapters changed.

For an already-`done` resume, Foreman rechecks the completed stop, terminal, round, note order, and the exact Docket hold before replaying `instruct.py outcome … done`. The existing recovery transition completes only after Foreman reads back a cleared hold and verifies the completed resume again. The first-time resume commands are unchanged. A mismatched resume stays held without an outcome call. Foreman never calls `docket release` or edits instruction notes on this path.

Before invoking `instruct.py`, Foreman appends and reads back an existing-format Runner `result` receipt in `loop.md` (`worker: resume-release`, `outcome: attempted:<resume id>`). The receipt belongs to the active hold and survives both polls and runner restarts. If the replay leaves the hold active, Foreman prints the existing diagnostic once and waits. A subsequent manual release still lets it continue. A crash after the receipt and before the command is treated as an ambiguous attempt and is not retried.

## Red and green evidence

| Seam | Red observed | Green |
| --- | --- | --- |
| Replay once and continue from `done` | `t71z`, `mix test --only resume_status:done test/foreman/runner_test.exs`, with the original wait restored: `left: []`, expected the one `instruct.py outcome demo-1 abcdef123456 done --evidence verified stop 123456abcdef` call. | `t722`: one call, one recovery receipt, back to `:awaiting_approve`. The neighboring `recorded`, `seen`, and `acting` cases still pass. |
| Replay leaves the hold active | `t71v`, `mix test test/foreman/runner_test.exs:3364` before the attempt receipt: `left` held four identical outcome calls, `right` held one. | `t722`: one outcome call and one linked-hold diagnostic over two starts and two polls. The fixture returns exit 0 without clearing the hold; Foreman stays held until a separate clear is observed. |
| Refuse a mismatched replay | `t71y`, `mix test test/foreman/runner_test.exs:3395` with the matching checks removed: the no-outcome-call assertion failed for `previous stop`. | `t724`, `mix test --warnings-as-errors test/foreman/runner_test.exs:3396`: wrong stop, round or terminal, newer stop, unfinished stop, another instruction's hold, and unrelated hold all make zero outcome calls. `t722` also passed the unchanged pure guard refusal test. |

The final full suites covered all three seams again. Offline `docket check` in the main checkout returned `valid: true`, with no errors.

## Real script probes

Ran against the clean script files at skills commit `830301681fd7d5e5522dc51cb4f7ddc5604869cd`, which contains the sk-xr6.76 replay and prose-resume changes. Command:

```sh
cd /tmp/fm-0v5.22-probe.K9r1kd && nice -n 19 python3 -B probe.py
```

The probe runs the real `instruct.py` in a fresh temporary Git repo for each variant. Only Docket and Herdr are stubbed. Relevant output:

```text
instruct.py outcome x-1 edb57891c854 done --evidence verified stop e5e20d7fd885
refused: Command '('docket', 'release', 'x-1')' returned non-zero exit status 1.
Before replay: recorded done, active hold instruction:e5e20d7fd885
instruct.py outcome x-1 edb57891c854 done --evidence verified stop e5e20d7fd885
done edb57891c854
After replay: holds {}, notes byte-identical, release calls 2
```

The prose-resume variant (`6b751eae751a`) produced the same result. Each run counted one failed release and one successful release. `nice -n 19 python3 -B receipt_probe.py` in the same probe directory ran the real `loop_record.py runner x-1 result` and verified the exact append and receipt fields.

## Scratch release

Herdr `t73h` built `MIX_ENV=prod mix release foreman` under `nice -n 19` with `ERL_FLAGS='+S 4:4'`. From `_build/prod/rel/foreman`, it ran `bin/foreman eval 'Code.require_file("/tmp/fm-0v5.22-probe.K9r1kd/release_smoke.exs")'` with scratch discovery and stub dispatch/transport. Exit 0. The released runner loaded an interrupted `:closing` build and observed this order:

```text
scratch release: held at startup, one done replay, back to closing
loop_record.py runner smoke-1 result {… "worker":"resume-release"}
instruct.py outcome smoke-1 abcdef123456 done --evidence verified stop 123456abcdef
loop_record.py event smoke-1 recovery … --resume-at closing
```

## Review notes

- **Standards: Ready.** The state-machine skeleton still owns the transition; `lib/foreman/runner/hold.ex:336` completes the interrupted effect before writing recovery. The restart test now synchronizes on `Runner.snapshot/1` before checking the command log, so it cannot read before startup reconciliation finishes. No unrelated adapters reviewed.
- **Spec: Ready.** The already-`done` branch, first-time outcomes, and refusals are covered at the runner boundary. Without a clear readback there is no recovery receipt. No change to the table, pin, or rows 8/11. Live rollout was outside scope.
- **Risk: Ready.** The safety fact is that the command requires the matching stop hold and a newly read-back receipt for this resume (`hold.ex:556–634`), and recovery requires the hold to be absent. Proof level 4 from the mismatch, attempt persistence, and real-script checks; the built release also exercises the happy path against stubs. Foreman rejects concurrent changes detected during receipt readback; this is not a transaction across Docket and the loop record. No Critical or Important findings remain.

## Final gates

Recorded command list: `mix precommit`. Ran in `t727`, from `~/dev/utils/foreman`:

```sh
nice -n 19 env ERL_FLAGS='+S 2:2' \
  FOREMAN_SKILLS_CHECKOUT="$HOME/dev/utils/skills" \
  HOUSE_GUARD_CHECK_FILE="$HOME/dev/utils/skills/pi/house-guard/check-file.py" \
  python3 "$HOME/dev/utils/skills/skills/dispatch/scripts/closeout.py" gate fm-0v5.22 --gate 'mix precommit'
```

Exit 0 at `682fe43e607e99a909e7011703a2550bbbef9c77` with the zero-warning compile gate. Terminal output:

```text
check_gate fm-0v5.22: ok
gates fix/fm-0v5.22-replay-resume-done: ok
```

`builds/fm-0v5.22/gates.json` records that HEAD and exit 0. Herdr `t72p` ran the following in order on the same HEAD under `nice -n 19`, with `ERL_FLAGS='+S 4:4'` and the same skills and guard settings:

| Command | Seed | Result |
| --- | --- | --- |
| `mix test --warnings-as-errors --max-cases 4` | 215904 | 263 tests, 0 failures, 1129.5 s |
| `mix test --warnings-as-errors --max-cases 4` | 208688 | 263 tests, 0 failures, 888.1 s |
| `mix test --warnings-as-errors --max-cases 1` | 899034 | 263 tests, 0 failures, 999.3 s |

All scratch command terminals exited and are left for coordinator removal: `t71h`, `t71k`, `t71p`, `t71q`, `t71r`, `t71s`, `t71v`, `t71x`, `t71y`, `t71z`, `t722`, `t724`, `t727`, `t72p`, `t73h`. No child agents, preview, push, PR, or merge. No implementation work remains; publication and ticket close-out belong to the coordinator.

## Not verified

- No live Docket hold was cleared. The running release used stubs; the real dispatch scripts used scratch repos.
- The process-restart test does not cover host power loss or simultaneous out-of-band edits after the last readback. A receipt with an ambiguous command result suppresses further replay rather than guessing whether the command ran.
