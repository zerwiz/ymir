## agents · unversioned · 2026-12-10 — tell.sh reaches the Gimlé desk agent, and the desk agent reaches the arm

### Why
The operator asked for his own agent in a drawer on the Gimlé desk that can reach the arm holder and be reached by it. tell.sh is the one door to every agent, so the desk gets a road there: bin/agents/gimle-tell.sh appends one stamped line to the inbox the desk drains every two seconds (gimle for the default session, gimle:<handle> for one), and refuses with exit 3 and nothing written when the desk has not drained it in the last 30 seconds, so nothing is called handed to a desk that is down. tell.sh --list names the desk sessions. The desk side is the Gimlé kit: desk/pi_pane.py and runbooks/desk-pi-drawer.md.

### Files
- `bin/agents/gimle-tell.sh`
- `bin/agents/tell.sh`
- `bin/agents/tests/test_tell_doors.sh`