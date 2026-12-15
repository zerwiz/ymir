#!/usr/bin/env python3
"""rules.py — the judgement, deterministic and first (plan 98 §4.2).

A rule is a sentence with an allow-list. A model is never asked what severity a
fact is: the fact arrives with its severity, because the rule that saw it decided.
The template is the answer; a reasoner may only write the paragraph beneath it.

Severities: INFO · MEDIUM · HIGH · CRITICAL.
INFO means "recorded, not worth waking anyone" — it is still written, because a
suppressed line is how a later incident is explained.
"""
from __future__ import annotations

ORDER = {"INFO": 0, "MEDIUM": 1, "HIGH": 2, "CRITICAL": 3}


# the disk and the containers (plan 337): house_probe.py measures, these rules judge
HOUSE = {
    "disk_low": ("MEDIUM", "the disk is filling"),
    "disk_alloc": ("CRITICAL", "btrfs has nothing left to allocate — writes are about to fail"),
    "container_unhealthy": ("HIGH", "a container is unhealthy"),
    "container_dns": ("HIGH", "a container cannot find its siblings"),
    "container_error_loop": ("HIGH", "a container repeats one error"),
    "mend_failed": ("HIGH", "a restart did not mend a container"),
    "container_stray": ("MEDIUM", "a container raised from a worktree or scratch folder"),
    "container_duplicate": ("MEDIUM", "two containers of one service"),
    "container_dead_pile": ("MEDIUM", "stopped containers are piling up"),
    "container_unowned": ("INFO", "a running container nobody owns"),
}


def _in_any(path: str, prefixes: list[str]) -> bool:
    return any(path.startswith(prefix) for prefix in prefixes)


def _port_of(addr: str) -> int:
    try:
        return int(addr.rsplit(":", 1)[1])
    except Exception:
        return 0


