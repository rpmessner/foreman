---
id: fm-3c3.5
title: "pi extension: tell foreman when a pi session waits on input"
type: feature
status: closed
priority: 2
parent: fm-3c3
blocked_by: ["fm-3c3.2"]
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-10-18
closed: 2026-12-20
close_reason: "stale"
---

User request 2026-10-18: ease the friction between sessions. A pi extension (like house-guard) that posts session_waiting to foreman (reason input or permission or usage_limit) when a pi session stops for a question, a prompt or a provider limit, and clears it when the session works again; the coordinator-side pi-wait BLOCKED/IDLE/LIMITED exits are the fallback. Uses the session_waiting kind from fm-3c3.2.

## Notes
- 2026-12-19 docket: Backlog: No Go mark or approved epic (park-unmarked)
