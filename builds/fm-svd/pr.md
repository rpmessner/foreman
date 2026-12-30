## Summary

fm-svd: the owner can set extra arguments for the agent programs foreman starts, so a worker can run in a mode that does not stop at permission prompts. Decided by the owner in question fm-q-ce2d6c68f095543d.

```diff
 ~/.config/foreman-run/settings.json
 {
   "factory": "/path/to/factory",
-  "runs": "/path/to/runs"
+  "runs": "/path/to/runs",
+  "agent_args": {
+    "claude": ["--permission-mode", "auto"]
+  }
 }
```

```text
claude --model <factory's model>  <agent_args.claude...>  "<prompt>"
pi     --model <factory's model>  <agent_args.pi...>      "<prompt>"
  each string is one argument; no shell
  --model and Pi's --provider are refused at start: the factory keeps choosing the model
  nothing set -> command lines unchanged; foreman picks no permission mode by default
  read when `foreman run` starts; applies to root and child agents started after that
```

## Try it

Nothing to see until foreman is run for real. To use it then, put the `agent_args` block above in `~/.config/foreman-run/settings.json` before `foreman run`; a started Claude worker's terminal should not stop at permission prompts. A wrong shape is refused at start, for example `agent_args.claude cannot set the model; use the factory.`

## Evidence

- **Before:** agents start as `claude --model <m> "<prompt>"` with no way to add an argument.
  **After:** the build's `mix precommit` passed: 188 tests, 0 failures.
- From the built release, with a stand-in for docket, the started terminal's command line read back with `hc get`:

  ```json
  ["pi", "--model", "openai-codex/gpt-6.2-sol", "--offline", "--no-session", "--no-approve", "--no-tools", "--name", "fm-svd scratch; literal", "Foreman run probe: ..."]
  ```

- The README example was checked against the installed Claude Code help (`--permission-mode auto`).
- The full checks run once more on the final code just before the merge.
- Not verified: a real Claude worker with the auto mode argument working a ticket without prompts; the real docket.

## Merge Danger

**Door:** two-way

One optional settings key and one line in how the agent's command is built.

**Blast Radius:** small

No effect unless the key is set. Once set, started agents run with whatever mode the owner chose; the hooks stay the check on what they may do.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
