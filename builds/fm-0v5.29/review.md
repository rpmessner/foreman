# fm-0v5.29 review

Verdict: pass

Self build by the coordinator (Claude Code, Fable 5.2). Reviewed my own diff on `chore/fm-0v5.29-pin-claude` against `7cb9394`.

Checks run in the build worktree:

- `mix foreman.factory.generate` then `--check`: `factory: 11 stages, 9 workers, 0 errors`, no drift warning. Before the pin change the same check warned `live factory digest differs from the pin (pinned 7aac0ec7…, live 1b6295ee…)`.
- `factory.pin` digest `1b6295ee…` equals `sha256sum` of the live `factory/factory.yaml` in the skills checkout at `4b67e32`.
- The diff is `factory.pin` (1 line) and four lines of `lib/foreman/build_machine.ex`: the two header comments, `pin/0` and `digest/0`. No transition row and no generated doc changed.

## Standards

No findings.

## Spec

No findings. Skills' change is four added lines in `x-house.models.fallback` (two `harness: claude` entries); the generator and the pinned checker accept them unchanged.

## Risk

No findings. Not verified: the serial suite; the watcher on the rebuilt release (done after merge).

Findings: Standards 0, Spec 0, Risk 0.
