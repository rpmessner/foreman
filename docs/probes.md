# Herdr probes

`hc --version` returned `hc 0.1.23`. The build terminal was `t31s`. All probe targets were scratch terminals started by the build.

## `hc send` to release stdin

The release's `eval` command starts a plain BEAM program, not an agent or an interactive shell. The expression boots `:foreman`, reads stdin by line, and uses `inspect/1` to show each line terminator.

```bash
ERL_FLAGS='+S 4:4' MIX_ENV=prod nice -n 19 mix release foreman
hc run --bg --no-notify --label ticket=fm-0v5.1 --label scratch=1 --cwd "$PWD/_build/prod/rel/foreman" env ERL_FLAGS='+S 4:4' RELEASE_DISTRIBUTION=none bin/foreman eval 'Application.ensure_all_started(:foreman); IO.puts("stdin ready"); Enum.each(IO.stream(:stdio, :line), fn line -> IO.puts("stdin " <> inspect(line)) end)'
hc read t31w --lines 12
hc send t31w 'single'
hc send t31w $'multi one\nmulti two'
hc send t31w rapid-one
hc send t31w rapid-two
hc read t31w --lines 18
```

`hc run` returned `t31w`. The first `hc read` showed `foreman 0.1.0 started` and `stdin ready`. All four sends returned `{"started":null,"status":null,"turn":0}`. The final read showed the PTY echo interleaved with the `stdin` lines printed by the program:

```text
foreman 0.1.0 started
stdin ready
single
stdin "single\n"
multi one
multi twostdin "multi one\n"

stdin "multi two\n"
rapid-one
stdin "rapid-one\n"
rapid-two
stdin "rapid-two\n"
```

Conclusion: Single-line sends arrived one line each and in order. The multiline send arrived as two lines. Keep each message to one line to get clean lines. Otherwise, use polling.

In the slice 8 release check, a plain child process received a notice sent with `hc send --json`, and its parent received the child result the same way. The response records the turn and status when Herdr typed the text. It does not say the worker processed it, and `hc send` takes no idempotency key. Foreman saves a notice ID before sending and uses that same ID to mark a retry as a reminder, not a new answer.

## `hc events` child and ticket filters

`t31v` was a direct child with the target ticket label. The stdin probe terminal `t31w` was a direct child relabelled as a different ticket. `t31y` had the target label but was a grandchild.

```bash
hc events --help
hc run --bg --no-notify --label ticket=fm-0v5.1 --label scratch=1 --cwd "$PWD/_build/prod/rel/foreman" env ERL_FLAGS='+S 4:4' RELEASE_DISTRIBUTION=none bin/foreman start
hc read t31v --lines 5
hc run --bg --no-notify --label ticket=fm-0v5.1 --label scratch=1 --parent t31v sleep 120
hc label t31w ticket=fm-0v5.1-control
for filter in children ticket combined; do
  case $filter in
    children) args=(--children-of t31s);;
    ticket) args=(--label ticket=fm-0v5.1);;
    combined) args=(--children-of t31s --label ticket=fm-0v5.1);;
  esac
  printf '%s\n' "$filter"
  timeout 2s hc events --json "${args[@]}" | jq -c 'select(has("terminals")) | [.terminals[] | {address,parent,ticket:.labels.ticket}] | sort_by(.address)'
done
```

The release printed `foreman 0.1.0 started`. These are the projected initial snapshots. The timeouts end the streams after the snapshot.

```text
children
[{"address":"t31v","parent":"t31s","ticket":"fm-0v5.1"},{"address":"t31w","parent":"t31s","ticket":"fm-0v5.1-control"}]
ticket
[{"address":"t31s","parent":"t31k","ticket":"fm-0v5.1"},{"address":"t31v","parent":"t31s","ticket":"fm-0v5.1"},{"address":"t31y","parent":"t31v","ticket":"fm-0v5.1"}]
combined
[{"address":"t31v","parent":"t31s","ticket":"fm-0v5.1"}]
```

With the combined filter, read the snapshot before changing all three terminals. Project later events to their type, terminal address, and probe labels:

