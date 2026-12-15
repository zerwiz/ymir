# fleet · 2026-12-15 — a seat marked not ours is not asked and never unread

`nornir-job-fleet-jobs.sh` failed on the heart every fifteen minutes with
`"<rented-seat>","unread — ssh refused this machine's key — the seat may well be up"`. That seat is
a separate (rented) host whose key this house does not hold; measuring it was never ours.

### What changed

| file | change |
|---|---|
| `bin/fleet/registry_derive.py` | `roads()` returns no road for a host marked `ours: false`; `ymir fleet collect` and `registry-check.sh derive` therefore skip it instead of trying ssh and reporting `unread`. |
| `bin/fleet/tests/test_fleet_collect.py` | New test: a host with `address` and `ours: false` is not asked, is not `unread`, and the tick exits 0. |
| home `hodd/data/fleet.json` | the forge seat holds `forge` again (its recorded role, so the two `@forge` rows stop being DARK); the rented seat row carries `ours: false`. |

### Proof

```
python3 -m unittest discover -s bin/fleet/tests -p 'test_fleet_collect.py'
python3 bin/fleet/registry_derive.py --help >/dev/null
```

`test_fleet_collect.py`: 5 tests, OK.
