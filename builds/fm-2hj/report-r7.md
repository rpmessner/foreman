# fm-2hj slice 7 — start and stop through Herdr

Commit `9d52df8` on `feat/fm-2hj-start-agent`. No push, merge, ticket changes, or production activation.

## What changed

- `Foreman.Connect.Session` accepts offers when passed `runner: []`. The default session still declines offers. Git and Herdr run outside the session process. The runner saves launch intent before creating the tree, checks that the run is still offered before calling `hc run`, and saves the workspace and first progress in one snapshot.
- Fetch `origin/main` in the offered checkout and pin its fetched commit. Use `<checkout>-worktrees/<ticket-slug>-<random suffix>` and `feat/<ticket-slug>-<random suffix>`. Use that same unique name for the Herdr terminal and `herdr.space` label. Set `ticket=<ticket>` and `foreman.launch=<name>`; the terminal has no parent so restarting Foreman does not end a working agent.
- Start the root blueprint worker. A direct entry is the first reported stage; a conditional entry or a factory without a blueprint starts at the reserved `start` path. Without a blueprint, use a worker named `foreman` or the sole worker. The prompt includes the worker text, blueprint, ticket title/body, workspace and command usage. It uses no coordinator brief. An explicit `pi` or `claude-code`/`claude` harness wins. The `:agent_command` fallback is `pi --model openai-codex/gpt-6.2-sol`; Claude without a model uses Sonnet.
- An interrupted, unrecorded start rolls back instead of launching again. Recovery looks up only the saved launch label, exact name and cwd when the address wasn't yet saved. Stop and finish end the recorded terminals and keep an already-recorded worktree and branch. A permanent refusal of the first progress also ends the agent. A failed cleanup stays pending and retries; Foreman does not report a clean stop while it still has a terminal to end.

## Verification

- `ERL_FLAGS='+S 4:4' nice -n 19 mix precommit`: **139 tests, 0 failures**. The first test failed before implementation because the offer was declined instead of launching. The Git/Herdr doubles cover checkout and pin failures, partial worktree creation, missing `hc` and agent, Herdr errors with or without a terminal, malformed launch output, stop during Git or Herdr, stop from a frame or hello, agent `done`, first-progress refusal, a restart mid-start and after start, and duplicate offers.
- Built `_build/prod/rel/foreman` and ran it inside Herdr against a local JSONL stand-in. With `hc run` and Git real, the release produced the following (irrelevant fields omitted):

  ```text
  FOREMAN {"id":"scratch-start","type":"ack"}
  FOREMAN {"id":"foreman-1","type":"progress","stage":["spec"],"note":"Agent started."}
  SCRATCH AGENT READY t10bs /var/tmp/foreman-r7.pkV1la/checkout-worktrees/scratch-r7-a98876833ad37908
  snapshot: working, terminals=["t10bs"], branch=feat/scratch-r7-a98876833ad37908, pin=30c9ff93548d2d8014e5f13d33fe285cd5ad35b2
  FOREMAN {"id":"scratch-stop","type":"ack"}
  FOREMAN {"id":"foreman-2","type":"finish","outcome":"stopped","summary":"Run stopped."}
  hc get t10bs: {"state":"finished","reason":"killed"}
  snapshot: finished, terminals=[]
  ```

  A deliberately missing worker binary returned `spawn_failed`, followed by `finish: failed`. The failed launch left no branch, worktree, or live terminal. The successful stopped worktree remained.

  For crash recovery, the command double paused **after** real Herdr returned `t10bx` as live and **before** the workspace write. I killed the release. The saved run was `offered` with `terminal_requested: true` and no workspace. The next release greeted with `runs: ["scratch-run"]`, killed `t10bx`, removed its branch and tree, and sent `finish: failed` (`Foreman could not complete the interrupted start.`). There was no new live terminal. All scratch terminals were removed after checking them.

## Repeat the release check

Run in the branch worktree. The stand-ins are in `/var/tmp/foreman-r7.pkV1la/`, not in git. Clone its scratch bare repo to start with the same initial commit and a fresh run store.

```bash
ERL_FLAGS='+S 4:4' MIX_ENV=prod nice -n 19 mix release foreman --overwrite
src=/var/tmp/foreman-r7.pkV1la
p=$(mktemp -d /var/tmp/foreman-r7-repeat.XXXXXX)
cp "$src"/{peer.py,worker.py,smoke.exs} "$p/"
git clone "$src/origin.git" "$p/checkout"
mkfifo "$p/stop.fifo"
hc run --json --bg --no-notify --label scratch=1 \
  --cwd "$PWD/_build/prod/rel/foreman" -- env ERL_FLAGS='+S 4:4' \
  RELEASE_DISTRIBUTION=none FM_SCRATCH="$p" \
  FM_FACTORY="$PWD/test/fixtures/ofs/gated" FM_MODE=success \
  bin/foreman eval 'Code.eval_file(Path.join(System.fetch_env!("FM_SCRATCH"), "smoke.exs"))'
```

Save the returned address as `release`. Read it with `hc read "$release" --lines 20` until you see `WAITING FOR STOP`. Find the agent address with `hc ls --json --label scratch=1 --label ticket=scratch-r7`, assign it to `agent`, and run `hc read "$agent" --lines 20` and `jq '{status,stage,workspace}' "$p"/runs-success/*.json`. Then run `printf 'stop\n' > "$p/stop.fifo"`. Read the release again for `finish: stopped` and `SMOKE COMPLETE`; `hc get "$agent"` should show `finished`. End the scratch release with `hc kill "$release"`, then `hc rm "$release"` and `hc rm "$agent"`.

To repeat the additional probes, use the same launch command with `FM_MODE=failure` (expect `finish: failed` and `SMOKE COMPLETE`), or `FM_MODE=crash` (kill that release after `HALTED BEFORE WORKSPACE WRITE`, then start it with `FM_MODE=recover` against the same scratch folder; expect `RECOVERY COMPLETE`). Compare `git -C "$p/checkout" worktree list` and `git -C "$p/checkout" for-each-ref refs/heads` before and after. Stop and remove only your scratch terminals.

## Not tested or not in this slice

No model was called in the release check; its worker was a plain scratch program in a real Herdr terminal. No real `docket connect`, real ticket, child run, answer delivery, merge, or activation command. The tests do not simulate a host power loss or a Git process killed at every instruction mid-write. For interruption of the session on the same VM, recovery waits for its old command job. For release interruption, the release probe covers the boundary after Herdr returns and before workspace persistence, not a kill at every point inside an external command.
