## Summary

The answer relay drops its two workarounds and uses the typed fields skills added in sk-xr6.85.

```diff
 answerer result receipt (loop_record.py runner <ticket> result)
-  {"worker":"answerer","path":…,"outcome":"answered:<sha256>"}
-  {"worker":"answerer","path":…,"outcome":"owner:<question id>:<sha256>"}
+  {"worker":"answerer","path":…,"outcome":"answered","digest":"<sha256>"}
+  {"worker":"answerer","path":…,"outcome":"owner","digest":"<sha256>","question_id":"<question id>"}

 answerer packet
-  evidence/runner-answerer-<n>.md, with a line "Relay target: {json}" read back by regex
+  evidence/runner-answerer-<n>.json:
+    {"ticket","round","head","result","question","inputs",
+     "relay_target":{"address","cwd","pid","created_ms"}}
+  read back through validate_result.py answerer-packet

 before a relay (unchanged)
   stored pin == live build terminal, checked before the attempt and again before the send
   result bytes == the bytes that were validated
+  packet ticket and round match; the file decodes to exactly what the validator printed
```

## Evidence

Nothing for a person to try: drive is not enabled anywhere.

- **Before:** with only the tests changed, 4 of 5 targeted tests failed on the old packet path and the packed `outcome`.
  **After:** 43 question and relay tests, 0 failures, warnings as errors; `mix precommit` passes at publish.
- Bad packets relay nothing: seven cases each hold and send nothing (terminal finished, address changed, process replaced, packet without a target, malformed target, packet for another round, old prose `Relay target:` line).
- Real skills scripts: the runner's packet passes the real `validate_result.py answerer-packet`, and every relay test reads the pin through it. In a scratch docket repo the real `loop_record.py runner probe-1 result` accepted the owner receipt with `digest` and `question_id` and printed `probe-1: runner result`.
- Not verified: a real answerer model reading the JSON packet; the serial suite.

## Merge Danger

**Door:** two-way

**Blast Radius:** contained

Only the runner's answer relay, which no repo runs yet. Receipts in the old packed form are no longer accepted; none exist outside tests.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
