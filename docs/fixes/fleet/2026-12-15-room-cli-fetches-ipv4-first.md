# room-cli fetches IPv4 first; the Cloudroom launcher owns the same env

**What was wrong.** Node's fetch to the Cloudroom server tried all four dual-stack addresses with IPv6 first
and timed out, while `curl -4` connected at once (P-0090). Ymir's own call to `room-cli` in the project-ledger
door inherited the default node behaviour.

**What changed.** `bin/records/project_copies.py` now passes `NODE_OPTIONS=--dns-result-order=ipv4first` (keeping
any existing options) to its `room-cli thread show` call. The Cloudroom client's launcher is outside this
repository, so its owner owes the same env in the launcher wrapper (`~/.local/bin/room-cli`):

```sh
export NODE_OPTIONS="${NODE_OPTIONS:+$NODE_OPTIONS }--dns-result-order=ipv4first"
```

until Cloudroom ships it in its installer; a reinstall rewrites that wrapper, so the owner's copy is the
durable home for the line.

**Proof.** `python3 bin/records/tests/test_room_cli_env.py`.
