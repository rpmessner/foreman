# fm-2hj round 14: end a saved Foreman run

Commit `62a1d0b` on `feat/fm-2hj-r14-end-run`, based on round 13 (`0cebda62`). Not pushed. The real trial files, terminals, branches and PRs were not touched.

## Behavior

- `foreman runs` reads the configured runs folder without creating it, even while `foreman run` holds the lock. It reports unknown status if Herdr cannot confirm it.
- `foreman end-run <run-id> '<reason>'` takes the same lock as `foreman run` and refuses while it is held. Use the listed filename instead of the run ID for an unreadable record. Neither an unknown nor an already finished run changes anything.
- The command stops only known live terminals, including a launch whose uniquely labelled terminal reached Herdr before its address reached the snapshot. It writes a `.json.ended` marker with the reason after Herdr cleanup succeeds. The old snapshot stays on disk; the marker keeps it out of recovery, hello and outbox replay. A repeated start for that run ID is acknowledged as a duplicate without starting it. A Herdr lookup or kill failure leaves the run eligible for a retry; a kill failure can leave some of the selected terminals already ended.
- An unreadable original is preserved with its marker. No terminals or Git artifacts can be identified safely from that record. For readable records the command prints the worktree, branch and any PR URL named in the snapshot without checking GitHub. It does not notify Docket. If Docket still holds the run, end it separately with `docket connect end`.
- Herdr 0.1.23 cascades kills to dependent children. Foreman refuses if its preflight finds a live child outside this run. Herdr has no atomic non-cascading kill: do not attach new children to the run during `end-run`. The check and the kill are separate calls.

## Checks

- Failing-first: `mise exec -- mix test test/foreman/connect_session_test.exs:41` failed because ending was not implemented. `mise exec -- mix test test/foreman/saved_runs_command_test.exs` then showed six failures for the missing list, termination effects/output, lock refusal, unknown/finished refusal, and unreadable record support. The external-child test failed when the command still attempted to end that parent.
- Final gate: `ERL_FLAGS='+S 4:4' nice -n 19 mise exec -- mix precommit`: **218 tests, 0 failures**. This includes the reoffer, no-side-effect refusals, interrupted root launch, Herdr failure and retry, and corrupt/nonregular record checks. `git diff --check` passed.
- Release build: `ERL_FLAGS='+S 4:4' MIX_ENV=prod nice -n 19 mise exec -- mix release foreman --overwrite`. Ran it in scratch Herdr terminal `t10jr` inside `unshare -Urn` (separate abstract lock). `XDG_CONFIG_HOME` pointed to scratch settings which selected `/tmp/foreman-r14.TgU1BW/runs`; a stand-in `docket` on `PATH` handled only `connect`. Nothing used the real Docket connection. The release run and its scratch terminals, repository and files were removed after the check.
- Not tested: the real trial state, a live GitHub PR, an interrupted child launch in real Herdr, or concurrent external child creation during the preflight. The saved PR URL was a fixture; the scratch branch and its uncommitted file were real.

## Release transcript

`$F` below expands to `/home/rpmessner/dev/utils/foreman-worktrees/fm-2hj-r14-end-run/_build/prod/rel/foreman/bin/foreman`. The commands were run inside the isolated Herdr environment described above. Both `foreman run` processes were stopped by PID with TERM after their stand-in recorded hello. The test harness printed the refusal exit codes.

```text
$ "$F" runs
run-scratch | ticket=demo-14 | state=waiting | stage=merge | worktree=present (/tmp/foreman-r14.TgU1BW/tree) | terminals=t10js (live)
bad.json | state=unreadable (invalid_record)
$ "$F" end-run run-scratch 'Scratch trial ended'
The saved run was not marked ended. Herdr terminal t10jt is a child of t10js but is not part of this run.
exit=1
$ hc get --json t10js | jq -c '{address,state}'
{"address":"t10js","state":"live"}
$ hc get --json t10jt | jq -c '{address,state}'
{"address":"t10jt","state":"live"}
```

The fixture ended its own unrelated child `t10jt`, then started the first runner:

```text
$ "$F" run > /tmp/foreman-r14.TgU1BW/runner-first 2>&1 &
$ jq -c . /tmp/foreman-r14.TgU1BW/hello
{"runs":["run-scratch"],"type":"hello","version":2}
$ "$F" end-run run-scratch 'Scratch trial ended'
Stop foreman run before ending a saved run.
exit=1
```

With the first runner stopped:

```text
$ "$F" end-run run-scratch 'Scratch trial ended'
Ended saved run run-scratch.
Left worktree: /tmp/foreman-r14.TgU1BW/tree
Left branch: feat/scratch
Left pull request: https://github.com/scratch/demo/pull/14
Docket was not notified. If Docket still holds run-scratch, end it separately with docket connect end.
$ "$F" end-run bad.json 'Unreadable scratch record'
Ended saved run bad.json.
The saved file was unreadable; no terminals, worktree, branch or pull request could be identified.
Docket was not notified. If Docket still holds the run, end it separately with docket connect end.
$ "$F" runs
run-scratch | ticket=demo-14 | state=ended | stage=merge | worktree=present (/tmp/foreman-r14.TgU1BW/tree) | terminals=t10js (ended or missing)
bad.json | state=ended (unreadable) (invalid_record)
$ "$F" end-run run-scratch 'Scratch trial ended'
Saved run run-scratch is already finished.
exit=1
$ "$F" end-run unknown 'Scratch trial ended'
No saved run named unknown.
exit=1
$ hc get --json t10js | jq -c '{address,state}'
{"address":"t10js","state":"finished"}
$ hc get --json t10jv | jq -c '{address,state}'
{"address":"t10jv","state":"live"}
$ git -C /tmp/foreman-r14.TgU1BW/tree status --short --branch
## feat/scratch
?? uncommitted
$ "$F" run > /tmp/foreman-r14.TgU1BW/runner-second 2>&1 &
$ jq -c . /tmp/foreman-r14.TgU1BW/hello
{"runs":[],"type":"hello","version":2}
```

After merge, use the updated release to run `foreman runs`. With `foreman run` stopped, try `foreman end-run run-d1bb0f96 'Second trial stopped by hand'`. Expect the saved run to show as ended and its worktree, branch and named PR to be left alone. Check the other trial run ID from the list before ending it.
