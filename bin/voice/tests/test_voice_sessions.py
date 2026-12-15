#!/usr/bin/env python3
"""test_voice_sessions.py — a conversation is kept, listed by date and title, and can be continued (plan 451 part 5).

Everything runs in a throw-away home (YMIR_HOME) and on a loopback toolbox port; no engine, no sound, no real file moves.
  1. KEEP     a conversation is saved with a title (what he first said) and listed newest first.
  2. SAME     saving the same id again REPLACES its record (so a window can save as it goes, and a continued
              conversation extends its own file) — one row in the list, the new turn count.
  3. READ     one conversation comes back with its turns, the last N when asked; an unknown id is no answer.
  4. HTTP     GET /sessions and /sessions/<id>?last=N on the toolbox say the same; POST /session keeps one.
  5. TALK     the arm holder he talks to is kept in the home, refused when unknown, cleared with "", and its brief
              names the seat; each seat has one stable voice and none sounds like Rödd.
"""
import json
import os
import sys
import tempfile
import threading
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
home = tempfile.mkdtemp(prefix="ymir-sessions-test-")
os.makedirs(os.path.join(home, "hodd", "data"))
os.environ.update(YMIR_HOME=home, HOME=home, YMIR_SESSIONS_NO_WELL="1")
with open(os.path.join(home, "hodd", "data", "fleet.json"), "w") as fh:
    json.dump({"hosts": {"whynot": {"user": "u", "tailnet": "t"}, "nidavellir": {"user": "u", "tailnet": "t2"}}}, fh)
sys.path.insert(0, os.path.join(HERE, ".."))
import arm_voice  # noqa: E402
import rodd_talk  # noqa: E402
import voice_tools  # noqa: E402

passed = failed = 0


def check(label, truth, detail=""):
    global passed, failed
    if truth:
        passed += 1
        print(f"  ok   {label}")
    else:
        failed += 1
        print(f"  FAIL {label} {detail}")


def turns(*pairs):
    return [{"who": who, "text": text, "at": "2026-12-15T10:00:00Z"} for who, text in pairs]


first = voice_tools.save_session({"id": "aaa-111", "started": "2026-12-14T08:00:00Z", "ended": "2026-12-14T08:05:00Z",
                                  "turns": turns(("Allfather", "Plan the   voice  fix"), ("Nanna", "Yes, Allfather."))})
voice_tools.save_session({"id": "bbb-222", "started": "2026-12-15T09:00:00Z", "ended": "2026-12-15T09:02:00Z",
                          "turns": turns(("Allfather", "What is on my day?"), ("Nanna", "Three things."))})
listed = voice_tools.list_sessions()
check("KEEP     saved with a title from his first words", first["ok"] and first["title"] == "Plan the voice fix", str(first))
check("KEEP     listed newest first, with date and title",
      [r["id"] for r in listed] == ["bbb-222", "aaa-111"] and listed[0]["title"] == "What is on my day?"
      and listed[0]["date"].startswith("2026-12-15"), str(listed))

again = voice_tools.save_session({"id": "aaa-111", "turns": turns(("Allfather", "Plan the voice fix"), ("Nanna", "Yes."),
                                                                   ("Allfather", "And the phone."), ("Nanna", "Both."))})
listed = voice_tools.list_sessions()
check("SAME     the same id replaces its record: one row, four turns",
      sum(r["id"] == "aaa-111" for r in listed) == 1 and next(r for r in listed if r["id"] == "aaa-111")["turns"] == 4
      and again["file"] == first["file"], str(listed))

read = voice_tools.read_session("aaa-111")
check("READ     its turns come back in order", [t["who"] for t in read["turns"]] == ["Allfather", "Nanna", "Allfather", "Nanna"], str(read))
check("READ     the last two when asked", [t["text"] for t in voice_tools.read_session("aaa-111", 2)["turns"]] == ["And the phone.", "Both."])
check("READ     an unknown id, or a path, is no answer",
      voice_tools.read_session("nope") is None and voice_tools.read_session("../../etc/passwd") is None)
check("KEEP     an empty session is not kept", voice_tools.save_session({"id": "z", "turns": []})["ok"] is False)

# the toolbox, on a loopback port
sys.argv = ["voice-toolbox.py"]
import importlib.util  # noqa: E402
spec = importlib.util.spec_from_file_location("toolbox", os.path.join(HERE, "..", "voice-toolbox.py"))
toolbox = importlib.util.module_from_spec(spec)
spec.loader.exec_module(toolbox)
from http.server import ThreadingHTTPServer  # noqa: E402
server = ThreadingHTTPServer(("127.0.0.1", 0), toolbox.Handler)
threading.Thread(target=server.serve_forever, daemon=True).start()
base = f"http://127.0.0.1:{server.server_address[1]}"


def get(path):
    try:
        with urllib.request.urlopen(base + path, timeout=10) as r:
            return r.status, json.load(r)
    except urllib.error.HTTPError as error:
        return error.code, json.load(error)


def post(path, body):
    request = urllib.request.Request(base + path, json.dumps(body).encode(), {"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=10) as r:
        return r.status, json.load(r)


code, body = get("/sessions")
check("HTTP     GET /sessions lists them", code == 200 and [r["id"] for r in body["sessions"]] == ["bbb-222", "aaa-111"], str(body))
code, body = get("/sessions/aaa-111?last=1")
check("HTTP     GET /sessions/<id>?last=1 gives its last turn", code == 200 and [t["text"] for t in body["turns"]] == ["Both."], str(body))
check("HTTP     an unknown conversation is 404", get("/sessions/nope")[0] == 404)
post("/session", {"id": "ccc-333", "started": "2026-12-15T11:00:00Z", "turns": turns(("Allfather", "Hello"), ("Nanna", "Hi"))})
check("HTTP     POST /session keeps one more", len(get("/sessions")[1]["sessions"]) == 3)

check("TALK     nobody chosen at first", get("/talk")[1]["host"] == "" and get("/talk")[1]["voice"] == arm_voice.RODD_VOICE)
check("TALK     an arm holder the fleet knows is kept", post("/talk", {"host": "whynot"})[1]["host"] == "whynot")
state = get("/talk")[1]
check("TALK     it persists, speaks in its own voice and the brief names it",
      state["host"] == "whynot" and state["voice"] == arm_voice.voice_for("whynot") != arm_voice.RODD_VOICE
      and "host=whynot" in state["brief"], str(state))
check("TALK     an unknown seat is refused and changes nothing",
      post("/talk", {"host": "nowhere"})[1]["ok"] is False and get("/talk")[1]["host"] == "whynot")
check("TALK     an empty choice returns him to Nanna", post("/talk", {"host": ""})[1]["host"] == "")
check("TALK     every seat has one stable voice that is not Rödd's",
      all(arm_voice.voice_for(s) == arm_voice.voice_for(s) != arm_voice.RODD_VOICE for s in ("kvasir", "forseti", "havi", "hoenir")))
server.shutdown()
print(f"{passed} passed, {failed} failed")
sys.exit(1 if failed else 0)
