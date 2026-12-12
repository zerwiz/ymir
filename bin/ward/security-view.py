#!/usr/bin/env python3
# defaults-guard: prose-only — $YMIR_HOME appears here only in help, messages or fixtures; nothing here resolves the home
"""security-view.py — the security scan: what the ward already measures, on one page per seat (plan 259 §15.8).

It is a VIEW, never a second scanner. It reads, in this order:

    audit       bin/ward/security-audit.sh check      the doors this machine exposes, measured now
    verdr       <home>/hodd/memory/ward/*.md          Vörðr's newest standing report: its checks, and its age
    host-watch  <home>/state/ward/host-watch.*        the cyclic look: is it fresh, did a door file change
    box-watch   bin/ward/box-watch.py read --json     the machine's own pressure, with the culprit's stop command
    himinbjorg  127.0.0.1:3896/doors/{services,tunnels,host}   the watchtower's doors, when it is running here

and answers each finding with its severity, the file or port, the remedy in words, the command that mends it (when one
command does) and the command that looks closer. It changes nothing: a mend is the operator's decision
(bin/ward/harden.sh holds the house's mends).

    security-view.py [read] [--json] [--fleet]

--fleet adds every other seat of the fleet registry, asked over ssh for the same view (a seat that cannot be asked is
a row that says so). Exit: 0 nothing HIGH or CRITICAL · 1 a HIGH or CRITICAL finding · 2 usage.

Test seams (with scanlib's): SECURITY_VIEW_AUDIT (a file holding security-audit's output, instead of running it),
SECURITY_VIEW_BOX (box-watch's JSON), SECURITY_VIEW_TOWER (a base URL; "off" skips the tower).
"""
# card:
#   id: security-view
#   does: show the ward's findings per seat with severity, file or port, and the command that mends each
#   when: is this machine secure; what does the ward say; which door is open and how do I close it
#   run: bin/ward/security-view.py read --json
#   effect: read, network
#   test: bin/ward/tests/test_security_view.sh
#   reason: the audit, Vörðr, host-watch, box-watch and the watchtower each speak alone; nothing put them on one page with the mend
# end card
from __future__ import annotations

import json
import os
import re
import sys
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import scanlib as S  # noqa: E402

VERSION = "1.0.0"
ROW = re.compile(r'^\s*"(CRITICAL|HIGH|MEDIUM|LOW|INFO)","(.*)"\s*$')
NOTE_ROW = re.compile(r'^\s*"([0-9]+)","(.*?)","(.*)"\s*$')
PORT = re.compile(r":([0-9]{1,5})\b")

# The audit's remedies are prose; where one house command mends (or plans the mend of) a finding, it is named here.
# Keyed by the audit's own `what` text, so a new finding with no row here still shows, with its remedy in words.
MENDS = {
    "sshd accepts PASSWORDS": ("bin/ward/harden.sh apply --sshd", "bin/ward/harden.sh plan"),
    "a plaintext secret is group/world readable": ("bin/ward/harden.sh apply --ssh-keys-perm", "ls -l \"$YMIR_HOME/hodd/secrets\""),
    "ssh answers the whole network": ("", "bin/ward/harden.sh plan"),
    "the control plane is on every interface": ("", "bin/ward/harden.sh plan"),
    "a port is allowed from ANY address": ("", "sudo ufw status numbered"),
    "the firewall's default policy is not DROP": ("sudoedit /etc/default/ufw", "grep DEFAULT_INPUT /etc/default/ufw"),
    "a tailnet door answers without a token": ("bin/fleet/fleet-ensure.sh doors --fix", "tailscale serve status"),
    "a tailnet door could not be asked for a token": ("", "tailscale serve status"),
    "nothing watches this host": ("bin/ward/host-watch.sh run", "bin/ward/host-watch.sh status"),
    "the sshd password policy is at its default": ("", "sudo bin/ward/security-audit.sh"),
    "no ssh key is authorized": ("", "cat ~/.ssh/authorized_keys"),
    "a tunnel is configured but not answering": ("", "cloudflared tunnel list"),
    "a public tunnel is configured": ("", "cloudflared tunnel list"),
    "a PUBLIC tunnel answers without a login": ("", "cloudflared tunnel list"),
    "a PUBLIC tunnel publishes an ssh door": ("", "cloudflared tunnel list"),
    "an SMB share is open to guests and writable": ("", "testparm -s"),
    "an SMB share is open to guests": ("", "testparm -s"),
}


