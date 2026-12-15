#!/usr/bin/env python3
"""hound.py — Garmr's senses: what executes, who touches the sensitive shelves,
what is listening, and what leaves the box. Read-only, metadata only.

    hound.py                 # follow the audit log and poll (the system service)
    hound.py --once          # one pass over what is already there, then exit
    hound.py --audit-file F  # read a fixture instead of the live log (tests)
    hound.py --listeners     # print the current listener/egress snapshot as findings

It writes newline-delimited JSON findings to `hound.findings` (the config), one per
observation, and NEVER content:

    {"ts","sense","kind","pid","uid","comm","exe","target","argv","addr","peer",…}

`target` is a path for exec/listener findings and a HASH for anything on a
sensitive shelf (redact.redact_path). argv is redacted by redact.redact_argv.
"""
from __future__ import annotations

import argparse
import fnmatch
import json
import os
import re
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
import redact  # noqa: E402

MSG = re.compile(r"msg=audit\((\d+\.\d+):(\d+)\)")
FIELD = re.compile(r"(\w+)=(\"[^\"]*\"|'[^']*'|\S+)")
HEX = re.compile(r"^[0-9A-Fa-f]+$")
KEYS = ("ymir-exec", "ymir-sensitive", "ymir-browserkill", "ymir-identity", "ymir-persist")


def _fields(line: str) -> dict:
    out = {}
    for key, value in FIELD.findall(line):
        if value[:1] in "\"'" and value[-1:] == value[:1]:
            value = value[1:-1]
        out[key] = value
    return out


def _decode_hex(text: str) -> str:
    if not text or not HEX.match(text) or len(text) % 2:
        return text
    try:
        return bytes.fromhex(text).decode("utf8", "replace")
    except ValueError:
        return text


def _proctitle_argv(value: str) -> list[str]:
    """audit writes the proctitle as ONE hex blob whose arguments are NUL-separated:
    decode first, then split — splitting the hex text finds nothing."""
    decoded = _decode_hex(value.strip())
    return [part for part in decoded.split("\x00") if part]


def parse_audit_line(line: str, current: dict) -> tuple[dict, list[dict]]:
    """Fold one audit line into the record group it belongs to.

    Returns (group, emitted) where group carries the fields accumulated for one
    audit id and emitted is a list of findings the group produced when it closed.
    """
    match = MSG.search(line)
    if not match:
        return current, []
    epoch, ident = match.group(1), match.group(2)
    emitted: list[dict] = []
    if current.get("_id") and current["_id"] != ident:
        emitted = _close(current)
        current = {}
    if not current:
        current = {"_id": ident, "_epoch": float(epoch), "_paths": [], "_argv": [], "_key": ""}
    fields = _fields(line)
    rtype = fields.get("type", "")
    if rtype.startswith("type="):
        rtype = rtype[5:]
    if rtype == "SYSCALL":
        for name in ("pid", "ppid", "uid", "comm", "exe", "key", "a0", "a1", "a2", "a3"):
            if name in fields:
                current[name] = fields[name]
        if fields.get("key"):
            current["_key"] = fields["key"]
    elif rtype == "EXECVE":
        argc = int(fields.get("argc", "0") or 0)
        argv = []
        for i in range(argc):
            argv.append(_decode_hex(fields.get(f"a{i}", "")))
        if argv:
            current["_argv"] = argv
    elif rtype == "PROCTITLE":
        titles = _proctitle_argv(fields.get("proctitle", ""))
        if titles:
            current["_argv"] = titles
    elif rtype == "PATH":
        name = fields.get("name", "")
        if name:
            current["_paths"].append(name)
    elif rtype == "CWD":
        current["_cwd"] = fields.get("cwd", "")
    return current, emitted


_EXEC_CFG: dict | None = None


_HOUND_CFG: dict | None = None


def _hound_cfg() -> dict:
    """The reader's budget, read once per process."""
    global _HOUND_CFG
    if _HOUND_CFG is None:
        try:
            _HOUND_CFG = dict(common.load_config().get("hound", {}) or {})
        except Exception:
            _HOUND_CFG = {}
    return _HOUND_CFG


