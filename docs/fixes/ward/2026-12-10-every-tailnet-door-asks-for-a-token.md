# Every record door the tailnet reaches asks for a bearer token

## What was wrong

The heart's record doors (well, skills, tickets, meetings), its card root and its a2a directory were published on the
tailnet with `tailscale serve` and no token, so any device on the tailnet could read and write the record. The warden
could not see it: a serve is a proxy inside `tailscaled` and makes no listening socket. The fleet step could also put
the same doors straight onto the tailnet by writing the heart's tailnet address into `YMIR_FLEET_BIND`.

## What changed

- **The ward** (`bin/ward/door_ward.py`, unit `door-ward.service`). On the heart it listens on loopback at each door's
  port + 20000, refuses a request without a known bearer token (401), and passes an accepted one to the door. One
  request per connection, so nothing rides in behind an accepted token. The doors themselves are unchanged, and a
  loopback caller on the heart needs no token. It is one proxy because three of the doors are third-party programs.
- **Tokens.** One per seat, in the vault file `secrets/doors.env`: `bin/ward/door-token.sh issue|rotate|revoke|list`.
  The ward reloads when the file changes. Every issue, rotation, revocation and refusal is a Rune. No value is printed
  by those verbs, logged, or written to a config.
- **The fleet step.** `doors` publishes only the ward, and only after it has answered 401. A serve that points at a
  bare door reads `OPEN`; `doors --fix` moves it behind the ward, or takes it down if the ward is not standing.
  `heart_bind` no longer widens the record doors, and retires the lines it wrote earlier. Ratatoskr keeps its tailnet
  listener through `RATATOSKR_HOST`.
- **Seat configs.** `wire` writes `Authorization: !"<runtime>/bin/ward/door-token.sh" header`, a reference. On the
  heart it writes the loopback doors. The gateway sends the token to the heart's tailnet address and nowhere else.
  The a2abridge engine sends no header, so on a seat the same unit forwards `127.0.0.1:17777` to the heart's
  directory with the seat's token, and turns away anything a browser sends.
- **The warden** reads `tailscale serve status --json` and asks every served target, and every record door bound on a
  tailnet address, without a token. Anything but 401 or 403 is HIGH.

## Limits

- Every seat that can open the vault can read every seat's token. A token names a seat and can be revoked alone; it
  does not protect one vault holder from another.
- The token carries no tenant or scope (plan 194, move 3).
- A request with a chunked body is refused (411).
- Ratatoskr (:8301) is not a record door and is not behind this ward.

## Proof

`python3 bin/ward/tests/test_door_ward.py` (gate `door-token`) and
`bash bin/fleet/tests/test_fleet_ensure_record_doors.sh`.
