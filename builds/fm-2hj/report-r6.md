# fm-2hj, slice 6: agent commands

Commit `bbda102` on `feat/fm-2hj-agent-commands`. The worktree is clean; nothing was pushed or merged. This slice leaves fm-2hj open.

## Choices

- The release sends only `stage`, `ask question`, `ask pictures`, and `done` requests over a Unix socket. There is no TCP listener or BEAM distribution requirement. `Foreman.Agent.Local` needs an existing session. Neither `foreman start` nor any of the new commands starts one. It checks the socket directory owner and mode `0700`. A per-instance socket name lets clients ignore stale sockets after a crash. The optional `FOREMAN_AGENT_NAMESPACE` separates scratch instances.
- Commands take the exact `$HC_TERMINAL_ID`. `Session.record_workspace/3` replaces the recorded terminal list alongside the absolute worktree, branch name, and pinned base commit. It refuses overlapping ownership among live runs. The session checks the same workspace again before it sends a request. Older run files still open without workspace data, but those runs have no terminal binding. There is no Herdr parent lookup.
- Use `stage parent/child`, `ask question "Prompt"`, `ask pictures <content.json>`, or `done "Summary"`. Questions also accept `--title`, repeatable `--option`, `--recommendation`, and repeatable `--evidence`. The question title defaults to `Question`. Pictures take the board's JSON content object, not a Docket frame. Foreman assigns the ask and frame IDs. Success means the session saved and wrote the request, not that Docket acknowledged it or that the owner answered.
- `done` checks the recorded local branch with `git merge-base --is-ancestor <branch-tip> <pinned-base>` and queries open pull requests by head branch with `gh pr list` in the recorded worktree. It relies on that worktree's GitHub repo selection and refuses if either check cannot run. The pinned comparison is conservative: commits absent from the starting base still block `done` even if they were separately merged later. The `merged` outcome remains foreman's job.

## Verified

`ERL_FLAGS='+S 4:4' nice -n 19 mix precommit` passed with 120 tests and no failures. `git diff origin/main...HEAD --check` passed. Test-first probes failed on the unmapped workspace and on the missing stage, question, pictures, and done handlers, then passed on the same assertions. The tests use the CLI entry point, the Unix socket, and a supervised session with a transport double. They check permitted commands and their outgoing frames, both blocked `done` conditions, forbidden merge and finish forms, allowed stage names, unknown terminals, no foreman, and socket directory permissions. The session restart test reopens the same store and finds both saved terminals.

The release ran the commands from scratch Herdr terminal `t10b6` against the release session in `t10b7`. The real Git and GitHub checks ran in a scratch worktree with a clean branch and no open pull request. The Docket stand-in recorded both asks and the `finish` with outcome `done`. The release's `check` returned `Factory is valid.` without foreman running.

```text
Command                          Output                                                      Exit
stage review                     Stage review is not allowed next. You can enter these stages next: spec.   1
stage spec                       Stage spec set.                                             0
ask question                     You will be told when your question is answered.             0
ask pictures                     You will be told when your pictures are reviewed.            0
stage handoff                    Stage handoff set.                                          0
done                             Run finished.                                               0
stage spec (unrecorded terminal) This terminal does not belong to a run.                      1
stage spec (no foreman)           Foreman is not running.                                      1
```

The open-PR and unmerged-commit refusals used the test double. No live Docket session, real ticket, agent launch, answer delivery to an agent, or merge was tested. The scratch GitHub check read `rpmessner/foreman`; it did not publish anything.

## Repeat the release check

Run from the worktree. The stand-in source, scratch Git worktree, pictures input, and captured output are in `/var/tmp/fm-r6.wCAdf1`. Nothing in that folder is part of the branch. `gh` needs read access to `rpmessner/foreman` for the final check.

```bash
ERL_FLAGS='+S 4:4' MIX_ENV=prod nice -n 19 mix release foreman --overwrite
d=/var/tmp/fm-r6.wCAdf1
b="$PWD/_build/prod/rel/foreman/bin/foreman"
n="r6-$$"
export ERL_FLAGS='+S 2:2' RELEASE_DISTRIBUTION=none
FOREMAN_AGENT_NAMESPACE="$n" "$b" check test/fixtures/ofs/gated
FOREMAN_AGENT_NAMESPACE="$n" "$b" stage spec  # exit 1
agent=$(hc run --bg --no-notify --label scratch=1 --cwd "$PWD" env \
  SMOKE_DIR="$d" SMOKE_BIN="$b" FOREMAN_AGENT_NAMESPACE="$n" \
  ERL_FLAGS='+S 2:2' RELEASE_DISTRIBUTION=none \
  bash --noprofile --norc -i | jq -er .address)
server=$(hc run --bg --no-notify --label scratch=1 --cwd "$PWD" env \
  SMOKE_DIR="$d" SMOKE_BIN="$b" FOREMAN_AGENT_NAMESPACE="$n" \
  SMOKE_FACTORY="$PWD/test/fixtures/ofs/gated" SMOKE_AGENT_TERM="$agent" \
  SMOKE_BASE="$(git -C "$d/repo" rev-parse HEAD)" \
  SMOKE_BRANCH="$(git -C "$d/repo" branch --show-current)" \
  ERL_FLAGS='+S 2:2' RELEASE_DISTRIBUTION=none \
  "$b" eval 'Code.require_file(Path.join(System.fetch_env!("SMOKE_DIR"), "server.exs"))' \
  | jq -er .address)
hc read "$server" --lines 10  # wait for the 'smoke ready for' line before continuing
FOREMAN_AGENT_NAMESPACE="$n" "$b" stage spec  # exit 1 from your unrecorded terminal
hc send "$agent" 'f() { "$SMOKE_BIN" "$@"; printf "exit %s\n" "$?"; }; f stage review; f stage spec; f ask question "Which source?" --title Sources --option A --option B --recommendation A'
jq -ces 'any(.[]; .type == "ack" and (.id | startswith("d-foreman-")))' "$d/frames-$n.jsonl"
# Wait for true before sending the next ask.
hc send "$agent" 'f ask pictures "$SMOKE_DIR/pictures.json"'
jq -ces '[.[] | select(.type == "ack" and (.id | startswith("d-foreman-")))] | length == 2' "$d/frames-$n.jsonl"
# Wait for true before proceeding to handoff.
hc send "$agent" 'f stage handoff; f done "Smoke checked."'
hc read "$agent" --lines 30  # read again if the last command is still running
jq -c 'select(.type == "finish")' "$d/frames-$n.jsonl"
hc send "$server" exit
hc send "$agent" exit
```
