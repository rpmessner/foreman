---
id: fm-0v5.17
title: "The runner names builds as the launcher now requires"
type: bug
status: closed
priority: 1
parent: fm-0v5
blocked_by: ["fm-0v5.7"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-20
closed: 2026-12-21
close_reason: "PR 19 merged; mix precommit passed on the merged tree before publish; real launch.py prepare accepted the generated names in scratch"
stage: "end"
---

## For you
The runner names each build the way the launcher now requires, so prepare is not refused when the runner drives a real ticket.

## Why now
Skills PR 286 (sk-dlo, owner answer sk-q-db44bdb71e7af25f, merged 2026-12-20) makes `launch.py prepare` and `go` refuse any new build name that is not `<ticket id>-<slug>`, with the id keeping its dot. The runner code from fm-0v5.7 was written against the old rule the same day: it turns dots into dashes and adds no slug, so every prepare it runs would now be refused.

## Touches
- `lib/foreman/runner/drive.ex`: the build name passed to `launch.py prepare` becomes `<ticket id>-<slug>`. The slug comes from the ticket title: lowercase, each run of characters outside a-z and 0-9 becomes one dash, at most the first three words, and `build` if nothing is left. The branch stays `<fix|chore|feat>/<ticket id>`.
- The test launcher stub applies the launcher's new rule, and the dotted-ticket tests expect the new name.

## Leaves alone
Everything else in the drive path, the table, the pin and skills' scripts.

## How to check
The runner test for a dotted ticket passes against a stub that enforces the real rule, and one real `launch.py prepare --help` or a scratch-fixture prepare confirms the name is accepted. `mix precommit` passes.

## Risk or cost
Small. No repo is set to drive, so nothing runs this code outside tests today.

## Visual change
No
