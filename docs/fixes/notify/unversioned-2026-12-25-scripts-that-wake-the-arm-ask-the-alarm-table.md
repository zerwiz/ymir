## notify · unversioned · 2026-12-25 — scripts that wake the arm ask the alarm table, and load lines name their sender

### Why
Plan 430 put every alert behind a tier table, but the lock ask (review-watch raises one per new PR head, P-0188)
and the receipt reminder (veil) wrote straight to the arm's queue, so they still woke the helm. A load line said
only `load 20`, so the helm chased the machine when another seat had sent the work over ssh (P-0185).

### What changed
- `bin/notify/wake_gate.py` asks the table for one line. A `page` answer exits 0 and the caller wakes as before. A
  `digest` or `off` answer exits 10 and the door has already filed the line in `state/alarms/digest-<date>.jsonl`.
  A table that cannot be read never silences a HIGH or CRITICAL line.
- `bin/seat/lock-ask.sh` asks the gate before it writes the wake. The ask itself is always written to the asks shelf.
- `bin/agents/veil.py` asks the gate before a receipt reminder goes to the arm's queue; a digested reminder counts as
  resent once. The first send and the pane resend are unchanged.
- `bin/ward/box-watch.py` adds the sender to a load line: the fleet name of the ssh origin and its cores, or the
  share of niced work. An address is never printed; an unknown one reads "a remote machine".
- The shipped table gains three rules: `lock-ask-watch` and `receipt-reminder` (digest), `lock-ask-agent` (page).

### Files
- `bin/notify/wake_gate.py`
- `bin/seat/lock-ask.sh`
- `bin/agents/veil.py`
- `bin/ward/box-watch.py`
- `.agents/config/alarm-tiers.yaml.example`
- `bin/notify/tests/test_wake_gate.sh`
- `bin/seat/tests/test_lock_ask.sh`
- `bin/agents/tests/test_veil.sh`
- `bin/ward/tests/test_box_watch.sh`
