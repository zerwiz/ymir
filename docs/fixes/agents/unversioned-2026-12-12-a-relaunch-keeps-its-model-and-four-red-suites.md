## agents · unversioned · 2026-12-12 — a relaunch keeps its model, and four red test suites are green again

Four test suites failed on a clean `main` (`e69b3241f`). One was a fault in the code. Three were tests that had not
been taught a later change.

### The code fault: a relaunch lost the errand's model

`einherjar-spawn.sh --relaunch` read the harness from the task record and nothing else. With no `--model`, a `claude`
harness errand fell to the weight default added by `0a1cf884e`. An errand recorded on `opus` came back on `sonnet`, or was refused
when the allow-list did not hold `sonnet`. `tests/test_relaunch_one_seat.sh` failed three cases that way.

A relaunch now takes `model=` and `effort=` from the record. A flag still wins. A relaunch onto another harness takes
neither, and a raw launch command is left as it was. The test gained one case that holds this.

A recorded model that this machine no longer serves or allows is now refused by name. Before, another model was picked
without a word.

### The stale tests

| test | what made it stale | what the test does now |
|---|---|---|
| `test_ping_room.sh` | `d0cdfead6`: `claim` needs `PING_ROOM_HOST` | names the host |
| `test_ping_room.sh` | `b6fb2213c`: a backslash left `$YMIR_HOME` unexpanded | drops the backslash |
| `test_snotra_autojoin.sh` | `362acc47d`: ping hosts come from `AUTOJOIN_PLATFORM_HOSTS` | names the host |
| `test_acclaim_well.sh` | `ea42f1d66`: a done act with no evidence is `unproven` | passes `--evidence true` |

The unproven road itself stays held by `bin/agents/tests/test_acclaim_evidence.sh`.

### Proof

| test | before | after |
|---|---|---|
| `tests/test_ping_room.sh` | 14 passed, 2 failed | 16 passed, 0 failed |
| `tests/test_snotra_autojoin.sh` | 17 passed, 1 failed | 18 passed, 0 failed |
| `tests/test_relaunch_one_seat.sh` | 2 ok, 3 failed | 6 ok, 0 failed |
| `tests/test_acclaim_well.sh` | 2 ok, 2 failed | 4 ok, 0 failed |

## CHANGE LOG

- 2026-12-12 — written with the errand that turned the four suites green.
