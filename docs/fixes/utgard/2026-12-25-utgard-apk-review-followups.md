# Utgard APK review follow-ups — seams, docs fold and cleanup proof

The judge's PR #1319 review found three gaps in the plan 462 work:

1. The heavy-build guard was wired only into Claude's PreToolUse adapter. It is now also
   called from Pi's `.pi/extensions/syn-turnend-guard.ts` and Codex's
   `.codex/hooks.json` PreToolUse, and `test_heavy_build_guard.sh` proves both seams
   return the refusal.
2. `docs/features/utgard-boxes.md` still had four dated sections after its CHANGE LOG.
   They are folded into the body, the CHANGE LOG is last, the ssh claim now says two
   connections (shared control-master plus the stdin-fed build stream), and the heart
   guard names all three seams.
3. `bin/forge/utgard-apk.sh` treated an empty result from a failed ssh as a clean proof.
   `cleanup_proof` now returns the remote status, every caller uses `cleanup_left` and
   exits 4 on a failed proof, and `test_utgard_apk.sh` reproduces an unreachable host
   and asserts no clean claim.

Source: judge review of PR #1319 at head 59f4bd985258, 2026-12-25.
