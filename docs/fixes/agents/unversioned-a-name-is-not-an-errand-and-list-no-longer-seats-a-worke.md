## agents · unversioned · 2026-12-09 — a name is not an errand, and 'list' no longer seats a worker

### Why
The helm ran `bin/agents/eindri-seat.sh list` meaning *show me the seats*. `list` is the NAME argument, so the door seated a pi worker in a herdr pane with an empty brief: the worker woke to the session head and nothing else, and a request for a list cost a seat, a context and a model's money. Nothing refused it, because `bin/seat/herdr-run.sh eindri` accepts a call whose PROMPT is empty. Now the door answers that word with the seats it was asking for (`herdr-run.sh agent-status`), and refuses any name that carries no task with exit 2, naming the two doors that do list seats. The subcommand reading applies only when no brief is handed, so a worker genuinely named `list` and given a task still seats.

### Files
- `bin/agents/eindri-seat.sh`
- `tests/test_eindri_seat_refuses_a_word.sh`
- `bin/gates/checks.d/9260-a-name-is-not-an-errand.sh`
- `tests/run.sh`

### Fix

`bin/agents/eindri-seat.sh` (1.0.0 → 1.1.0) now reads the arguments it was handed
before it hands them on:

- **`list` · `seats` · `--list` give the seats.** With no brief in hand, the word
  is answered by `bin/seat/herdr-run.sh agent-status`, which is the door that
  owns "who stands, and in what state". No pane is raised.
- **A name with no task is refused.** `eindri-seat.sh <name>` and nothing else
  exits 2 and names what is missing and where the seats are
  (`herdr-run.sh agent-status`, `bin/agents/agent-census.sh --digest`).
- **A real errand is untouched.** The brief is found wherever the caller put it —
  after `--`, or as trailing text beside `--role`, `--kind`, `--model`,
  `--sender`, `--effort`, `--role-guess` — and passed through to the door
  unchanged. A worker genuinely named `list` that is handed a task still seats.

### Proof

```
$ bash tests/test_eindri_seat_refuses_a_word.sh
ok   a name with no task exits 2
ok   the refusal names the missing brief
ok   the refusal names the doors that list seats
ok   a refused call raises no seat
ok   eindri-seat.sh list raises no seat
ok   eindri-seat.sh list answers with who stands (exit 0)
ok   a real errand still reaches the door untouched

pass: a word is not an errand
```