def where_of(what: str, detail: str) -> str:
    m = PORT.search(detail)
    if "secret" in what:
        return detail.split(" mode ")[0]
    if detail.startswith("https://"):
        return detail.split(" ")[0]
    return f"port {m.group(1)}" if m else ""


def look_for_port(where: str) -> str:
    return f"ss -tlnp 'sport = :{where[5:]}'" if where.startswith("port ") else ""


def read_audit() -> tuple[dict, list[dict]]:
    fixture = os.environ.get("SECURITY_VIEW_AUDIT")
    road = "bin/ward/security-audit.sh check"
    if fixture:
        try:
            text, rc = Path(fixture).read_text(encoding="utf-8"), 0
        except OSError:
            return S.source("audit", "down", road, f"the fixture {fixture} is unreadable"), []
    else:
        rc, text = S.run(["bash", str(S.HERE / "security-audit.sh"), "check"], timeout=120)
    if rc not in (0, 1) or "security-audit" not in text:
        return S.source("audit", "down", road, f"the audit gave no report (exit {rc})"), []
    out, notes = [], False
    for line in text.splitlines():
        if line.startswith("security-audit-notes"):
            notes = True
            continue
        if notes:
            m = NOTE_ROW.match(line)
            if m:
                port, proc, why = m.groups()
                out.append(S.finding("INFO", "audit", "a wide bind you declared", f"port {port}",
                                     f"{proc + ': ' if proc else ''}{why}", "declared in config/declared-ports.txt",
                                     "", f"ss -tlnp 'sport = :{port}'"))
            continue
        m = ROW.match(line)
        if not m:
            continue
        sev, rest = m.groups()
        parts = rest.split('","', 2)
        while len(parts) < 3:
            parts.append("")
        what, detail, remedy = parts
        if sev == "none" or not what:
            continue
        where = where_of(what, detail)
        mend, look = MENDS.get(what, ("", ""))
        if not mend:
            found = re.search(r"\((bin/[^)]+)\)", remedy) or re.search(r"(bin/\S+\.sh(?: [a-z-]+)*)", remedy)
            mend = found.group(1) if found and "plan" not in found.group(1) else ""
        out.append(S.finding(sev, "audit", what, where, detail, remedy, mend, look or look_for_port(where)))
    return S.source("audit", "live", road), out


def newest_report(ward: Path) -> Path | None:
    reports = [p for p in ward.glob("*.md") if re.match(r"^\d{4}-\d{2}-\d{2}(T\d{6}Z)?\.md$", p.name)]
    return max(reports, key=lambda p: p.stat().st_mtime) if reports else None


