# Review: fm-svd — extra arguments for the agents foreman starts

Reviewed `f17c682` on `feat/fm-svd-agent-arguments` against `origin/main` (`6414648`) by the coordinator (t109g). Read the whole diff. The full checks run once, just before the merge.

## Standards
No critical or important findings. One settings key, validated at start; no shell; no script.

## Spec
No critical or important findings.
- Matches the owner's pick (fm-q-ce2d6c68f095543d): `agent_args` in foreman's settings file, keyed by `claude` or `pi`, each a list of strings passed as separate arguments after the factory's model and before the prompt, for the root agent and for children. With nothing set the command line is unchanged, so foreman chooses no permission mode by default.
- `--model` (and Pi's `--provider`), with or without `=value`, are refused at start so the factory keeps choosing the model.
- Minor: only the long spellings are refused. If either program has a short alias for the model flag it would get through. The file is the owner's own, so this guards against a slip, not an attacker.
- The README example `"claude": ["--permission-mode", "auto"]` was checked against the installed Claude Code 2.1.358 help. Pi 1.12.0 has no equivalent flag.

## Risk
Low. The arguments come only from the owner's settings file and are read once per foreman start. What an unattended agent may then do is bounded by the hooks, as the ticket says.
- Not proven: a real Claude worker started with the auto mode argument working a ticket without prompts (the ticket's How to check). The release check started a real Pi terminal with configured arguments and read its command line back from Herdr.

Findings: Standards 0. Spec 0 critical, 0 important, 1 minor. Risk: no blocking finding.