def evaluate(finding: dict, cfg: dict) -> dict:
    """finding -> {severity, title, line, suppress}. Pure: no I/O, no model."""
    allow = cfg.get("allow", {})
    kind = finding.get("kind", "unknown")
    # the program's name: the record's comm, else the file it ran from; "?" only when the record has neither
    comm = (finding.get("comm") or "").strip()
    if comm in ("", "?"):
        comm = str(finding.get("exe") or "").rsplit("/", 1)[-1] or "?"
    pid = finding.get("pid") or "?"
    uid = finding.get("uid") or "?"
    ts = finding.get("ts") or "?"
    target = finding.get("target") or ""

    if kind == "sensitive_open":
        readers = {r.lower() for r in allow.get("sensitive_readers", [])}
        if comm.lower() in readers:
            return _out("INFO", "sensitive path read by an allow-listed reader",
                        f"INFO: {comm} (pid {pid}) read {target} at {ts}", suppress=True)
        # a record with no path names no file: it cannot claim a protected one was opened (as the identity watch below)
        if not str(target).strip():
            return _out("HIGH", "a sensitive watch fired with no file named",
                        f"HIGH: {comm} (pid {pid}, uid {uid}) matched the sensitive watch at {ts} with no path in the record — no file is named",
                        suppress=False)
        return _out("CRITICAL", "sensitive path opened by a stranger",
                    f"CRITICAL: {comm} (pid {pid}, uid {uid}) opened protected {target} at {ts} — not on the allow-list",
                    suppress=False)

    if kind == "exec":
        path = finding.get("exe") or ""
        writable = allow.get("writable_dirs", [])
        expected = allow.get("program_dirs", [])
        if path and _in_any(path, writable):
            return _out("HIGH", "a program ran from a writable place",
                        f"HIGH: {comm} (pid {pid}, uid {uid}) executed {target} from a writable path at {ts}",
                        suppress=False)
        if path and _in_any(path, expected):
            return _out("INFO", "expected program executed",
                        f"INFO: {comm} (pid {pid}) executed {target} at {ts}", suppress=True)
        return _out("MEDIUM", "a program ran from an unusual place",
                    f"MEDIUM: {comm} (pid {pid}, uid {uid}) executed {target} at {ts}", suppress=False)

    if kind == "listener":
        addr = str(finding.get("addr") or "")
        port = _port_of(addr)
        known = {int(p) for p in allow.get("listen_ports", [])}
        if port in known:
            return _out("INFO", "known listener",
                        f"INFO: {comm} (pid {pid}) listens on {addr}", suppress=True)
        # A loopback-only listener is not a door off this machine; short-lived
        # loopback ports from editors, sandboxes and tests are noise, not a page
        # (plan 430). A listener on any other address is still HIGH.
        host = addr.rsplit(":", 1)[0].strip("[]")
        if host == "localhost" or host.startswith("127.") or host == "::1":
            return _out("INFO", "a loopback listener",
                        f"INFO: {comm} (pid {pid}) listens on {addr} (loopback only)", suppress=True)
        return _out("HIGH", "a new listener appeared",
                    f"HIGH: {comm} (pid {pid}) is listening on {addr} at {ts}", suppress=False)

    if kind == "egress":
        peer = (finding.get("peer") or "").split(":")[0]
        hosts = {h.lower() for h in allow.get("peer_hosts", [])}
        if peer in hosts or peer.startswith("100.") or peer.startswith("192.168.") or peer.startswith("10."):
            return _out("INFO", "expected peer", f"INFO: {comm} (pid {pid}) → {finding.get('peer')}", suppress=True)
        return _out("MEDIUM", "a connection to an unlisted host",
                    f"MEDIUM: {comm} (pid {pid}, uid {uid}) connected to {finding.get('peer')} at {ts}", suppress=False)

    if kind == "file_change":
        what = finding.get("class", "")
        if what == "identity":
            # A RECORD WITH NO PATH IS NOT A CHANGED FILE (2026-11-20). Measured on this machine: the
            # identity watch fired every 15-30 minutes with `changed  at` — an empty target — and each
            # one was announced as "passwd, shadow, sudoers or an authorised key". Nothing had named a
            # file, so nothing knew what changed: the record matched the KEY, not a path. A CRITICAL that
            # cannot say what changed teaches the operator to ignore the one alarm that must never be
            # ignored, so an unnamed target is reported as what it is — HIGH, with no claim about which
            # file moved.
            if not str(target).strip():
                return _out("HIGH", "an identity watch fired with no file named",
                            f"HIGH: {comm} (pid {pid}, uid {uid}) matched the identity watch at {ts} with no path in the record — no file is named, so read this as a watch to check, not as a change to passwd, shadow, sudoers or a key",
                            suppress=False)
            return _out("CRITICAL", "an identity or privilege file changed",
                        f"CRITICAL: {comm} (pid {pid}, uid {uid}) changed {target} at {ts} — passwd, shadow, sudoers or an authorised key",
                        suppress=False)
        return _out("HIGH", "a persistence surface changed",
                    f"HIGH: {comm} (pid {pid}, uid {uid}) changed {target} at {ts} — a unit, a cron row or an autostart entry",
                    suppress=False)

    if kind == "kill":
        return _out("INFO", "a signal was sent",
                    f"INFO: {comm} (pid {pid}) sent signal {finding.get('signal')} to pid {finding.get('target_pid')} at {ts}",
                    suppress=False)

    if kind in HOUSE:
        severity, title = HOUSE[kind]
        if kind == "disk_low" and finding.get("level") == "stop":
            severity = "HIGH"
        return _out(severity, title, f"{severity}: {title} — {target}: {finding.get('detail', '')}", suppress=False)

    return _out("MEDIUM", "an unclassified observation",
                f"MEDIUM: {comm} (pid {pid}) — {kind} at {ts}", suppress=False)


def _out(severity: str, title: str, line: str, suppress: bool) -> dict:
    return {"severity": severity, "title": title, "line": line, "suppress": suppress}


def worst(*severities: str) -> str:
    return max(severities, key=lambda s: ORDER.get(s, 0), default="INFO")