def read_verdr(home: Path | None) -> tuple[dict, list[dict]]:
    road = "bin/ward/verdr.sh last"
    if home is None:
        return S.source("verdr", "not-set", road, "no home is set (YMIR_HOME), so there is no report to read"), []
    report = newest_report(home / "hodd" / "memory" / "ward")
    if report is None:
        return (S.source("verdr", "not-set", road, "Vörðr has written no report yet"),
                [S.finding("LOW", "verdr", "the warden has never written a standing report", "", "",
                           "write one", "bin/ward/verdr.sh report --no-alert", road)])
    age = S.now() - report.stat().st_mtime
    out: list[dict] = []
    for line in report.read_text(encoding="utf-8", errors="replace").splitlines():
        m = re.match(r'^\s*"(clock|the well|the gate wards|the register of doors)","(.*)"\s*$', line)
        if m and not m.group(2).startswith("ok"):
            check, state = m.groups()
            mend = {"clock": "timedatectl set-ntp true", "the well": "bin/records/well-guard.sh check",
                    "the gate wards": "bin/gates/guards.sh",
                    "the register of doors": "bin/ward/services-register.sh check --measure"}[check]
            out.append(S.finding("MEDIUM", "verdr", f"Vörðr: {check} is not right", report.name, state,
                                 "read the report, then mend the check it names", "", mend))
    days = int(age // 86400)
    if days >= 7:
        out.append(S.finding("LOW", "verdr", f"the warden's standing report is {days} days old", report.name, "",
                             "write a fresh one", "bin/ward/verdr.sh report --no-alert", road))
    return S.source("verdr", "cached", road, f"newest report {report.name}", age), out


def read_host_watch(home: Path | None) -> tuple[dict, list[dict]]:
    road = "bin/ward/host-watch.sh status"
    if home is None:
        return S.source("host-watch", "not-set", road, "no home is set (YMIR_HOME)"), []
    ward = Path(os.environ.get("YMIR_STATE_DIR") or home / "state") / "ward"
    beat, log = ward / "host-watch.last", ward / "host-watch.log"
    if not beat.is_file():
        return (S.source("host-watch", "not-set", road, "the host watch has never looked at this machine"),
                [S.finding("MEDIUM", "host-watch", "nothing has looked at this host on a cycle", "", "",
                           "take one look now, then give it a timer", "bin/ward/host-watch.sh run", road)])
    age = S.now() - beat.stat().st_mtime
    out: list[dict] = []
    if age > 26 * 3600:
        out.append(S.finding("MEDIUM", "host-watch", f"the host watch is {int(age // 3600)} h stale", str(beat.name),
                             "", "take one look now", "bin/ward/host-watch.sh run", road))
    blocks = log.read_text(encoding="utf-8", errors="replace").split("\n### ") if log.is_file() else []

    def hashes(block: str) -> dict:
        part = block.split("door hashes:")[-1] if "door hashes:" in block else ""
        rows = {}
        for ln in part.splitlines():
            bits = ln.split()
            if len(bits) == 2 and len(bits[0]) == 64:
                rows[bits[1]] = bits[0]
        return rows

    if len(blocks) >= 2:
        before, after = hashes(blocks[-2]), hashes(blocks[-1])
        for path, digest in after.items():
            if path in before and before[path] != digest:
                out.append(S.finding("HIGH", "host-watch", "a file that decides who may enter has changed",
                                     path, "its hash differs from the look before",
                                     "if you did not change it, read it now", "", f"cat {path}"))
    if blocks:
        m = re.search(r"^world-bound ports: (.*)$", blocks[-1], re.M)
        if m and m.group(1).strip() not in ("", "unmeasured"):
            out.append(S.finding("INFO", "host-watch", "ports bound to every interface", "", m.group(1).strip(),
                                 "the audit judges each one", "", "ss -tlnp"))
    return S.source("host-watch", "cached", road, "", age), out


def read_box() -> tuple[dict, list[dict]]:
    road = "bin/ward/box-watch.py read --json"
    fixture = os.environ.get("SECURITY_VIEW_BOX")
    if fixture:
        try:
            text = Path(fixture).read_text(encoding="utf-8")
        except OSError:
            text = ""
    else:
        _, text = S.run([sys.executable, str(S.HERE / "box-watch.py"), "read", "--json"], timeout=30)
    try:
        red = json.loads(text).get("red") or []
    except ValueError:
        return S.source("box-watch", "down", road, "the box watch gave no reading"), []
    out = []
    for r in red:
        line = str(r.get("line", ""))
        stop = re.search(r"stop it: (.+)$", line)
        pid = re.search(r"\bpid (\d+)", line) or re.search(r"from pid (\d+)", line)
        look = f"ps -o pid,etime,pcpu,rss,cmd -p {pid.group(1)}" if pid else "top -b -n1 | head -20"
        out.append(S.finding("MEDIUM", "box-watch", f"pressure: {r.get('key', '').split(':')[0]}",
                             f"pid {pid.group(1)}" if pid else "", line.split(" stop it:")[0][:400],
                             "the culprit is named; stopping it is your decision",
                             stop.group(1) if stop else "", look))
    return S.source("box-watch", "live", road), out


def installed(app: str) -> bool:
    """The app register's answer (bin/apps/app-path.sh); SECURITY_VIEW_APPS lists the installed apps in a test."""
    if "SECURITY_VIEW_APPS" in os.environ:
        return app in os.environ["SECURITY_VIEW_APPS"].split()
    rc, _ = S.run(["bash", str(S.ROOT / "bin" / "apps" / "app-path.sh"), app], timeout=10)
    return rc == 0


def read_tower() -> tuple[dict, list[dict]]:
    base = os.environ.get("SECURITY_VIEW_TOWER") or f"http://127.0.0.1:{os.environ.get('HIMINBJORG_PORT', '3896')}"
    road = f"Himinbjörg {base}/doors"
    if base == "off":
        return S.source("himinbjorg", "not-set", road, "the tower is not read here"), []
    out: list[dict] = []
    for door in ("services", "tunnels", "host"):
        try:
            with urllib.request.urlopen(f"{base}/doors/{door}", timeout=4) as r:
                doc = json.loads(r.read().decode("utf-8"))
        except Exception as exc:  # noqa: BLE001 — any failure is the same honest answer: the tower did not say
            if door == "services" and not installed("himinbjorg"):
                return S.source("himinbjorg", "not-set", road,
                                "the watchtower is not installed on this seat (bin/apps/apps.sh install himinbjorg)"), out
            why = "the watchtower is installed but not answering (systemctl --user status himinbjorg)" \
                if door == "services" else f"the {door} door did not answer: {type(exc).__name__}"
            return S.source("himinbjorg", "down", road, why), out
        for row in doc.get("rows") or []:
            tone = row.get("tone") or ""
            if tone not in ("red", "amber"):
                continue
            act = row.get("act") or {}
            name = str(act.get("id", ""))
            look = {"services": f"systemctl --user status {name}" if name else "",
                    "tunnels": "cloudflared tunnel list", "host": "df -h / && free -h"}[door]
            out.append(S.finding("HIGH" if tone == "red" else "MEDIUM", "himinbjorg", str(row.get("text", "")),
                                 name or door, str(row.get("meta", "")), "the tower names it; the mend is yours",
                                 "", look))
    return S.source("himinbjorg", "live", road), out


def read_view() -> dict:
    home = S.home()
    sources, findings = [], []
    for reader in (read_audit, lambda: read_verdr(home), lambda: read_host_watch(home), read_box, read_tower):
        src, rows = reader()
        sources.append(src)
        findings.extend(rows)
    return S.document("security", sources, findings, version=VERSION)


def main(argv: list[str]) -> int:
    args = [a for a in argv if a != "read"]
    if any(a in ("-h", "--help") for a in args):
        print(__doc__.split("\n\n")[0] + "\n\n    security-view.py [read] [--json] [--fleet]")
        return 0
    if "--version" in args:
        print(VERSION)
        return 0
    unknown = [a for a in args if a not in ("--json", "--fleet")]
    if unknown:
        print(f"error: unknown argument {unknown[0]}\nhelp: security-view.py [read] [--json] [--fleet]", file=sys.stderr)
        return 2
    doc = read_view()
    if "--fleet" in args:
        doc["fleet"] = S.fleet("bin/ward/security-view.py", ["read", "--json"])
    S.emit(doc, "--json" in args)
    every = [doc, *doc.get("fleet", [])]
    return 1 if any(f["severity"] in ("CRITICAL", "HIGH") for d in every for f in d.get("findings", [])) else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
