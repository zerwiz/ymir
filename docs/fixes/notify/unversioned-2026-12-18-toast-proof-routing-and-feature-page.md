## notify · unversioned · 2026-12-18 — the toast proof bites, the icon setting is documented, and the feature page is current

### Why
Rework of PR #1300 from the judge's items, by an Eindri (errand rework-1300-d8defd5) for the operator. The earlier
note is `docs/fixes/notify/unversioned-2026-12-18-toasts-readable-clickable-portable.md`. Its routing proof only
grepped words already present in `send.sh`; `YMIR_NOTIFY_ICON` was missing from the door's Env list (RULES/07); the
note measured 12 proofs where the test had 16 and claimed a `test_toast_never_leaks.py` failure that passes 10 tests;
and `docs/features/every-message-opens.md` did not cover the new senders or the problem-page routing (RULES/14/27).

### What changed
- `bin/notify/tests/test_toast_plain_and_portable.sh`: check 4 now runs `send.sh` in a throwaway home for every
  problem source, an unknown source at HIGH and MEDIUM, a hall-page source and an explicit `--target`, reading the
  resolved target from the Runes record (35 proofs).
- `bin/notify/open-target.sh`: `YMIR_NOTIFY_ICON` is in the Env list.
- `docs/fixes/notify/unversioned-2026-12-18-toasts-readable-clickable-portable.md`: proof counts and the
  `test_toast_never_leaks.py` result corrected; macOS and Windows said to be stand-in proof only.
- `docs/features/every-message-opens.md` and its catalogue row: the macOS/Windows sender roads, the toast picture and
  cleaned title, the problem-page routing and `YMIR_NOTIFY_ICON`.

### Proof
`bash bin/notify/tests/test_toast_plain_and_portable.sh` (35 ok, 0 failed);
`python3 bin/notify/tests/test_toast_never_leaks.py` (10 tests OK);
`bash bin/gates/tests/test_every_test_runs.sh` (0 unlisted);
`bash bin/gates/guards.sh --base origin/main` (no finding names a changed path).

### Files
- `bin/notify/open-target.sh`
- `bin/notify/tests/test_toast_plain_and_portable.sh`
- `docs/features/every-message-opens.md`
- `docs/features/_catalogue/entries/03-051-every-message-opens.md`
