#!/usr/bin/env python3
"""Proofs for the review queue's facts on every Nornir job (plan 395 item 18, /api/views/loops).

Each row carries last_run, last_fail, exit_code, note, next_run and, with --tail, the last run's own output from this
seat's log. What a seat does not say is "unmeasured", never 0: a dark seat, and a seat whose runtime is too old to
report the exit of a clean run.

    python3 tests/test_nornir_queue.py
"""
import datetime as dt
import json
import os
import subprocess
import sys
import tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
NOW = 1795521600  # 2026-11-24T12:00:00Z, the heart's clock in its cached answer


def main():
    me = os.uname().nodename.split(".")[0]
    # /tmp, never TMPDIR: a seat's TMPDIR lies under …/seats/<id>/, and nornir-cron-start.sh refuses such a state dir
    d = tempfile.mkdtemp(prefix="nornir-queue-", dir="/tmp")
    state = os.path.join(d, "state")
    os.makedirs(os.path.join(state, ".nornir-status"))
    reg = os.path.join(d, "fleet.json")
    json.dump({"hosts": {me: {"roles": ["dev"]}, "hostb": {"roles": ["heart"], "user": "u"},
                         "hostc": {"roles": ["forge"], "dark_since": "2026-10-26"}}}, open(reg, "w"))
    cfg = os.path.join(d, "cron.yaml")
    open(cfg, "w").write("\n".join([
        "08:20 bin/ok.sh",          # ran here, clean            -> exit 0, its own output as the tail
        "08:20 bin/bad.sh",         # ran here, failed rc 2      -> exit 2, the FAIL line in the tail
        "@every:15 bin/tick.sh",    # never ran here             -> exit null, next run now
        "@heart 06:00 bin/a.sh",    # the heart ran it, old runtime with no done column -> exit unmeasured
        "@heart 07:00 bin/b.sh",    # the heart's run failed rc 1                       -> exit 1
        "@forge 01:00 bin/f.sh",    # the forge is dark                                 -> exit unmeasured, no next run
        "@forge 00:30 bin/e.sh",    # the forge is dark, the heart ran it (MOVED)       -> the heart's run and clock
        "",
    ]))
    # this seat's own log, as the runner writes it: two rows started together, each row's output appended as one
    # block just before its done line
    open(os.path.join(state, "cron.log"), "w").write("\n".join([
        "2026-11-24T08:20:00Z cron run: bin/ok.sh",
        "2026-11-24T08:20:00Z cron run: bin/bad.sh",
        "ok line one",
        "ok line two",
        "2026-11-24T08:20:02Z cron done rc=0 2s seat=%s: bin/ok.sh" % me,
        "bad says why",
        "2026-11-24T08:20:03Z cron done rc=2 3s seat=%s: bin/bad.sh" % me,
        "2026-11-24T08:20:03Z cron FAIL rc=2 bin/bad.sh :: bad says why",
        "",
    ]))
    open(os.path.join(state, ".nornir-status", "hostb.txt"), "w").write("\n".join([
        "#state\trunning\t42", f"#now\t{NOW}\t+0000", "#log\t/heart/cron.log",
        "bin/a.sh\t2026-11-24T06:00:01Z\t\t\t",
        "bin/e.sh\t2026-11-24T00:30:01Z\t\t\t\t0",
        "bin/b.sh\t2026-11-24T07:00:01Z\t2026-11-24T07:00:01Z\t1\t", ""]))
    env = dict(os.environ, BROKK_STATE_OVERRIDE=state, YMIR_HOME=d, BROKK_ROLES="dev")
    env.pop("BROKK_MACHINE_STATE_DIR", None)
    out = subprocess.run([sys.executable, os.path.join(ROOT, "bin/time/nornir-status.py"), "--json", "--no-ssh", "--tail", "5",
                          "--config", cfg, "--registry", reg, "--state", state], capture_output=True, text=True, env=env)
    res = json.loads(out.stdout)
    job = {j["cmd"]: j for j in res["jobs"]}

    ok, bad, tick, a, b, f = (job[c] for c in ("bin/ok.sh", "bin/bad.sh", "bin/tick.sh", "bin/a.sh", "bin/b.sh", "bin/f.sh"))
    assert ok["exit_code"] == 0 and ok["last_run"] == "2026-11-24T08:20:00Z", ok
    assert ok["log_tail"] == ["ok line one", "ok line two", "2026-11-24T08:20:02Z cron done rc=0 2s seat=%s: bin/ok.sh" % me], ok["log_tail"]
    assert bad["exit_code"] == 2 and bad["last_fail"], bad
    assert bad["log_tail"][0] == "bad says why" and bad["log_tail"][-1].startswith("2026-11-24T08:20:03Z cron FAIL rc=2 bin/bad.sh"), bad["log_tail"]
    assert "ok line" not in " ".join(bad["log_tail"]), "a row's tail must not carry another row's output"
    assert tick["exit_code"] is None and tick["last_run"] is None and tick["next_run"], tick
    # the local seat's clock is the real one: the next 08:20 is in the future and within a day
    nxt = dt.datetime.strptime(ok["next_run"], "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=dt.timezone.utc).timestamp()
    assert 0 < nxt - dt.datetime.now(dt.timezone.utc).timestamp() <= 86400 + 60, ok["next_run"]
    # the heart: its own clock decides the next run; an old runtime cannot say a clean run's exit
    assert a["next_run"] == "2026-11-25T06:00:00Z", a["next_run"]
    assert a["exit_code"] == "unmeasured" and a["log_tail"] is None and a["log_where"] == "hostb's own log", a
    assert b["exit_code"] == 1 and b["next_run"] == "2026-11-25T07:00:00Z", b
    e = job["bin/e.sh"]
    assert e["status"] == "MOVED" and e["ran_on"] == "hostb" and e["exit_code"] == 0, e
    assert e["last_run"] == "2026-11-24T00:30:01Z" and e["next_run"] == "2026-11-25T00:30:00Z" and e["log_where"] == "hostb's own log", e
    # a dark seat: nothing it did is known
    assert f["exit_code"] == "unmeasured" and f["next_run"] is None, f
    assert not any(j.get("exit_code") == 0 for j in res["jobs"] if j["status"] == "DARK"), "a dark seat never reads exit 0"
    # without --tail the rows stay as they were, plus the facts (the panel and `ymir nornir` keep their shape)
    plain = json.loads(subprocess.run([sys.executable, os.path.join(ROOT, "bin/time/nornir-status.py"), "--json", "--no-ssh",
                                       "--config", cfg, "--registry", reg, "--state", state], capture_output=True, text=True, env=env).stdout)
    assert all("log_tail" not in j and "next_run" in j for j in plain["jobs"])
    print("ok: nornir queue facts — %d jobs" % len(res["jobs"]))


if __name__ == "__main__":
    main()