def _exec_cfg() -> dict:
    """The exec policy, read ONCE per process (a YAML parse per audit group is its own cost)."""
    global _EXEC_CFG
    if _EXEC_CFG is None:
        try:
            _EXEC_CFG = dict((common.load_config().get("hound", {}) or {}).get("exec", {}) or {})
        except Exception:  # a config that cannot be read must not silence the senses
            _EXEC_CFG = {}
    return _EXEC_CFG


def _close(group: dict) -> list[dict]:
    key = group.get("_key", "")
    if key not in KEYS:
        return []
    pid = group.get("pid", "?")
    uid = group.get("uid", "?")
    comm = group.get("comm", "?")
    exe = group.get("exe", "")
    ts = time.strftime("%Y-%m-%dT%H:%M:%S%z", time.localtime(group.get("_epoch", time.time())))
    findings = []
    cfg_exec = _exec_cfg()

    if key == "ymir-exec":
        argv = group.get("_argv") or [exe or comm]
        binary = exe or (argv[0] if argv else "")
        if _is_throwaway(binary):
            global THROWAWAY_COUNT
            THROWAWAY_COUNT += 1
            return findings
        first_seen = binary not in _seen_binaries()
        # THE EXEC POLICY (2026-10-31). Recording EVERY execve made the log a copy of the
        # process table: measured on this box, ~17,000 execs a minute, 5 MB of findings every
        # two minutes, 3,960 rotated files and 20 GB — and a hound at 27% of a core just
        # writing and reading its own noise. The guardian's question is not "what ran" (the
        # box already knows), it is "what ran that is NEW", so only a first-seen binary is
        # recorded by default. `hound.exec_mode` makes the widening a declared decision:
        #   first_seen (default) · all · none
        mode = str(cfg_exec.get("mode", "first_seen") or "first_seen")
        if first_seen:
            _remember_binary(exe or (argv[0] if argv else ""))
        if mode == "none" or (mode == "first_seen" and not first_seen):
            return findings
        findings.append({
            "ts": ts, "sense": "audit", "kind": "exec", "pid": pid, "uid": uid, "comm": comm,
            "exe": exe, "target": redact.redact_path(exe or (argv[0] if argv else "")),
            "argv": redact.redact_argv([a for a in argv if a]),
            "first_seen": first_seen,
        })
    elif key == "ymir-sensitive":
        for path in group.get("_paths") or [""]:
            findings.append({
                "ts": ts, "sense": "audit", "kind": "sensitive_open", "pid": pid, "uid": uid,
                "comm": comm, "exe": exe, "target": redact.redact_path(path),
                "op": group.get("a1", ""),
            })
    elif key in ("ymir-identity", "ymir-persist"):
        for path in group.get("_paths") or [""]:
            findings.append({
                "ts": ts, "sense": "audit", "kind": "file_change", "class": key.split("-", 1)[1],
                "pid": pid, "uid": uid, "comm": comm, "exe": exe,
                "target": redact.redact_path(path), "op": group.get("a1", ""),
            })
    elif key == "ymir-browserkill":
        findings.append({
            "ts": ts, "sense": "audit", "kind": "kill", "pid": pid, "uid": uid, "comm": comm,
            "signal": _hex(group.get("a1", "0")), "target_pid": _hex(group.get("a0", "0")),
        })
    return findings


def _hex(value: str) -> str:
    try:
        return str(int(value, 16))
    except (TypeError, ValueError):
        return str(value)


def _seen_path() -> str:
    return os.path.join(common.state_dir(), "exec_seen.txt")


# THE SEEN LIST LIVES IN MEMORY (2026-12-03). `_close` read the whole exec_seen.txt into a new set for
# EVERY exec: measured on a dev box, 5,207 lines and 544 KB re-read per execve, so a fork storm of ~1,400
# execs a second made the hound burn half a core (4 days 22 hours of CPU in 9 days). It is now read ONCE
# per process and grown in memory as `_remember_binary` appends. `_SEEN_READS` counts the reads (the test).
_SEEN: set[str] | None = None
_SEEN_READS = 0

