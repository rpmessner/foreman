# fm-svd: Extra arguments for agent programs

Commit `f17c682` on `feat/fm-svd-agent-arguments`. No push or ticket change.

`foreman-run/settings.json` accepts an optional `agent_args` object keyed by `claude` and `pi`. Foreman validates the object at startup and passes each string as one argv entry after the factory model and before the prompt. The settings cannot change the executable. Foreman rejects `--model` and Pi's `--provider` in both split and `=value` forms, even if a token was meant as an option value. Pi's provider can change which model a pattern selects. Unknown programs, invalid lists, and NUL bytes are refused. With no setting, both commands stay unchanged. Each Foreman process reads the file once, so a restart leaves live agents alone and applies the new arguments to later launches, including children. No permission mode is selected by default.

The README shows `"claude": ["--permission-mode", "auto"]`. Installed Claude Code 2.1.358 lists `auto` under `--permission-mode`. Installed Pi 1.12.0 has no equivalent `--permission-mode`; its help lists `--approve` and `--no-approve` for trusting or ignoring project-local files. Those are not equivalents for Claude's tool permission mode.

## Verification

- `ERL_FLAGS='+S 4:4 +SDcpu 2 +SDio 2' nice -n 19 mix precommit`: 188 tests, 0 failures. Tests cover unchanged root and child argv, both program permutations for root and child, refusal at startup, model selection flags, literal spaces and shell metacharacters, and no relaunch of an existing worker after changing settings and restarting. The startup integration failed before the settings support landed, the model test failed before the guard landed, and removing argv forwarding made both program-permutation tests fail.
- Built with `MIX_ENV=prod mix release foreman`. The release connected to a stand-in docket, accepted a synthetic start offer, created a worktree of a throwaway repo, and reported `svd-srphrk2: Agent started in t10dz.` The real `hc get --json t10dz` showed `state: live`, `scratch: 1`, and the following `argv`. Only the final prompt is abbreviated:

  ```json
  ["pi", "--model", "openai-codex/gpt-6.2-sol", "--offline", "--no-session", "--no-approve", "--no-tools", "--name", "fm-svd scratch; literal", "Foreman run probe: svd-srphrk2 — Launch check only\n…"]
  ```

- The literal release `run` command refused with `Foreman is already running.` The coordinator confirmed fm-e0e held the machine lock and approved using the built release's `eval` to call the same runner with a separate test lock and socket namespace. No live Docket connection, live child launch, Claude permission decision, Pi model reply, sign-in, or ticket-to-PR run was tested.
- The scratch repo, worktree, configuration, and socket directory were removed. Terminals `t10dj` (machine-lock refusal), `t10dy` (release probe), and `t10dz` (Pi) are all finished. The coordinator will remove the finished Herdr records. The guard's exact refusal for the cleanup command containing `hc rm` was `BLOCKED: bare rm is blocked; use /usr/bin/rm only for explicit, intentional throwaway deletes.`

## Repeat the release check

1. Build the release as above. Create a scratch Git repo with `main` and an empty commit, then clone it locally. Copy the one-worker factory from `fixture/1` in `test/foreman/run_command_test.exs` into `$scratch/factory`. Add `harness: {type: pi, model: openai-codex/gpt-6.2-sol}` to `workers/root/worker.md` frontmatter and use a prompt that asks for no tool calls or edits.
2. In `$scratch/config/foreman-run/settings.json`, set absolute `factory` and `runs` paths under `$scratch`. Set `agent_args.pi` to `["--offline", "--no-session", "--no-approve", "--no-tools", "--name", "fm-svd scratch; literal"]`.
3. Put stand-ins in `$scratch/bin`. The `docket` stand-in accepts only `connect`, reads the initial line, then writes `{"type":"hello","version":2,"runs":[]}` and a `start` offer like the one in `test/foreman/run_command_test.exs`, with the clone and its base SHA. Acknowledge subsequent frames by ID, but don't acknowledge acknowledgments. The `hc` wrapper adds `--label scratch=1 --label "probe=$probe"` to `hc run` and delegates to the real `hc` with the same argv.
4. Set `runner` to the absolute `_build/prod/rel/foreman/bin/foreman` path, `real_hc` to the real `hc` path, `probe` to a unique lowercase scratch label, and use the stand-ins for this invocation only:

   ```sh
   "$real_hc" run --bg --no-notify --no-parent --label scratch=1 --label "probe=$probe" \
     --cwd "$scratch" -- env "PATH=$scratch/bin:$PATH" "REAL_HC=$real_hc" \
     "SCRATCH=$scratch" "PROBE=$probe" "XDG_CONFIG_HOME=$scratch/config" \
     "FOREMAN_AGENT_NAMESPACE=svd-$probe" RELEASE_DISTRIBUTION=none \
     'ERL_FLAGS=+S 4:4 +SDcpu 2 +SDio 2' "$runner" eval \
     'Foreman.RunCommand.main([], %{family: :local, path: <<0, System.fetch_env!("FOREMAN_AGENT_NAMESPACE")::binary>>})'
   ```

5. Read the release terminal to find the worker address. `hc get --json <worker> | jq '{state, argv, labels}'` should show the factory's model, the configured arguments, and one final prompt argument. Stop and remove only the scratch terminals and delete the scratch directory.
