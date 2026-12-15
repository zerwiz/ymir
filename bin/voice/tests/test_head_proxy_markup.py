#!/usr/bin/env python3
"""test_head_proxy_markup.py — a model's tool-call markup is never spoken or shown (2026-12-15).

Nanna said, and wrote, "</DSML invoke> </DSML calls>" on a live call: DeepSeek's own tool-call markup, handed back
as plain content. The head proxy sits between the speech engine and the model, so the markup is taken out there.

  1. the exact string from the call is stripped, whole and when split across stream pieces
  2. a whole call block (open tag to close tag, arguments and all) is dropped; the words around it stay
  3. ordinary "<" and ">" in an answer are left alone
  4. through the real proxy, over a streamed and a non-streamed answer, no markup comes out
"""
import json
import os
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(HERE))
import control_markup as m  # noqa: E402

failed = 0


def ok(name, cond, detail=""):
    global failed
    print(f"{'ok  ' if cond else 'FAIL'} {name}{' — ' + str(detail) if detail else ''}")
    if not cond:
        failed += 1


EXACT = "</DSML invoke> </DSML calls>"
BLOCK = '<｜DSML｜function_calls><｜DSML｜invoke name="send_task"><｜DSML｜parameter name="request">do it</｜DSML｜parameter></｜DSML｜invoke></｜DSML｜function_calls>'

ok("the exact string from the call is stripped", m.strip(EXACT) == "", repr(m.strip(EXACT)))
ok("a call block goes, its arguments with it", m.strip("Sure. " + BLOCK + " Done.") == "Sure.  Done.".replace("  ", " ") or m.strip("Sure. " + BLOCK + " Done.").split() == ["Sure.", "Done."])
ok("plain comparison text is left alone", m.strip("if a < b and c > d then go") == "if a < b and c > d then go")
for cut in range(1, len(EXACT)):
    s = m.Stream()
    out = s.feed(EXACT[:cut]) + s.feed(EXACT[cut:]) + s.finish()
    if out.strip():
        ok(f"the exact string split at {cut} is stripped", False, repr(out))
        break
else:
    ok("the exact string, split at every point, is stripped", True)
pieces = list("Hello " + BLOCK + " there")
s = m.Stream()
out = "".join(s.feed(p) for p in pieces) + s.finish()
ok("a block fed one character at a time is dropped", out.split() == ["Hello", "there"], repr(out))

# the real proxy in front of a stand-in head
SSE_PIECES = ["Hello ", "</DSML", " invoke> </DSML calls>", " there"]


class Head(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        if body.get("stream"):
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            for p in SSE_PIECES:
                self.wfile.write(b"data: " + json.dumps({"choices": [{"index": 0, "delta": {"content": p}}]}).encode() + b"\n\n")
                self.wfile.flush()
            self.wfile.write(b'data: {"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n')
        else:
            payload = json.dumps({"choices": [{"index": 0, "message": {"role": "assistant", "content": "Hello " + EXACT + " there"}}]}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)


head = ThreadingHTTPServer(("127.0.0.1", 0), Head)
threading.Thread(target=head.serve_forever, daemon=True).start()
with tempfile.TemporaryDirectory() as home:
    port = 18000 + os.getpid() % 1000
    env = dict(os.environ, YMIR_HOME=home, HOME=home)
    proc = subprocess.Popen([sys.executable, str(HERE / "head-proxy.py"), "--port", str(port), "--base-url", f"http://127.0.0.1:{head.server_port}/v1"],
                            env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        for _ in range(50):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{port}/health", timeout=1)
                break
            except Exception:
                time.sleep(0.1)

        def ask(stream):
            req = urllib.request.Request(f"http://127.0.0.1:{port}/v1/chat/completions", data=json.dumps({"stream": stream, "model": "x", "messages": []}).encode(),
                                         headers={"Content-Type": "application/json"})
            return urllib.request.urlopen(req, timeout=10).read().decode()

        raw = ask(True)
        text = "".join(json.loads(l[5:])["choices"][0]["delta"].get("content", "") for l in raw.splitlines() if l.startswith("data:") and "[DONE]" not in l and json.loads(l[5:]).get("choices"))
        ok("streamed through the proxy: no markup comes out", "DSML" not in raw and text.split() == ["Hello", "there"], repr(text))
        ok("the stream still ends with its finish and [DONE]", "[DONE]" in raw and "finish_reason" in raw)
        whole = json.loads(ask(False))["choices"][0]["message"]["content"]
        ok("a whole answer through the proxy: no markup", "DSML" not in whole and whole.split() == ["Hello", "there"], repr(whole))
    finally:
        proc.terminate()
        head.shutdown()
sys.exit(1 if failed else 0)