# THROWAWAY BINARIES ARE NOT NEW PROGRAMS (2026-12-03). 3,834 of those 5,207 lines were build and test
# artefacts (cargo's target/…/build/…/out/it-…, /tmp/rustdoctest…/rust_out): every build added more. A
# path matching `hound.exec.throwaway` (fnmatch patterns; `*` crosses `/`) is counted, never stored and
# never reported one by one. The count rides the heartbeat line (`throwaway_execs`).
THROWAWAY_DEFAULT = (
    "*/target/debug/*", "*/target/release/*", "*/target/*/debug/*", "*/target/*/release/*",
    "*/rustdoctest*", "*/.cargo-target/*",
)
THROWAWAY_COUNT = 0


def _throwaway_patterns() -> tuple[str, ...]:
    pats = _exec_cfg().get("throwaway")
    if pats is None:
        return THROWAWAY_DEFAULT
    return tuple(str(p) for p in (pats or []) if p)


def _is_throwaway(path: str) -> bool:
    return bool(path) and any(fnmatch.fnmatchcase(path, p) for p in _throwaway_patterns())


def _seen_binaries() -> set[str]:
    global _SEEN, _SEEN_READS
    if _SEEN is None:
        _SEEN_READS += 1
        try:
            with open(_seen_path()) as handle:
                _SEEN = {s for s in (line.strip() for line in handle) if s and not _is_throwaway(s)}
        except OSError:
            _SEEN = set()
    return _SEEN


def _remember_binary(path: str) -> None:
    if not path:
        return
    _seen_binaries().add(path)
    try:
        os.makedirs(common.state_dir(), exist_ok=True)
        with open(_seen_path(), "a") as handle:
            handle.write(path + "\n")
    except OSError:
        pass


class Pulse:
    """The hound's own pulse and its second sense, run on EVERY tick of the follow loop.

    Liveness is not a finding (2026-11-20, plan 337). The heartbeat used to be written only
    inside the findings sink, and `follow_audit` never returns — so on a quiet box (no
    `key="ymir-` records) the hound stayed alive and wrote its last heartbeat at start-up,
    and housewatch called a quiet hour a dead guardian. The listener snapshot had the same
    fault: it ran between `follow_audit` calls, which is to say once. Both now have their
    own schedule here, independent of what the audit log carries.
    """

    def __init__(self, sink, state: str, heartbeat_seconds: float = 60.0,
                 poll_seconds: float = 60.0, snapshot=None, clock=time.time,
                 house=None, house_seconds: float = 300.0):
        self.sink = sink
        self.state = state
        self.heartbeat_seconds = max(float(heartbeat_seconds or 0), 0.0)
        self.poll_seconds = max(float(poll_seconds or 0), 0.0)
        self.snapshot = snapshot if snapshot is not None else snapshot_listeners
        self.clock = clock
        self.last_beat = float("-inf")
        self.last_poll = float("-inf")
        self.seen: set[str] = set()
        self.house = house
        self.house_seconds = max(float(house_seconds or 0), 0.0)
        self.last_house = float("-inf")
        self.house_seen: set[tuple] = set()

    def beat(self) -> None:
        try:
            common.heartbeat(self.state)
            # the build and test artefacts skipped since start (counted, never stored one by one)
            with open(os.path.join(self.state, "hound.throwaway_execs"), "w") as handle:
                handle.write(f"{THROWAWAY_COUNT}\n")
        except OSError:
            pass  # a heartbeat that cannot be written must not stop the senses
        self.last_beat = self.clock()

    def poll(self) -> None:
        rows = []
        for row in self.snapshot():
            fingerprint = common.emit({k: row.get(k) for k in ("kind", "comm", "addr", "peer", "pid")})
            if fingerprint in self.seen:
                continue
            self.seen.add(fingerprint)
            rows.append(row)
        if rows:
            self.sink(rows)
        self.last_poll = self.clock()

    def watch_house(self) -> None:
        """The disk and the containers (plan 337). A finding is said once while it stands."""
        try:
            rows = self.house()
        except Exception as exc:  # a probe that fails must not stop the senses
            print(f"garmr: the house probe failed: {exc}", file=sys.stderr)
            rows = []
        keys = {(r["kind"], r.get("target"), r.get("level"), r.get("ts")): r for r in rows}
        fresh = [r for k, r in keys.items() if k not in self.house_seen]
        self.house_seen = set(keys)
        if fresh:
            self.sink(fresh)
        self.last_house = self.clock()

    def __call__(self) -> None:
        now = self.clock()
        if self.house and now - self.last_house >= self.house_seconds:
            self.watch_house()
        if now - self.last_poll >= self.poll_seconds:
            self.poll()
        if now - self.last_beat >= self.heartbeat_seconds:
            self.beat()


