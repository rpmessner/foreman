# Round 20 build report

Implementation head: `a6bf184a610da893420b182b4c1a6a45075926d0` (`feat/fm-2hj-r20-default-branch`). The report is a separate commit.

## Default branch

`lib/foreman/connect/runner.ex` asks `git ls-remote --symref origin HEAD` at start. That reads the remote's current default rather than a possibly stale local `origin/HEAD`. If the reply does not supply one valid branch, Foreman says `Could not determine origin's default branch.` and does not fetch. `lib/foreman/runs.ex` validates and saves `workspace.base_branch`. Only older snapshots without that key use `main`.

`lib/foreman/connect/{pull_request,records,records_checkout,closeout,run_jobs}.ex` use the saved branch for work PR validation, records fetch and PR creation, fast-forward, and install. The root prompt names the saved branch. `.agents/closeout.toml`'s `target` still means what it did before. The README now describes the saved base. Docket messages and `priv/docket_connect/` did not change.

## Ticket IDs and refusals

`runner.ex` uses `feat/<exact-ticket-id>-<nonce>`. For example, `sk-04s.22` keeps the dot and `docket-uba.14` keeps both digits. Foreman accepts Docket's ID grammar and rejects IDs that cannot fit in the Git ref component. The worktree folder and Herdr name keep the first 15 characters of the ID, including dots, plus the same 16-hex nonce. That keeps the Herdr name within 32 characters without shortening the branch. `Runs.valid_workspace?/1` retains its prior checks. New pending launches also check that the full branch and folder name match the saved ticket and nonce. Legacy pending launches retain their old checks.

`merge_gate.ex` tells the lead, for example: `Docket refused the merge request (out_of_date). Cannot read the run's pull request: WrongPull. If you ask the owner, quote Docket's message.` The live case used the lead's question, not an automatic question. Foreman's own question after a failed close-out correction now includes the original refusal under `Docket refused the finish:`, even if Foreman restarted during the correction.

## Verification

- Red: `nice -n 19 mise exec -- mix test test/foreman/connect_runner_test.exs:109` returned 1 failure. The scratch `master` origin produced `git fetch failed (128). fatal: couldn't find remote ref refs/heads/main` instead of starting the agent.
- Red: the restart test, with only the start fix applied, saw an approval ask for the wrong `main` PR instead of a refusal. The addendum tests showed the rewritten branch IDs, the invalid ID reaching Git, and the refusal text missing from both the lead notice and the automatic owner question.
- Green: the scratch integration suite uses real Git and stand-ins for Docket, GitHub, and Herdr. It starts on `master`, changes origin HEAD to `main`, restarts, rejects the `main` PR, and verifies the `master` work PR, records merge, checkout fast-forward, and install at the records merge commit. It also covers a legacy snapshot, missing or malformed origin HEAD, dotted and long IDs, invalid IDs, and refusal text across restart.
- At the implementation head, `nice -n 19 mise exec -- mix precommit` exited 0 with **274 tests, 0 failures**, and no warnings (seed `636962`). `git diff --check` passed.

No live run or release install was tested. I did not contact live Docket or GitHub, touch the active Foreman or skills run, push, or open a PR. An unrelated finish refusal still leaves the run blocked, as before. This round does not change that routing or repair existing branches.
