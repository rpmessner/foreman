# Foreman

Foreman runs an Open Factory Spec 0.2.0 factory. Docket offers approved tickets and records stages, questions, and merge approvals. Foreman makes the worktrees and runs the workers in Herdr. It asks Docket to approve an exact pull request commit before merging it.

## Start and stop

While Foreman is connected, Docket sends it every new build start in every project. Docket skips tickets that already have a build running. To limit what Foreman receives, use Docket's approvals, holds, pauses, and build limit.

On Linux, put `docket`, `hc`, `git`, `gh`, and GNU `timeout` on `PATH`. Start Herdr and make sure GitHub and your factory's agent tools are signed in. Build with Elixir 1.19 and Erlang/OTP 28:

```sh
mix deps.get
MIX_ENV=prod mix release foreman
"$PWD/_build/prod/rel/foreman/bin/foreman" run
```

Expect `Connecting to docket.` and then `Connected to docket.` Foreman allows only one running instance and installs no service. Use the full release path if `foreman` on `PATH` is the old ticket tool.

Press Ctrl-C or send `SIGTERM` to stop Foreman. Agents stay open in Herdr. Run the same command with the same runs folder to pick them up. When Docket tells Foreman to stop a run, Foreman ends its agent terminals.

## Change settings

No file is required. The factory defaults to `~/dev/utils/skills/factory`. Foreman saves runs under `$XDG_STATE_HOME/foreman-run/runs`, or `~/.local/state/foreman-run/runs` if `XDG_STATE_HOME` is unset.

To change settings, create `$XDG_CONFIG_HOME/foreman-run/settings.json`. If `XDG_CONFIG_HOME` is unset, use `~/.config/foreman-run/settings.json`. Set only the keys you want to change. Use absolute paths for `factory` and `runs`:

```json
{
  "factory": "/path/to/factory",
  "runs": "/path/to/runs",
  "agent_args": {
    "claude": ["--permission-mode", "auto"]
  }
}
```

Use `agent_args` to set extra arguments for `claude`, `pi`, or both. Foreman passes each string as a separate argument before the prompt, without a shell. Omit `agent_args` to leave both commands and permission modes unchanged. Foreman rejects `--model` and Pi's `--provider`, including their `=value` forms, so the factory keeps choosing the model.

Foreman reads settings when `foreman run` starts. A restart leaves existing agents alone. New agents, including children of existing agents, use the new settings.

Keep the whole runs folder, including `.frame-id`, across restarts. Workers with no model or harness configured use Pi on Sol.

## Check the factory and work a run

Run `<release>/bin/foreman check <factory-folder>` to validate a factory without starting Foreman or connecting to Docket.

- `foreman runs` lists saved runs and checks whether their worktrees and Herdr terminals still exist.
- `foreman end-run <run-id> '<reason>'` ends a saved run and its live terminals. Stop `foreman run` first. For an unreadable record, use the filename shown by `foreman runs`. The command leaves Git and Docket alone.

Use the release path in the agent's launch prompt. Agent commands work only from a Herdr terminal that belongs to the run:

- `foreman stage <stage/path>` records the next stage and starts a child when another worker owns that stage.
- `foreman ask question '<question>'` or `foreman ask pictures <choices.json>` sends a question or picture choices to Docket. Wait for the answer in Herdr.
- `foreman done '<summary>'` completes a child stage or asks Foreman to finish the run. If the root worker needs a merge, it opens the pull request into the origin repository’s default branch (as recorded when the run started) first. Foreman checks the branch and asks for approval.

If the active worker stays `done` in Herdr for 30 seconds without a handoff, Foreman sends up to two reminders. It skips workers waiting on an answer, a child, or a Foreman step.
If the worker still goes quiet, Foreman tells its lead or, for the root worker, asks the owner once through Docket and waits.

If a root or child terminal ends before `foreman done`, Foreman fails the run once Herdr confirms the terminal ended or is gone. If Herdr is unreachable, the run stays as it is. Calls time out after 60 seconds for Git, 15 for `gh`, and 5 for `hc`. If the merge request times out, Foreman checks GitHub for the result rather than sending the same request again.

After a confirmed merge, Foreman removes the clean run worktree and its local branch if the branch has no commits beyond the merged head. It reports why it stopped if cleanup is unsafe. It leaves remote branches alone and keeps started worktrees for stopped or failed runs. Foreman does not handle sign-in prompts.
