---
id: fm-gwy
title: "Foreman says when it is running final checks"
type: task
status: in_progress
priority: 2
parent: null
blocked_by: []
related: []
supersedes: []
discovered_from: null
labels: []
created: 2026-12-30
closed: null
close_reason: null
---

## For you
While foreman runs a pull request's final checks, its log and the ticket say so, with the check's name and how long it has been running. Working and stuck no longer look the same.

## Why now
On 2026-12-30 dot-p3r showed nothing from 20:31 to 20:37 EST while its checks ran, and the owner asked whether it needed babysitting.

## Touches
The merge hand-over in foreman's connect code: the foreman log and the progress message it already sends docket.

## Leaves alone
The six connection messages, the checks themselves and the merge approval.

## How to check
A run at the merge stage shows a line when each check starts and when it passes or fails, and docket shows the ticket as running final checks. Tests cover a pass, a failure and a restart during a check.

## Risk or cost
Low. It only reports what already happens.

## Visual change
No

## Details
Send the note through the existing progress message. Do not add a new message type.

## Notes
- 2026-12-30 docket: Backlog: Deferred by request