def follow_audit(path: str, on_findings, on_tick=None, max_ticks: int | None = None) -> None:
    """Tail the audit log and survive its rotation.

    `on_tick` is called once per tick whatever the log carried — that is where the
    heartbeat and the listener snapshot live, so a quiet log never silences them.
    `max_ticks` bounds the loop (tests); None follows for ever.

    auditd's log is logrotate'd. A process that opens it once keeps reading the OLD
    inode for ever and goes quietly blind — measured here: the hound sat on
    audit.log.2 while audit.log filled. So the inode is compared on every pass and
    the file is reopened when it changes; a fresh file is read from its start.
    """
    handle = None
    inode = None
    group: dict = {}
    state: dict = {}
    cfg = _hound_cfg()
    ticks = 0

    def tick_done() -> bool:
        nonlocal ticks
        if on_tick is not None:
            on_tick()
        ticks += 1
        return max_ticks is not None and ticks >= max_ticks

    while True:
        if not os.path.exists(path):
            if tick_done():
                return
            time.sleep(min(5.0, float(cfg.get("tick_seconds", 1.0) or 1.0) * 5))
            continue
        try:
            stat = os.stat(path)
        except OSError:
            if tick_done():
                return
            time.sleep(1)
            continue
        if handle is None or inode != stat.st_ino:
            if handle:
                handle.close()
                group = {}
            handle = open(path, "r", errors="replace")
            inode = stat.st_ino
            if inode and os.path.getsize(path) == 0:
                pass
            else:
                handle.seek(0)
        # ── PRODUCTION BUDGET (2026-10-31) ────────────────────────────────────────────────
        # A tailer that reads as fast as the writer writes is not a guardian, it is a second
        # load. The audit log on this box carries ~17,000 records a minute; a reader must have a
        # DECLARED budget, so a flood degrades FRESHNESS and never the machine — and it must say
        # when it is behind instead of going quietly stale (the failure this house has paid for).
        #
        #   max_lines_per_tick  bounded work, so CPU is a function of policy, not of traffic
        #   tick_seconds        the floor between batches
        #   lag_alert_bytes     past this backlog, one finding says "the senses are behind"
        budget = int(cfg.get("max_lines_per_tick", 4000) or 0)
        tick = float(cfg.get("tick_seconds", 1.0) or 1.0)
        lag_alert = int(cfg.get("lag_alert_bytes", 8 * 1024 * 1024) or 0)
        lines = 0
        while budget <= 0 or lines < budget:
            line = handle.readline()
            if not line:
                break
            lines += 1
            # Cheap key test BEFORE any regex: a record this hound wants carries its key as
            # `key="ymir-…"` on the line. Everything else is somebody else's audit traffic —
            # except the companion records (PATH, EXECVE, PROCTITLE, CWD) of an open group,
            # which carry no key of their own but share its audit id (P-0164).
            if 'key="ymir-' not in line:
                if not group:
                    continue
                _m = MSG.search(line)
                if not _m or _m.group(2) != group.get("_id"):
                    continue
            group, emitted = parse_audit_line(line, group)
            if emitted:
                on_findings(emitted)
        if not line:
            if group:
                on_findings(_close(group))
                group = {}
        try:
            backlog = os.path.getsize(path) - handle.tell()
        except OSError:
            backlog = 0
        if lag_alert and backlog > lag_alert and not state.get("lagged"):
            state["lagged"] = True
            on_findings([{"ts": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "sense": "hound",
                          "kind": "lag", "comm": "hound", "target": path, "backlog_bytes": backlog,
                          "note": "the audit log is outrunning the budget — raise max_lines_per_tick or narrow the audit rules"}])
        elif state.get("lagged") and backlog <= lag_alert:
            state["lagged"] = False
        if tick_done():
            if handle:
                handle.close()
            return
        time.sleep(tick)


