# fm-2hj round 20, addendum: branch names keep the ticket id

Owner instruction 6cd67d1fb2d6 (2026-12-30). Same round, same worktree and branch as `brief-r20.md`. Everything in that brief still applies.

## The failure

Live, 19:49:04 and 19:50:05 EST, ticket `sk-04s.22` in skills:

```
sk-04s.22: Merge approval asked for https://github.com/rpmessner/skills/pull/439.
sk-04s.22: Docket refused a message: Cannot read the run's pull request: WrongPull.
```

Cause: `lib/foreman/connect/runner.ex` (about line 22 to 26) builds the branch slug by replacing every character outside `a-z 0-9 -` with a dash and cutting it to 12 characters. `sk-04s.22` becomes branch `feat/sk-04s-22-<run>`.

Docket reads the ticket from the branch (`~/dev/utils/docket/crates/docket-core/src/pull/recorded.rs`, `branch_ticket_id`, about line 158): the branch is `<kind>/<prefix>-<code>-<slug>`, and `<code>` is the text up to the next dash. From `feat/sk-04s-22-<run>` it reads `sk-04s`, which is not the run's ticket, so it refuses the pull request. Every child ticket (an id with a dot) fails this way, in every project.

## What to build

1. The branch keeps the ticket id exactly: `feat/sk-04s.22-<run>`. Test first, on a dotted ticket id.
2. Check the 12-character cut as well. An id longer than 12 characters, such as `docket-uba.14` (13), is truncated today and docket would read the wrong ticket for the same reason. The whole id must survive. Add a test with a long dotted id.
3. If a ticket id cannot be put in a branch name safely, fail the start with a plain message rather than changing it. Look at what docket accepts as a ticket id and what git accepts in a ref; do not weaken any existing check on the workspace record (`Foreman.Runs.valid_workspace?/1`) without saying so in the report.
4. The worktree folder name is built from the same slug. Decide whether it should keep the dot as well, and say which you chose; a dot in a folder name is fine.
5. Keep the message docket sends with a refusal. Today foreman's screen shows it ("Cannot read the run's pull request: WrongPull.") but the notice to the lead agent and the owner question lose it, which is why the owner was asked to diagnose this. Show docket's refusal message in the notice to the lead agent and in any owner question foreman files because of that refusal. Test both.

## Do not

Do not touch the live `sk-04s.22` run, its terminals (`t10m3`, `t10m4`), its worktree in `skills-worktrees`, or its open question. It stays as it is.

## Report

Add these to `builds/fm-2hj/report-r20.md`: the branch and folder name rules you chose, the tests, and what a refusal now looks like to the lead agent and the owner.
