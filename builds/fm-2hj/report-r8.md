# fm-2hj slice 8: child workers and owner answers

Commit `18bc704` on `feat/fm-2hj-child-runs`. No push, ticket changes, or production activation.

## Choices

- An entry owned by another worker starts a child, including the initial entry. The child uses its configured harness, the same worktree and branch, and a separate Herdr terminal parented to the caller. Docket sees one run and one stage path at a time. The launch prompt includes the ticket, blueprint, scope and worker instructions; it still warns that merge approval is not wired up.
- Only the top worker can act. It chooses routes inside its scope, and a route may not jump through a foreign worker to a descendant. A child can use `foreman done` at a local exit (immediately for a leaf). This saves its summary, ends its terminal, and hands the result to its parent. It does not check GitHub or finish the Docket run. The parent then chooses the completed stage's outgoing route; `done` does not take that route automatically.
- Foreman saves the child launch token before `hc run`. On restart it adopts the one live terminal matching token, name and cwd, or fails the run rather than starting again. Stop and finish drain children and parents; this preserves the recorded worktree. Foreman saves a result before ending its child and keeps the result pending until the parent is told.
- Foreman records which terminal asked and saves the answer notice before acknowledging Docket. The notice includes the outcome and any selected option or owner text. Merge answers stay off the agent path. `hc send` has no idempotency key or durable consumption receipt. A restart before sending emits the original notice once. If Foreman crashes after trying the send but before recording success, it may type a reminder with the same ID. The message and agent prompt both say to act only once per ID. This is not a guarantee of exactly one PTY write.

## Verified

`ERL_FLAGS='+S 4:4' nice -n 19 mix precommit`: **149 tests, 0 failures**. The entry-stage test first failed on main because no second `hc run` arrived. Tests now cover initial and explicit foreign entries, a grandchild, parent bypass and out-of-scope refusals, child finish refusal and local exit, failed start, stop during launch, stop and finish with live children, restart with or without a recoverable child, result recovery during kill and send, question and picture delivery, Docket replay, and restart both before and during an answer send. Both lifecycle diagrams and their transition matrices are checked against the DSL.

The rebuilt release ran in scratch Herdr `t10c8`. Real Git and `hc`, plain Python workers, local JSONL stand-in for Docket:

```text
READY root t10c9 /var/tmp/foreman-r8-repeat.glcggR/checkout-worktrees/scratch-r8-6b65a2a7660b0e7d
READY child t10cb /var/tmp/foreman-r8-repeat.glcggR/checkout-worktrees/scratch-r8-6b65a2a7660b0e7d
CHILD RECEIVED Foreman notice "answer/muzL0yvLFimviEh4u9tS-Q" (act only once per notice ID): Owner question outcome: answered; text: "Keep the child result."
ROOT RECEIVED Foreman notice "child/foreman-3" (act only once per notice ID): Child spec finished: "Scratch child checked the answer."
hc get t10cb: {"state":"finished","reason":"killed","parent":"t10c9"}
wire: progress ["spec"] → ask question → ack scratch-answer → progress ["handoff"] → finish stopped
final snapshot: {"status":"finished","stage":["handoff"],"terminals":[]}
```

No child finish went over the wire. Both agents and the release scratch terminal were removed. The wire and snapshot remain at `/var/tmp/foreman-r8-repeat.glcggR/`.

## Repeat the release check

From the branch worktree, build the release and use a fresh scratch repo and run store. The test programs are outside git.

```bash
ERL_FLAGS='+S 4:4' MIX_ENV=prod nice -n 19 mix release foreman --overwrite
src=/var/tmp/foreman-r8.axHHYl
p=$(mktemp -d /var/tmp/foreman-r8-repeat.XXXXXX)
cp "$src"/{peer.py,worker.py,smoke.exs} "$p/"
git clone /var/tmp/foreman-r7.pkV1la/origin.git "$p/checkout"
hc run --json --bg --no-notify --label scratch=1 \
  --cwd "$PWD/_build/prod/rel/foreman" -- env ERL_FLAGS='+S 4:4' \
  RELEASE_DISTRIBUTION=none FOREMAN_AGENT_NAMESPACE="r8-${p##*.}" FM_SCRATCH="$p" \
  FM_FACTORY="$PWD/test/fixtures/ofs/gated" bin/foreman eval \
  'Code.eval_file(Path.join(System.fetch_env!("FM_SCRATCH"), "smoke.exs"))'
```

Save the returned address as `release`. Use `hc ls --json --label scratch=1 --label ticket=scratch-r8` to find `root` (no parent) and `child` (parent is `root`). Once `hc read "$child" --lines 8` shows `READY child`, run:

```bash
hc send "$child" ASK
hc wait "$child" --output 'CHILD RECEIVED' --timeout 10
hc read "$child" --lines 8
hc send "$child" RETURN
hc wait "$root" --output 'ROOT RECEIVED' --timeout 10
hc read "$root" --lines 8
hc get "$child" --json | jq '{state,reason,parent}'
hc send "$root" HANDOFF
hc wait "$root" --timeout 10
jq -c '{type,id,kind,outcome,stage,summary}' "$p/wire.jsonl"
jq '{status,stage,terminals:.workspace.terminals}' "$p"/runs/*.json
```

The root exits just before Foreman saves `finish: stopped`. If the snapshot still says `stopping`, repeat the two `jq` checks. After `finished` and `terminals: []`, clean up with `hc kill "$release"` and `hc rm "$child"`, `hc rm "$root"`, `hc rm "$release"`.

## Not verified

No real Docket, real ticket, model, merge or activation command. The restart tests kill or restart the session with command doubles; the release smoke did not cut power or interrupt the Herdr daemon inside a spawn or paste. Duplicate physical writes at the ambiguous send boundary remain possible, as noted above.