def read_audit_once(path: str) -> list[dict]:
    findings: list[dict] = []
    group: dict = {}
    if not os.path.exists(path):
        return findings
    with open(path, "r", errors="replace") as handle:
        for line in handle:
            # FAST PATH (2026-10-31). auditd writes ~17,000 execve records a minute on this box;
            # a record carries its Garmr key as `key="ymir-…"` on the same line, so a line that
            # mentions no `ymir-` key at all cannot be one this hound wants. Skipping those
            # before the field regex is the difference between parsing 17,000 lines a minute and
            # parsing the few hundred that matter — the guardian's cost, not its evidence.
            if "ymir-" not in line:
                if not group:
                    continue
                # PATH/EXECVE/PROCTITLE/CWD records of the open group carry no key (P-0164).
                _m = MSG.search(line)
                if not _m or _m.group(2) != group.get("_id"):
                    continue
            group, emitted = parse_audit_line(line, group)
            if emitted:
                findings.extend(emitted)
    if group:
        findings.extend(_close(group))
    return findings


def snapshot_listeners() -> list[dict]:
    """Listening sockets and established peers, with the owning process where visible."""
    findings: list[dict] = []
    try:
        out = subprocess.run(["ss", "-Htulpn"], capture_output=True, text=True, timeout=10).stdout
    except Exception:
        return findings
    stamp = common.now_iso()
    for line in out.splitlines():
        parts = line.split()
        if len(parts) < 5:
            continue
        proto, _state, _recv, _send, local = parts[0], parts[1], parts[2], parts[3], parts[4]
        peer = parts[5] if len(parts) > 5 else ""
        proc = ""
        comm = "?"
        pid = "?"
        match = re.search(r'users:\(\("([^"]+)",pid=(\d+)', line)
        if match:
            comm, pid = match.group(1), match.group(2)
        if proto.startswith("udp"):
            continue
        if peer and peer not in ("0.0.0.0:*", "[::]:*", "*:*"):
            findings.append({"ts": stamp, "sense": "ss", "kind": "egress", "pid": pid,
                             "comm": comm, "peer": peer, "local": local, "proto": proto})
        else:
            findings.append({"ts": stamp, "sense": "ss", "kind": "listener", "pid": pid,
                             "comm": comm, "addr": local, "proto": proto})
    return findings


def house_findings() -> list[dict]:
    """house_probe.py's findings, plus what Eir's restart could not mend."""
    ward = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    if ward not in sys.path:
        sys.path.insert(0, ward)
    import house_probe
    rows = house_probe.probe()
    try:
        with open(os.path.join(common.state_dir(), "mend.jsonl")) as handle:
            recent = time.time() - 3600
            if os.fstat(handle.fileno()).st_mtime >= recent:
                rows += [json.loads(line) for line in handle.read().splitlines()[-20:] if line.strip()]
    except (OSError, ValueError):
        pass
    return rows


