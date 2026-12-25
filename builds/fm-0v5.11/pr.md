## Summary

First part of fm-0v5.11 (skills moves to drive): the runner now reads a repo's notes in `.factory/imports/house.yaml` and hands each to the agent working that stage (skills factory-runner spec, decision 28). Before this, nothing read them, so a runner-driven skills build would never have been told the repo's gate commands.

```text
on(start a worker)
  notes = x-house.differences from the repo's house.yaml     # read fresh each time
  briefer  -> notes for prepare, design, build, correct     # the builder's stages; the brief is the builder's packet
  others   -> notes for the stage they are working
  packet gains "## Repo notes" with one line per note       # no section when there are none

on(poll, repo set to drive)
  a note on select, publish, merge-approval, integrate or close-out,
  an unknown stage, a note that is not one line of text, or a differences value that is not a list
    -> the repo stays watching; one line says why
```

Tickets: fm-0v5.11

## Evidence

Nothing for a person to try: no repo is set to drive yet. The mode change in skills is a later pull request.

- **Before:** the six new tests failed on the old code (a repo with a note on `publish` reported `:driving`; packets carried no notes).
  **After:** 6 of 6 pass, with warnings as errors.
- The briefer's packet carries the `build` note and not the `review` note; a repo with no notes gets no section.
- Four refused shapes each keep a drive repo watching, print one line naming `house.yaml`, print nothing on the next poll, and drive again once the file is fixed.
- Probe against the real skills checkout: the reader returns its three `build` notes in file order.
- Not verified: a live runner-driven build reading these notes; the serial suite.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

No repo is in drive mode, so only watch behaviour runs today, and watch does not start workers. One behaviour differs from the spec's wording: when a note on a stage no agent works appears while the repo is driving, the whole repo stops driving until it is fixed, where the spec says the build holds at that stage. In-flight builds then wait with a printed line and no docket hold.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