```bash
coproc EVENTS { timeout 5s hc events --json --children-of t31s --label ticket=fm-0v5.1; }
fd=${EVENTS[0]}
IFS= read -r -u "$fd" snapshot
hc label t31w probe=wrong-ticket-final >/dev/null
hc label t31y probe=wrong-parent-final >/dev/null
hc label t31v probe=match-final >/dev/null
while IFS= read -r -u "$fd" event; do
  jq -c '.params | {type, terminal, ticket:.data.labels.ticket, probe:.data.labels.probe}' <<< "$event"
done
```

Only the matching child produced an event:

```json
{"type":"labels","terminal":"t31v","ticket":"fm-0v5.1","probe":"match-final"}
```

After removing the first three terminals, check for a filter that matches any ticket value:

```bash
hc run --bg --no-notify --label ticket=fm-0v5.1 --label scratch=1 sleep 60
for value in 'ticket=fm-0v5.1' 'ticket=' 'ticket=*' 'ticket'; do
  printf '%s\n' "$value"
  timeout 2s hc events --json --children-of t31s --label "$value" | jq -c 'select(has("terminals")) | [.terminals[] | {address,parent,ticket:.labels.ticket}] | sort_by(.address)'
done
```

```text
ticket=fm-0v5.1
[{"address":"t320","parent":"t31s","ticket":"fm-0v5.1"}]
ticket=
[]
ticket=*
[]
ticket
{"error":{"hint":"see `hc --help`","kind":"usage","message":"invalid value 'ticket' for '--label <K=V>': expected key=value, got \"ticket\""}}
```

Conclusion: `--children-of <runner>` selects direct children, and `--label ticket=<id>` narrows the snapshot and live events to one exact ticket. For a stream across tickets, use the child filter and check for a `ticket` label in the runner.

## Launch and recovery by label

`hc run --json --bg --no-parent --name <name> --cwd <path> --label scratch=1 -- <program> <args>` returned a JSON object with `address`, `state: "live"`, `name` and `cwd`. Arguments containing spaces and semicolons arrived unchanged. A missing executable returned `spawn_failed` and no terminal address.

Names are at most 32 characters (`hc run --help`). In the slice 8 release check, `--parent <root>` and the root's `herdr.space` label put the child beside the root, and `hc ls --json` reported the expected parent address.

`hc ls --json --label foreman.launch=<token>` returned matching live terminals with their names and launch directories, but without their labels. Do not use `--all` here: it also returned finished terminals that did not match the label. `hc kill --json <address>` returned `state: "finished"` and `reason: "killed"`.

`hc get --json <address>` on scratch terminal `t10dd` exited 0 and reported `address: "t10dd", state: "live"`. After `hc kill --json t10dd`, the same lookup returned the same address with `state: "finished", reason: "killed"`. After `hc rm t10dd`, it exited 3 with JSON `error.kind: "not_found"`. Foreman checks the recorded address directly; an omitted listing entry or any other error cannot establish that a terminal ended.

On `hc 0.1.23`, `hc kill --json` on scratch parent `t10jm` also killed its scratch child `t10jn`, even though only the parent address was passed. `hc ls --json` gives live child addresses and their `parent`; `hc get --json` exposes `die_with_parent` (`false` on a scratch child launched with `--outlive-parent`). `hc kill` has no option to skip dependent children.

On `hc 0.1.23`, a scratch program emitting `printf '\033]7501;state=done:app=fm-standin\007'` and staying open appeared as `state: "live"`, `status.state: "done"`, with a numeric `turn` and `status_ms` in `hc get --json`. `hc send --if idle` refused with `status_mismatch` (done is not idle). Both `hc send --help` and `hc schema` allow only `idle` and `working` as send conditions. Foreman rechecks `done`, `turn`, and `status_ms` before a non-forced reminder, but Herdr can start another turn between that check and delivery.

`PATH=/scratch/bin:$PATH hc run -- /bin/sh -c 'printf "%s\n" "$PATH"'` printed the daemon's `PATH`, without `/scratch/bin`. `hc run --help` lists no environment override. Run prompts use the release's absolute `bin/foreman` path so the worker does not call another `foreman` on the daemon's `PATH`.
