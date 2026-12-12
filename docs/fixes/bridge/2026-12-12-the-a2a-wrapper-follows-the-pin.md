## bridge · 2026-12-12 — the A2A bridge's MCP entry follows the pin, never a release that is reaped

### Why

On heimdall and on a second seat, every harness started with the A2A bridge failing: `ENOENT: no such file or directory,
posix_spawn '…/.local/share/ymir/releases/d0d5e2cca05c/bin/bridge/a2a-bridge-session.sh'`. That release had been
reaped. `~/.claude.json` and `~/.config/opencode/opencode.json` still named it.

`bin/bridge/mcp-config-seat.py` re-points a raw `a2abridge bridge …` entry at the session wrapper on the pin's link path
(`~/ymir-runtime`), which survives every flip. An entry that was already on the wrapper was left exactly as written. It
had been written through a release path, so it pointed at that release until the release was reaped.

### What changed

`a2a_on_session_wrapper()` also re-points a wrapper entry that names any path but the stable root (the pin's link, else
the main checkout). Its args and env are kept. An entry already on the stable root is left untouched. The seat runs on
every install and update, so each harness heals on the next one.

### Proof

`bin/bridge/tests/test_a2a_wrapper_follows_pin.sh` (new gate `a2a-wrapper-follows-pin`): a wrapper on a release path is
re-pointed and its env is kept, a pinned entry is unchanged, a raw entry still goes to the wrapper, and another server is
untouched. The first row fails on the old seat. `test_mcp_pi_union.sh` still passes (12 ok).
