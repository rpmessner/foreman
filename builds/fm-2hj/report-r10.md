# fm-2hj slice 10: run Foreman in the foreground

Commit `f34d6c5` on `feat/fm-2hj-run-command`. No push, ticket change, installation, or real `docket connect`.

`foreman run` loads the factory, checks for `docket`, `hc`, `git`, and `gh`, opens the agent socket, and connects to Docket. A Linux Unix-socket lock enforces one runner even with different run folders. A second start printed `Foreman is already running.` and exited 1. `check`, `stage`, `ask`, and `done` keep their own entry points. The launch prompt gives the absolute launcher path for all three agent commands. `hc run` 0.1.23 uses the daemon's `PATH`, not its caller's, and has no environment flag. Its `PATH` on this machine still finds the old ticket tool. Leave that binary alone.

## What I checked

`ERL_FLAGS='+S 4:4' nice -n 19 mix precommit`: **183 tests, 0 failures**. The settings default test first failed at the expected assertion. The command tests use real Git, a stand-in Docket and Herdr commands, and the actual agent socket. They cover default and overridden settings, the same bad-factory output as `check`, missing programs, refusal of a second instance with another state folder, offer and start, all three agent commands, restart with the same run, and stop from Docket.

The built release used real Git and Herdr and a local stand-in Docket. `check` also printed `Factory is valid.` against the shared factory. Here is the foreground output from the release smoke:

```text
20:05:16 Connecting to docket.
20:05:16 Connected to docket.
20:05:16 scratch-r10: Run offered.
20:05:16 scratch-r10: Agent started in t10d5.
20:05:19 scratch-r10: Question sent.
20:05:19 scratch-r10: Answer received.
```

The agent used the release's `done` and got `Done requires a factory exit.` It used `ask` and received the answer in its Herdr terminal. Ctrl-C ended the runner with signal 2. The agent stayed live with no parent, and `stage handoff` succeeded from that same terminal after restart. A second shutdown via SIGTERM exited 0 and again left the terminal live. The last restart survived a deliberate connection drop, then handled the stand-in's stop:

```text
20:05:33 Connecting to docket.
20:05:33 Connected to docket.
20:05:33 Not connected to docket; trying again.
20:05:34 Connected to docket.
20:05:34 scratch-r10: Run finished (stopped).
```

The wire recorded `finish` with outcome `stopped`. The saved run was `finished` at `handoff`, with `terminals: []`. The scratch terminal ended only when Docket told the run to stop. I removed all scratch terminals, checkouts, and run stores. The repeat fixtures and captured lines remain under `/var/tmp/foreman-r10-assets.cXfbpm`. One restart redelivered the owner answer with the same notice ID and the reminder prefix, as expected when shutdown races notice delivery.

## Repeat the scratch check

From this worktree, with no other `foreman run` active:

