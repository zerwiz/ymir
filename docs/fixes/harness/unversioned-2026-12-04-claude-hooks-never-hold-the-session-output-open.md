## harness · unversioned · 2026-12-04 — a Claude Code hook never keeps the session's output open

`claude -p "Reply with the single word OK"` printed OK and its main process exited after 16 seconds, but a reader
waiting for end of file waited 140 seconds. The Stop hook `reply-back.sh` ran `timeout 140 bash reply.sh --claude-stop`
with the hook's own stdout and stderr, and the slow door kept them. Every script, CI job or other tool that runs
`claude` headless and reads to end of file was delayed by up to 140 seconds a turn.

### What changed

- `.claude/hooks/reply-back.sh` — the payload goes through a file. The door runs in its own session (`setsid`, or
  `nohup` where there is no `setsid`) with stdin on `/dev/null` and stdout and stderr in the hook log, so no inherited
  descriptor survives. The hook returns at once and prints nothing.
- `.claude/hooks/saga-session.sh` — the session-start runner writes its digest to a file, and the hook prints it once
  the runner returns. The bridges and the scheduler the stages start can no longer hold the session's pipe.
- `.agents/harness/opencode/plugins/reply-back.js` — the child is `detached` and `unref`ed.
- Checked and left as they were: the pi extension's `stop.py` already starts the door in a new session with its
  output on `/dev/null`. `errand-stop.sh` and `ymir-arm.sh` are meant to hold the turn or to wait for a wake.

### Proof

`bash bin/agents/tests/test_hook_detach.sh` runs each hook under a fake parent with stdout and stderr on pipes and a
slow fake door. End of file arrives within 2 seconds of the hook's return, the door still receives its payload, and
the digest is still printed. On the old hook the test fails: the hook itself takes 6 seconds.
