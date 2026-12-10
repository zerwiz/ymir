# gate · unversioned · 2026-12-10 — a quoted XDG path is not an mDNS hostname

Found while pushing the repair of PR #1035: the pre-push wards refused the push, and CI could not go green, over one
line the pull request adds.

### What was wrong

`bin/gates/guards/rules-compliance-guard.sh` refuses a new line that carries an internal address or an mDNS name
(RULES/39). Its suffix rule refuses a token ending in the mDNS suffix unless a slash follows it, with two documented
exclusions for the cases that are not hosts: the XDG data path under the home directory (followed by a slash) and
`.env.local` (a file name). A path written as a QUOTED component ends the token with a quote instead:

```python
seat_state_dir = Path(environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state") / ...
```

The quote ends the token, so the rule read the XDG directory as a hostname. The ward refused
`src/ymir_runtime/reseat.py` on that line, and the same line shape in `src/ymir_runtime/seat.py`. A ward that refuses
the house's own XDG path is a ward the next hand must override, and a routinely overridden ward is one nobody trusts —
the same finding as plan 275 item 22, one spelling further on.

### What changed

- The exclusion list gains one row: the directory name quoted on BOTH sides is a path component, not a host. An mDNS
  host written in quotes keeps a word before the suffix, so it is still refused, and the ward's own claim — a filename
  is not a hostname, a host still is — holds in both directions.
- `bin/gates/tests/test_rules_compliance_env_file.sh` gains two claims: a quoted XDG path component is clean, and an
  mDNS host inside quotes is still refused. Its `probe()` now moves `origin/main` to `HEAD~1` before judging, so each
  claim is judged on its own line instead of inheriting every earlier probe's file — a clean claim could not be proved
  in a range that already held a deliberate refusal.

### Proof

- `bash bin/gates/tests/test_rules_compliance_env_file.sh` — `5 ok / 0 fail`.
- `bash bin/gates/guards/rules-compliance-guard.sh check origin/main HEAD` — `"clean",39` over the whole pull request
  range that refused before the change.

### Not changed

The address rule itself: a real address or a real mDNS host is still refused, and plain-HTTP URL handling is
untouched.

## CHANGE LOG

- 2026-12-10 — written by the rework errand `rework-1035-b45299b` while pushing the judge's items on PR #1035 (source:
  the pre-push ward's refusal, and the judge's note that the re-judged head must be all green). The note says nothing
  the ward would read as an address itself: `test_rules_compliance_env_file.sh` assembles its mDNS probe at run time
  for the same reason.