```bash
ERL_FLAGS='+S 4:4' MIX_ENV=prod nice -n 19 mix release foreman --overwrite
assets=/var/tmp/foreman-r10-assets.cXfbpm
exe="$PWD/_build/prod/rel/foreman/bin/foreman"
p=$(mktemp -d /var/tmp/foreman-r10-run.XXXXXX)
git -C "$p" init -qb main origin
git -C "$p/origin" -c user.name=Scratch -c user.email=scratch@example.invalid commit -q --allow-empty -m Base
git -C "$p" clone -q origin checkout
mkdir -p "$p/conf/foreman-run"
jq -n --arg factory "$assets/factory" '{factory:$factory}' > "$p/conf/foreman-run/settings.json"
jq -n --arg path "$p/checkout" --arg pin "$(git -C "$p/checkout" rev-parse HEAD)" \
  '{type:"start",id:"scratch-start",run:"scratch-run",ticket:"scratch-r10",title:"Release check",body:"Test the release, not production.",project:"scratch",checkout:$path,base_commit:$pin}' > "$p/offer.json"
r=$(bash "$assets/launch.sh" "$p" "$exe" | jq -er .address)
hc wait "$r" --output 'Agent started in' --timeout 10
a=$(hc ls --json --label scratch=1 --label ticket=scratch-r10 | jq -er '.terminals[0].address')
grep -F "$exe" "$p/prompt.txt"
hc read "$r" --lines 10
hc send "$a" DONE
hc wait "$a" --output 'Done requires a factory exit.' --timeout 10
hc send "$a" ASK
hc wait "$a" --output 'AGENT RECEIVED:' --timeout 10
hc read "$a" --lines 12
hc keys "$r" ctrl+c
hc wait "$r" --timeout 10
hc get "$a" --json | jq -e '.state == "live" and .parent == null'
hc rm "$r"
r=$(bash "$assets/launch.sh" "$p" "$exe" | jq -er .address)
hc wait "$r" --output 'Connected to docket.' --timeout 10
hc send "$a" STAGE
hc wait "$a" --output 'Stage handoff set.' --timeout 10
hc read "$a" --lines 12
kill -TERM "$(< "$p/foreman.pid")"
hc wait "$r" --timeout 10
hc get "$a" --json | jq -e '.state == "live"'
hc rm "$r"
r=$(bash "$assets/launch.sh" "$p" "$exe" | jq -er .address)
hc wait "$r" --output 'Connected to docket.' --timeout 10
touch "$p/drop"
hc wait "$r" --output 'Not connected to docket;' --timeout 10
touch "$p/stop"
hc wait "$r" --output 'Run finished (stopped).' --timeout 10
hc read "$r" --lines 12
hc get "$a" --json | jq -e '.state == "finished"'
jq '{status,stage,outcome:.last_outcome.outcome,terminals:.workspace.terminals}' "$p"/state/foreman-run/runs/*.json
kill -TERM "$(< "$p/foreman.pid")"
hc wait "$r" --timeout 10
hc rm "$a"
hc rm "$r"
/usr/bin/rm -rf -- "$p" "/tmp/foreman-agent-$(id -u)-r10-${p##*.}"
```

The launcher sets `PATH` with the stand-in `docket` first, labels the worker `scratch=1`, and unsets the runner's `HC_TERMINAL_ID`. The answer reached the worker even without that variable in the runner. If `hc wait --output` times out after the text has already appeared, use `hc read` to confirm the line before continuing.

## Switch on the real runner

After the slice lands, with Herdr running and GitHub and worker authentication ready, run:

```bash
cd "$HOME/dev/utils/foreman"
mix deps.get
MIX_ENV=prod mix release foreman --overwrite
exe="$PWD/_build/prod/rel/foreman/bin/foreman"
"$exe" check "$HOME/dev/utils/skills/factory"
"$exe" run
```

Use the normal `PATH` with the real programs, not the scratch launcher. Expect `Connecting to docket.` and then `Connected to docket.` Any approved ticket across the machine's Docket projects can be offered. Ctrl-C stops only Foreman. Run the last command again with the same settings to resume. No settings file is needed; overrides live in `~/.config/foreman-run/settings.json`, and runs default to `~/.local/state/foreman-run/runs`. The README gives the XDG overrides. The old ticket tool and `~/.config/foreman` are untouched.

## What still needs an owner decision

- OFS 0.2.0 `harness` defines `type`, `model`, `reasoningLevel`, and `auth`. Auth may name a managed secret or use the ambient environment. There is no core harness field for arbitrary argv, an environment map, or a permission mode. `mcpServers` has `args` and `env` for stdio MCP servers, not for the worker command. Workers may also declare `runner`, `secrets`, `hooks`, and `networkPolicy`; these are not harness flags. The spec requires runtimes to reject a run if they cannot enforce its declared hooks. Schema validation alone does not establish that support.
- Foreman passes the selected Pi or Claude command, model, and prompt today. It does not map `reasoningLevel`, `auth`, MCP settings, or worker permission declarations to CLI flags or environment. It does not enforce OFS hooks or other sandbox settings. Workers use their tools' existing machine configuration. The shared factory's Claude foreman defaults to Sonnet, and the no-harness fallback is Pi on Sol; the reviewer explicitly selects a different model and its `reasoningLevel` is not passed through.
- Before leaving it unattended, decide how workers should handle permission or auth prompts, detect dead agent terminals, and bound stalled `git`, `gh`, and `hc` calls. Worktrees are kept after a merge, the Git base is `main`, and no service or autostart is installed. This slice did not run a real model, ticket, or merge.

Self-review: the legacy config directory and executable stay separate, the session does not read offers until the agent socket is available, and no wire or saved run format changed. The release smoke checked the two main startup risks: a second writer being admitted and a lost runner taking the root worker with it. Neither occurred.