def main() -> int:
    parser = argparse.ArgumentParser(description="Garmr's senses")
    parser.add_argument("--once", action="store_true")
    parser.add_argument("--audit-file")
    parser.add_argument("--listeners", action="store_true")
    parser.add_argument("--stdout", action="store_true", help="print findings instead of writing")
    args = parser.parse_args()

    cfg = common.load_config()
    target = cfg["hound"]["findings"]
    # ── what is KEPT LONG, what is ROTATED, and what is only COUNTED ────────────────
    # The Allfather's question, 2026-10-31: "keep garms findings relevant and store the
    # needed and get rid of the un needed". Three classes, three policies, all declared in
    # config/guardian.yaml:
    #
    #   SECURITY  (kill · sensitive_open · file_change · listener · egress) — rare and the
    #             reason the guardian exists. Written ALSO to the kept trace, which is rotated
    #             by size and never pruned to zero. This is the evidence shelf.
    #   NOVELTY   (exec of a binary never seen here) — the "new software appeared" signal.
    #             Lives in the live trace only: relevant for weeks, not for ever.
    #   VOLUME    (repeats of the same kind+target+comm inside `dedupe_seconds`) — collapsed
    #             into one `rollup` row that carries a COUNT instead of thousands of rows.
    #
    # Nothing security-relevant is ever dropped for being old (Rule 06/11 apply to the kept
    # trace); nothing noisy is ever stored a second time.
    SECURITY_KINDS = {"kill", "sensitive_open", "file_change", "listener", "egress"}
    kept_path = cfg["hound"].get("kept_findings") or "/var/log/ymir/garmr/kept.jsonl"
    dedupe_seconds = int(cfg["hound"].get("dedupe_seconds", 300) or 0)
    seen_recent: dict[str, float] = {}

    def split(rows: list[dict]) -> list[dict]:
        """Return the rows to append to the live trace, folding repeats into one counted row."""
        if not dedupe_seconds:
            return rows
        out, folded = [], {}
        now = time.time()
        for row in rows:
            # SECURITY ROWS ARE NEVER FOLDED (found 2026-10-31, minutes after the dedupe landed):
            # a kill collapsed into a "1 repeat(s) folded" rollup row loses the very field that makes
            # it evidence — the pid that was signalled. Volume may be counted; evidence may not.
            if row.get("kind") in SECURITY_KINDS:
                out.append(row)
                continue
            key = "|".join(str(row.get(k, "")) for k in ("kind", "target", "comm"))
            last = seen_recent.get(key)
            if last is not None and now - last < dedupe_seconds:
                folded[key] = folded.get(key, 0) + 1
                continue
            seen_recent[key] = now
            out.append(row)
        for key, count in folded.items():
            kind, target, comm = (key.split("|") + ["", "", ""])[:3]
            out.append({"ts": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "sense": "rollup",
                        "kind": kind, "comm": comm, "target": target, "repeat": count,
                        "note": f"{count} repeat(s) folded inside {dedupe_seconds}s"})
        return out

    if args.stdout:
        sink = lambda rows: [print(common.emit(r)) for r in rows]  # noqa: E731
    else:
        def sink(rows):
            rows = split(rows)
            for path, keep_key in ((target, "keep_rotations"), (kept_path, "keep_kept_rotations")):
                passive = (rows if path == target else [r for r in rows if r.get("kind") in SECURITY_KINDS])
                if path != target and not passive:
                    continue
                common.rotate(path, int(cfg["hound"].get("max_bytes", 0) or 0))
                retired = common.prune_rotations(path, int(cfg["hound"].get(keep_key, 0) or 0))
                if retired:
                    print(f"garmr: retention retired {retired} rotated file(s) of {os.path.basename(path)}", file=sys.stderr)
                common.append_findings(path, passive)
            try:
                common.heartbeat(common.state_dir())
            except OSError:
                pass  # a heartbeat that cannot be written must not stop the senses

    if args.listeners:
        snapshot = snapshot_listeners()
        sink(snapshot)
        print(f"garmr: {len(snapshot)} socket observations", file=sys.stderr)
        return 0

    audit_path = args.audit_file or cfg["hound"]["audit_log"]
    if args.once or args.audit_file:
        sink(read_audit_once(audit_path))
        sink(snapshot_listeners())
        return 0

    poll = int(cfg["hound"].get("poll_seconds", 60))
    # OFF is a standing word: a service started by hand, or raised by a stray
    # `systemctl start`, must not quietly begin watching behind it.
    if common.is_off():
        print("garmr: the hound is OFF at the Allfather's word — nothing watched "
              "(bin/ward/garmr.sh on)", file=sys.stderr)
        return 0
    # The pulse (2026-11-20): the heartbeat and the listener snapshot run on every tick of
    # the follow loop, on their own clocks — never only when the audit log has a finding.
    pulse = Pulse(sink, common.state_dir(),
                  heartbeat_seconds=float(cfg["hound"].get("heartbeat_seconds", 60) or 60),
                  poll_seconds=poll,
                  house=house_findings,
                  house_seconds=float(cfg["house"].get("poll_seconds", 300) or 300))
    while True:
        follow_audit(audit_path, sink, on_tick=pulse)


if __name__ == "__main__":
    sys.exit(main())
