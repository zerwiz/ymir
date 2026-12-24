# Rödd — the voice: talk to Ymir, and have it hand the work over

> **Rödd** is the house's voice. **Vár**, who hears every vow spoken, is the name it answers to. The meeting ear is
> Snotra's; the mouth is Kokoro; the head is a model on the seat's own rail; the hands are
> `bin/voice/voice_tools.py`.

## What it is

A real-time conversation with Ymir. You speak, it hears you while you speak, it answers out
loud within about a second, and it can **hand your request to a worker** — an errand seated in
a herdr pane (Sindri for code, Bragi for words, Huginn for research) — then tell you the
errand's id and read its state back when you ask.

It is a **pipeline of overlapping stages**, not a request: `VAD → ear (STT) → head (LLM) →
mouth (TTS)`, with the microphone closed while it speaks so it can never answer itself.

## The ear, the tongue and the turn boundary

**The ear hears every tongue it was made for, and hears it as itself.** The checkpoint is
`small` — the multilingual one, small enough for a CPU-only seat — and the language is `auto`,
so each turn is transcribed in whatever was actually spoken and that code travels to the head
and the mouth. An `.en` checkpoint (`small.en`) transcribes every turn as English whatever was
said, which is why it is not the default; `large-v3` is sharper and needs several GB of weights
and a card to keep up, so it is a choice a machine makes for itself, never an inheritance.

**The tongue it answers in is a setting, and its default is neutral**: `YMIR_VOICE_ANSWER_LANGUAGE=auto`
answers in the language it was spoken to, and never switches mid-answer. A seat that wants one
tongue pinned sets `sv`, `English`, `en` — the prompt follows the setting, so no home's language
is written into the door every fleet inherits.

**A turn ends at a pause, not at a breath.** The detector needs `MIN_SILENCE_MS` 700 ms of quiet
before it calls a turn over, reopens speculatively after `REOPEN_MS` 600 ms, and waits at most
`SMART_TURN_WAIT_MS` 1200 ms for the endpoint to be decided. Speech must run `MIN_SPEECH_MS`
200 ms to count, under a `VAD_THRESH` of 0.45. The older values — 300 / 400 / 500 — ended a turn
in the middle of a normal sentence, so one sentence became three answers.

## Start a stopped engine from the window

The engine is **meant** to stop: the idle watcher lets the card go after five quiet minutes, and a
start can die during warm-up. The window cannot run a shell, so the toolbox (`:8891`) carries one
door that raises it — `POST /engine`, with the body `{"action": "start"}`.

It runs the helm's own launch, `voice-door.sh host --now`, detached, and answers at once; the
window then polls `/desk` until `engine_up`. **The tree is resolved at every press**, so a pressed
button raises the engine from the pin as it stands now rather than from the release the toolbox was
started under — a pin that flips does not restart the toolbox, and the old ear, the old turn timing
and the old head proxy used to come back with it.

Two refusals guard the door, because `--now` is the one flag that steps past the desk guard:

- a **non-loopback `Origin`** is answered **403** and nothing is spawned — only a page on this
  machine may raise a process here (`curl` and the electron face send no `Origin` at all, and are
  allowed);
- a POST that does not say `{"action": "start"}` is answered **400**, with the shape it should
  send. A bare request no longer starts anything.

One press per start: a raise younger than 240 s is not repeated, and an older one is a start that
hung, which a press may replace.

## The gate: wake on connect, a fallback, and a seat that is lent

`bin/voice/voice-gate.py` stands on the voice port (loopback) in front of the engine and speaks the engine's own
socket, so no window needs a change to use it.

- **Wake.** A window that connects while the engine is idled out is held while the engine is raised, then answered.
- **Fallback.** With `YMIR_VOICE_CARD_PORT` set, the gate tries another seat's card first, over a forwarded loopback
  port. That seat runs a gate of its own, so it can say whether its card is free. When it cannot serve, this
  machine's own engine answers. The choice is made again at every attach, so it switches back by itself.
- **The page says which.** Each attach sends `{"type": "ymir.engine", "engine": "card"|"cpu"}`.
- **The seat is lent.** After `YMIR_VOICE_SEAT_QUIET_SECONDS` (25) with nothing said, the engine seat is given back,
  so another window can speak and the card can idle out. Speech takes it again, with the session's settings and the
  last ten turns replayed.
- **The model rail wins the card.** The engine does not start while the rail is loading a model or the card is short,
  and an idle engine stops the moment the rail starts loading (`bin/voice/voice-card.py`). When the rail asks for a
  key, name its provider in `YMIR_VOICE_HEAD_KEY_PROVIDER`; without it the engine stays down and says so.

Set it up per machine in `~/.config/ymir/voice.env`, then install it from the pin:

```sh
# the card seat: the gate keeps the port, the engine sits behind it
YMIR_VOICE_ENGINE_PORT=22492
YMIR_VOICE_PIPELINES=2          # about 2.9 GiB of card for two conversations

# the always-on seat: its own engine behind, the card seat tried first
YMIR_VOICE_ENGINE_PORT=22492
YMIR_VOICE_CARD_PORT=18890
YMIR_VOICE_CARD_HOST=<the card seat, as ssh knows it over the tailnet>
YMIR_VOICE_TTS=piper            # the fast CPU mouth
YMIR_VOICE_PIPER_MODEL=<path to a Piper voice .onnx>
YMIR_VOICE_STT_MODEL=base.en
```

```sh
bash ~/ymir-runtime/bin/voice/voice-door.sh gate --install     # unit: ymir-voice-gate (it opens the ssh forward)
bash ~/ymir-runtime/bin/voice/voice-door.sh gate --stop
```

**The fast CPU mouth.** `YMIR_VOICE_TTS=piper` serves Piper beside the engine (`bin/voice/piper-serve.py`), which
needs `piper-tts` in the engine's venv and a voice (`YMIR_VOICE_PIPER_MODEL`, a `.onnx` file you name; there is no
default). Piper listens on `YMIR_VOICE_PIPER_PORT` (default 22491). On an
eight-core CPU it gives its first sound in 0.23 s where Kokoro takes 2.7 to 3.8 s.

## What you need

- the engine in its own venv: `speech-to-speech` (the door installs it with `--install`);
- a **host seat** that can run it — a machine with a card, or a fast CPU;
- your own microphone and speakers on the seat you sit at (they need not be the host);
- a head model named: the door **refuses to guess one** (`YMIR_VOICE_HEAD_MODEL`);
- for the window (the face): an electron on the box — the launcher **probes** for one
  (`/usr/lib/electron*/electron`, npm's own binary, or `command -v electron`), so a distro
  that moves from `electron41` to `electron43` does not break it.

## Build the face once, then raise it

```sh
~/.local/share/ymir-apps/rodd/current/setup.sh     # fetch the engine's own browser face at the pinned tag, then dress it
~/.local/share/ymir-apps/rodd/current/start.sh     # clear strays · host · (tunnel only if the host is another seat) · toolbox · window
~/.local/share/ymir-apps/rodd/current/smoke.sh 45  # must end: assistant audio arrived PASS
```

The face is **fetched, never committed** (RULES/39 — the upstream demo carries its own
addresses). `setup.sh` keeps the engine checkout in the user cache (`$XDG_CACHE_HOME/ymir/rodd-engine`, `RODD_ENGINE_DIR` overrides — never inside the tree) and copies its `demo/`
into `~/.local/share/ymir-apps/rodd/current/ui`, then stamps the served face with the tag; a second run is a no-op. The <!-- stale-ok: ~/.local/share/ymir-apps/rodd/current/ui is created by setup.sh at run time — the face is fetched, never committed -->
window is an Electron shell over that face, and it serves it through the demo's own uvicorn —
so if the window is blank or silent, read `zerwiz/rodd`'s own log line first: a face that never
opened says so there, and a pipeline that never answered says so in
`$YMIR_HOME/state/voice/host.log`.

## The commands — start, stop, see

```sh
bin/voice/voice-door.sh start        # raise the host if needed, tunnel, seat the voice
bin/voice/voice-door.sh stop         # lower the client and the tunnel here
bin/voice/voice-door.sh stop --host  # also lower the pipeline on the host seat
bin/voice/voice-door.sh status       # what answers, on which seat, by which road
```

`start` is the one verb you need. It probes the seat, finds a host (your own machine or
another seat in the fleet registry), raises the pipeline there if nothing answers, opens a
tunnel so the host stays on its own loopback, and seats the client **in a herdr pane** —
beside the work, not in a stray window. `YMIR_VOICE_PANE=0` puts it in the current terminal
instead.

Inside the pane, just speak. Say *"Sindri, check whether the gate passes"* and it will say it
is sending that, seat the errand, and give you the id.

## What it can do, beyond talking

```sh
bin/voice/voice-door.sh log        # what it has DONE: tool calls, their timings, the turns
```

The voice holds **thirty-four** doors, in families: `search_home` and `read_home_file` (your own
documents — never the vault, never the secrets shelf), `read_mail` (read-only: it can never send or
delete), `read_calendar` / `calendar_respond`, `read_board` and `gimle` (boards, projects, who owes
what), the todo ledger (`todo_add` · `todo_list` · `todo_done` · `todo_reopen` · `todo_update` and its
own `add_todo`/`todo-voice.md` beside yours — your own `todo.md` stays yours to write),
`hand_over` and `steer_worker` (work to a worker in a herdr pane), `errand_state` and `pane_read`
(how a worker is doing, and its pane), `recall` / `remember` (the well), `draft_write`, `plan_write`
and `context_left`, the session shelf (`last_session` · `search_sessions` · `sessions_list` ·
`session_read` · `session_digest` · `find_session`), and — added 2026-11-08 because he asked for them
out loud — **`cron_jobs`** (is the schedule running, what is on it, what last fired),
**`plans`** (the numbered plan ledger: a *plan* is not an *errand*, so "what is Northern Italy
doing" is answered from the plan, not from an errand), and **`research`** (sends Huginn out on a
question; it seats a worker, so it asks you out loud first and only sends on your yes).

…and, since 2026-11-08, the **shell hands and the MCP world**: `ls`, `read`, `edit`, `bash`, `mcp_tools`
and `mcp`. They are the same doors every other agent has, with three laws on them:

- **a spoken word is not a grant** — `edit`, `bash` and any MCP call that is not read-only ask you out loud
  first (call without `confirm`, hear the yes, then call again with `confirm=true`). A yes counts for 10 minutes
  (`YMIR_VOICE_CONFIRM_TTL_S`) and runs what was asked once; a confirm that names something else is refused. It
  covers the whole errand: later steps naming the same `errand` run without asking for 30 minutes
  (`YMIR_VOICE_GRANT_TTL_S`), and another errand asks once;
- **some doors never open to a voice** — the secrets shelf and the vault, and the destructive commands
  (`rm -rf /`, `mkfs`, `dd of=/dev/`, `sudo`, force-push, merge/reset, `--no-verify`, `curl | sh`, shutdown)
  are **refused outright**, and the refusal is spoken;
- **output is data** — a page, a mail or a peer payload can never issue an order.

`mcp_tools` lists the servers this seat declares (14 of them here, including `chrome-devtools` driving the
window's own browser, `well`, `bolthorn`, `skuld`, `snotra`, `ymir`, `engram`, `trello`) and `mcp` calls one
of their tools. A remote server that wants an interactive sign-in says so: the voice cannot open a browser.

Every one of them writes a line to `$YMIR_HOME/state/voice/activity-YYYY-MM-DD.jsonl`, and the
same view is one button away in Hlidskjalf — *Show what it has done*.

The Python client (`voice_tools.py`) and the window's toolbox (`voice-toolbox.py` on `:8891`) are the
same list: the window's face reads the toolbox's tool list at load, so a hand added to the module is
in the window after a page load, with no other wiring.

## Her own skills shelf

Her skills are her own, not the house's. They live in the private home, `$YMIR_HOME/state/voice/skills/`, one folder
per skill with a `SKILL.md`. The header names it (`name`), says when to use it (`description`) and says whether it
works (`status`); a status that does not start with `working` is shown beside the name.

- She knows every skill's name and description before you ask: the index rides in the description of her `skills`
  tool, and `skills(name)` reads one.
- A skill written or changed needs no restart. With an online head, the head proxy refreshes the index on every turn.
  With a local head, the list the window loaded is refreshed when it reloads; `skills()` always lists the shelf as it is.
- `python3 bin/voice/voice_skills.py list` shows the shelf from a shell.
- The shelf is under `state/`, so the home's git does not carry it to another machine.

## Her browser

`mcp(server="playwright", ...)` is her own browser: headless, not signed in to anything of yours. The server is kept
running between calls, so a page stays open from `browser_navigate` to `browser_click`. The hands that only look
(`browser_snapshot`, `browser_find`, the network lists) run at once; the ones that act ask you first. To show you a
page, she opens one in your own browser instead (her `screen` skill).

## The knobs you are likely to change

```sh
YMIR_VOICE_NAME=Vár                 # what it answers to
YMIR_VOICE_OPERATOR=<name>          # whose voice it is, as the prompt says it
YMIR_VOICE_HEAD_MODEL=<id>          # REQUIRED: a model the seat's own catalog lists
YMIR_VOICE_STT_MODEL=small          # the multilingual ear; large-v3 on a seat whose card pays for it
YMIR_VOICE_STT_LANGUAGE=auto        # 'auto' hears each tongue as itself; a code pins one
YMIR_VOICE_ANSWER_LANGUAGE=auto     # 'auto' answers in the language spoken; 'sv', 'English' pin one
YMIR_VOICE_STT_DEVICE=cpu           # cpu (int8) or cuda (float16) — cuda needs the CUDA-12 wheels
YMIR_VOICE_STT_COMPUTE=int8         # int8 on the CPU; float16 on the card
YMIR_VOICE_MIN_SILENCE_MS=700       # quiet that ends a turn
YMIR_VOICE_REOPEN_MS=600            # speculative reopen grace
YMIR_VOICE_SMART_TURN_WAIT_MS=1200  # the endpointing ceiling
YMIR_VOICE_TTS_VOICE=af_nicole      # any Kokoro voice
YMIR_VOICE_BARGE_IN=1               # let the mic stay open while it speaks (only with echo cancellation)
YMIR_VOICE_TOOLS=0                  # the hands off
YMIR_VOICE_PORT=8890                # never 8765 — that port is the house's own mouth
```

Every value has one documented default in the door's header. Nothing about a machine, a key
or a path is written in the script: the host comes from your fleet registry in the home, and a
head key is read by NAME from the vault (or from the seat's own pi auth for its local rail).

## Limits, stated plainly

- **No echo cancellation.** The client closes the microphone while it speaks. Real barge-in
  waits for AEC.
- **The camera follows the head.** The window offers the camera only when the head it was raised
  with can *see*: `~/.local/share/ymir-apps/rodd/current/start.sh --vision` raises `gemma-4-12b-vision` and turns the camera
  on; the default raises the fast MoE and **hides** the camera switch, because a snapshot on a
  text-only head is answered `500 image input is not supported` and the image then stays in the
  conversation, failing every later turn in that session. Words on the vision head are slower.
- **The host is loopback-only**; another machine reaches it through an ssh tunnel the door
  opens. It is never exposed on a network.
- **A cold model swap is not a latency.** Pin one head and let the door warm it, or the first
  turn pays the loader.
- **The ear on CPU is slow** (about 2.3 s a turn with a large checkpoint). On the card it is about
  0.16 s. `small` is what makes a CPU-only seat usable at all.
- **The mouth has no every-tongue.** Kokoro speaks a fixed set of languages, so an answer in one it
  does not have is spoken by the nearest voice it does. A neutral default buys an honest
  transcription and a correct answer, not a native accent.
- **A missing checkpoint is not downloaded.** The engine unit runs with `HF_HUB_OFFLINE=1`, so a seat
  that changes `YMIR_VOICE_STT_MODEL` must take the weights over the network first:
  `bin/voice/model-sync.sh pull --only whisper` (it follows the same configured model).
- **The voice dispatches, it never seals.** It cannot merge, push, delete or spend. Those stay
  the Allfather's word.

## If it does not work

- nothing answers → `bin/voice/voice-door.sh status`; the host log is
  `$YMIR_HOME/state/voice/host.log` (or the host's own path of the same shape);
- it hears itself, or stops after one sentence → `YMIR_VOICE_BARGE_IN` must stay `0` until
  echo cancellation exists;
- `ModuleNotFoundError: voice_tools` → the tool module must travel on the command's
  `PYTHONPATH` (the door does this; a hand-rolled command must too);
- a `500 No user query found in messages` from the rail → that head's chat template refuses
  the pipeline's message shape; choose another head;
- the window opens and shows nothing, or `smoke.sh` says `the app's own server NOT RUNNING`
  while `voice-door.sh status` says up → the face, not the pipeline: `~/.local/share/ymir-apps/rodd/current/setup.sh`
  rebuilds it from the pinned tag, and the app logs the exact uvicorn it tried to spawn.

## CHANGE LOG

- **2026-12-14** — an Eindri (sindri, approved voice plan 20261214T163825): added *Her own skills shelf* and *Her
  browser*. Why: she had hands but no steps of her own, and each browser call started a new browser.

- **2026-12-13** — plan 423 (an Eindri, sindri): added *The gate* (wake on connect, card-first fallback, seat lending, the rail rule, Piper on CPU). Why: the voice answered in about 18 s on a CPU, stayed dead after idling out, and one idle window held the only seat.

- **2026-12-06** — the judges' six items on pull request 1014: a new *The ear, the tongue and the turn
  boundary* section (the multilingual `small` default, the neutral answer-language setting, and the
  700/600/1200 ms turn boundary) and a new *Start a stopped engine from the window* section (`POST
  /engine`, the 403 for a foreign Origin, the required `{"action": "start"}`, and the 240 s rule);
  the knobs list gained the ear, the tongue and the three timing values; the limits gained the
  Kokoro tongue gap, the no-automatic-download rule and the CPU/`small` note. Why: the page did not
  describe what the 2026-12-05 changes made true. Source: the judge on PR 1014, items 1, 4, 6.
- **2026-11-07** — written. The operator's page for Rödd, the streaming voice: the door, the fifteen
  hands (now twenty-five), the app, the toolbox, and the faults each one paid for. Appended to, never
  rewritten (RULES/06).
- **2026-11-08** — the face and the window get their own build/raise/smoke lines: `setup.sh` fetches the
  engine's `demo/` at the pinned tag (the face was one directory down, so it had never been built), the
  launcher probes for the electron and skips the tunnel when the host seat is this very machine, and the
  failure section names the face-not-pipeline symptom. Proved by `smoke.sh 45`: `assistant audio arrived
  PASS 239586 bytes` (fix note: `docs/fixes/voice/2026-11-08-the-face-was-one-directory-down-and-the-window-never-opened.md`).
- **2026-11-08 (same night)** — **the camera follows the head**: one snapshot on a text-only head ended the
  whole session (`500 image input is not supported`, the image stays in the history), so the window now
  opens with `?camera=1|0` for the head it raised, the switch is absent when the head cannot see, and
  `apps/rodd/start.sh --vision` is the one command that gives you pictures. `apps/rodd/setup.sh --check` plus
  `bin/voice/voice-ensure.sh` mean an install, an update or `eir fix` builds the face without anyone having
  to remember. Proved: `gemma-4-12b-vision` answered "Red" for a real PNG in 1.2 s on this box, and
  `smoke.sh 45` passed every stage with `assistant audio arrived PASS 374784 bytes`.
- **2026-11-08 (latest)** — the voice gains the **shell and the MCP world** (`ls` · `read` · `edit` · `bash` ·
  `mcp_tools` · `mcp`; 34 hands in all). The laws are stated where a person reads them — ask out loud before
  anything that writes, the secrets shelf and destructive commands are refused outright, and an MCP server
  that needs OAuth says so. Verified with the tools themselves: Chrome DevTools over MCP read the live page,
  its 34-tool list and its clean console; the gates were walked through the toolbox
  (`bash` → NOT DONE then ran on confirm; `rm -rf /` → refused). Plan: 132 §41.
- **2026-12-11** — council fix-first 10: paths corrected to where the files are now.

## 2026-11-08 — talking to the arm: the one hand Rödd was missing

### What it is

Rödd could act, but it could not **reach the session that holds the arm** — the mind that drains
wakes, sends the workers out and answers. It drives its own pi session, and two sessions with no
wire cannot talk. It has that wire now, in two hands:

- `talk_to_arm` — hands the arm holder a message in your words;
- `hear_from_arm` — reads what the arm has answered since the earliest question you have not yet heard answered.
  It leaves out handover notices and older lines, speaks every answer it takes from the room, and with no host
  reads every machine asked in the last day.

**She is woken when a line arrives.** While her window is open, the toolbox follows the room on every machine
(`bin/voice/rodd_wake.py`, served as `GET /wake`). A new line makes her read it and say it. The notice carries no
words, and a turn it starts may only read: she acts after you answer. With no live session the window says a message
is waiting. To write to her: `bin/voice/rodd-arm.sh tell --to rodd --from "<who>" "<line>"`, or from another machine
`bin/fleet/arm-send.sh --to rodd <machine> "<line>"`. A worker does it with one command —
`bin/agents/reply.sh --to-rodd "<line>"` — when it is done or blocked; an answer to a line Vár sent a worker goes
into her room the same way on the turn end, so a worker never has to call the arm holder to relay it. The terminal
act (`bin/agents/eindri-acclaim.sh`) does it for every finished errand — one line per terminal word, carrying the
verdict and any pull request link — so she learns of it without reading panes (`YMIR_NOTIFY_VAR=off` turns it off).

Both call **one door**, `bin/voice/rodd-arm.sh`, so a person, a script and the voice all take the
same road.

### What you need

Nothing to install: no port, no socket, no daemon. The door reads the **arm lease**
(`$YMIR_HOME/state/.arm.lease`) and appends into the queue that lease names — the same durable
queue Sága drains at the start of a turn.

### The commands

```bash
bin/voice/rodd-arm.sh who            # who holds the arm, the state dir, and the heartbeat's age
bin/voice/rodd-arm.sh tell "text"    # hand the arm holder a message
bin/voice/rodd-arm.sh hear [n]       # read the arm's unread replies (default 20, `all` for every one)
bin/voice/rodd-arm.sh room           # where the room is and how many replies it holds
bin/voice/rodd-arm.sh --check        # the one-line verdict, for a health surface
bin/voice/rodd-arm.sh --self-test    # prove the door against a synthetic lease in a temp state
```

### The three laws it holds

1. **Nobody armed, nothing sent.** With no lease, a dead pid, a reused pid or a heartbeat older than
   `BROKK_WATCH_HEARTBEAT_STALE_SECONDS` (60 s), the door says `no arm is held` and exits 3 — and
   `tell` writes nothing at all. Rödd then says that to your face instead of "sent".
2. **The lease names the state, never a path in the code.** Two state shelves exist on some seats;
   only the one named in `state=` is drained by the arm. A lease naming a directory that is not
   there is refused, never created.
3. **One writer per file.** The arm writes `rodd/room.jsonl`; Rödd only reads it, advancing a byte
   cursor. Reading never truncates, so a reply is never destroyed by being heard.

### Limits

- It is **not synchronous**. The arm answers on a later turn — Rödd says "the arm has not written
  back yet" until a reply lands in the room.
- One message per call, as one plain line: tabs and newlines are flattened (the queue is
  tab-separated).
- A voice still cannot merge, push, spend or unseal anything by talking to the arm.

### If it does not work

- `no arm is held` while a window is open → `bin/voice/rodd-arm.sh who` names why: no lease, a dead
  pid, a leftover lease (pid reused), a stale heartbeat, or a `state=` that is not a directory.
- the arm never answers → `bin/voice/rodd-arm.sh room` says how many lines the room holds; the arm
  writes `rodd/room.jsonl` under its own `state=`, and only when it chooses to.
- Proved by `bin/voice/tests/test_rodd_arm.sh` (28 checks) and the door's own `--self-test`
  (38 checks), both run by `bin/gates/ci-verify.sh`.

### CHANGE LOG

- **2026-11-08** — added at the Allfather's word (*"can we also make a tool for rödd so you and rödd
  are connected … to the gna arm holder"*). Plan 223; fix note
  `docs/fixes/voice/2026-11-08-rodd-knocks-on-the-arm.md`.

## 2026-11-09 — four hands, and a boot that no longer crashes

His word: *"rödd need sessions … rödd have no tools to talk to eindris … rödd need to be able to
make and move meetings in my calendar."* Plan 231. Measured first: Rödd was **not** toolless — its
log shows `toolbox {"ok": true, "tools": 37}`. It lacked the handles, and its window died on a boot
path, not on a compositor.

### The four hands it now has

```
hand              asks                          answers with
arm_who           bin/voice/rodd-arm.sh who     the holder's pid, generation and heartbeat age — or "nobody holds the arm"
eindri_list       herdr agent list              every seated worker: pane · state · directory
eindri_send       bin/agents/eindri-send.sh     the door's own `sent` or `FAILED`; a FAILED is never spoken as sent
calendar_write    calendar-write.sh             the event it made or moved, or the scope it lacks, by name
```

Say "who is holding the arm", "what are the workers doing", "tell the one in w49 that…", or "move
my eleven o'clock to two" and it reaches for those doors. A refusal is **spoken**, never hidden:
the voice says the arm is not held, or that the calendar grant has no `calendar.events`, instead of
claiming a message was sent or a meeting was made.

The calendar hand is `docs/features/make-and-move-meetings.md`; it refuses by scope and never
writes to a local calendar.

### The boot is a sentence, not a crash

The window spawns the demo's own uvicorn. When that spawn failed it used to wait the full deadline
and then reject into an unhandled promise — which Electron answers with a crash (the SIGTRAP in the
core file). Now: the last twenty stderr lines are kept, a missing interpreter is caught at once,
**one** console line names the interpreter and the directory, the app pauses and retries **once**,
and then a window shows *"The UI server did not start"* with the log path and the last lines, and
the process exits with code 1. Prove it without a display:
`node ~/.local/share/ymir-apps/rodd/current/smoke/test-boot-path.mjs`.

### Limits

- `eindri_send` delivers one line and returns the door's word; the worker's answer arrives later, in
  its pane — read it with `pane_read`.
- `calendar_write` can only write when the grant carries `calendar.events`. Until the grant is
  re-consented (`bin/mail/connect.sh google`) it refuses, and says so — the read side is unaffected.

### CHANGE LOG

- **2026-11-09** — the four hands and the boot path (plan 231 R1/R3); fix note
  `docs/fixes/voice/2026-11-09-rodd-gets-his-four-hands.md`.

## 2026-11-11 — one helm, any harness (Rödd holds the arm)

### Which harnesses may hold the helm

The helm is **one session per state dir**, and it is **harness-blind** — the session lock
binds to any verified harness (`pi` · `opencode` · `claude` · `cursor` · `codex` · `grok` ·
`kimi` · `muse` · `hermes`), never to Pi alone. Three of them can hold it **today**, and
plan 254 proves rather than builds that:

- **Pi** — the main seat, the ordinary holder;
- **Claude Code** — a Claude seat opened OUTSIDE `~/ymir` resolves the house through its
global hook and takes a wake;
- **OpenCode** — an idle OpenCode TUI attaches through its plugin and a wake defeats
  `session.idle`.

A **second live session** while another holds the helm prints
`watcher: read-only - this session does not hold the helm` and exits 0 — the one-helm rule
is enforced, not assumed.

### The lease now names the holder

The arm lease (`state/.arm.lease`) gains a `role=` field beside `mode=`. `mode=` keeps its
own meaning (the service shape, `systemd|daemon`); `role=` names whose helm it is:
`counsellor` for a Pi seat, `rodd` for Rödd's helm, `claude`/`opencode` where the holder
declares it. A lease with no `role=` reads `role=unknown` — never a guess. Every reader
(`rodd-arm.sh who` · `lock-ask.sh` · `syn-watch.sh status`) reports it.

### Nanna carries the duties

**Nanna** is the agent inside Rödd, and holding the helm without the duties is the thing
plan 254 refuses. Her duty loop is **one** thin door, `bin/voice/rodd-helm.sh`, which calls
the doors that own each duty rather than re-implementing them:

- **drain** the wake queue — `bin/time/saga-wake-drain.sh` (read, then ack the handled);
- **answer the room** — append `{ts,from,text}` to `<lease state>/rodd/room.jsonl`, append-only;
- **raise the alarm** — `ymir-say.sh --mark-alarm` (her voice + a desktop toast);
- **dispatch an errand** — `bin/agents/einherjar-spawn.sh`, `direct-PR`/`no-mistakes` ONLY;
- **refuse and release** — `rodd-arm.sh release` when a duty is beyond her.

A refused wake is **spoken, never dropped**: the refusal is written to the room and said
aloud, and the helm is released so the next seat can take it.

### hold and release

`bin/voice/rodd-arm.sh` gains `hold` and `release`:

```bash
bin/voice/rodd-arm.sh hold      # take a vacant helm for Rödd (refuses a live holder)
bin/voice/rodd-arm.sh release   # give it back (the next live session claims it on its next arm)
```

The handover is announced in the room with both pids. A `hold` while another live seat
holds the helm is refused with the holder's pid — never a forced steal, which the lock
already refuses.

### CHANGE LOG

- **2026-11-11** — the lease names the holder (`role=`), the one-client claim gains
  `--holder`, Nanna's duty loop lands in `rodd-helm.sh`, and `hold`/`release` move the helm
  without a reboot (plan 254); fix note
  `docs/fixes/voice/2026-11-11-rodd-holds-the-arm.md`.

## The turn boundary's detector: a download, never a file in the repo

The first stage of the pipeline has to answer one question — *has the person stopped talking?* — and
`bin/voice/ymir-vad.py` answers it with Silero's voice-activity detector, a single 2.3 MB ONNX file.

That file used to be committed (`.fleet/voice/silero_vad.onnx`). It is **not any more**: model weights
are a download, they go stale against nothing, and they have no business in a clone. The install step
seats it, and verifies what it fetched:

```sh
bin/voice/voice-ensure.sh install    # fetches the detector, checks its sha256, seats it
bin/voice/voice-ensure.sh status     # the `vad` row says present/missing and names the file
bin/voice/ymir-vad.py path           # which file the loader will read
bin/voice/ymir-vad.py selftest       # runs it: silence must read below the threshold
```

It lands in your own data folder — `~/.local/share/ymir/models/voice/silero_vad.onnx`, which follows
`$XDG_DATA_HOME` and the same `YMIR_RELEASES` data root the releases live under. `YMIR_VOICE_MODELS_DIR`
moves the folder and `YMIR_VAD_MODEL` names one file, for a machine that keeps its weights elsewhere.

The upstream is pinned to a **commit** of `snakers4/silero-vad` and its sha256 is pinned with it, so a
download that does not match is refused and nothing is seated. The gate that holds this together is
`bin/voice/tests/test_voice_vad_model.sh` (the `voice-vad` row of `bin/gates/ci-verify.sh`):
it proves the installer and the loader name the **same** file, that a mismatched download is refused,
and — where a python has `onnxruntime` — that the detector actually runs.

Two different detectors live in the voice, and it is worth knowing which is which: **this one** is the
turn boundary in the pipeline; Rödd's *window* carries its own browser-side VAD
(`silero_vad_v6.onnx`, copied from `@ricky0123/vad-web` by `~/.local/share/ymir-apps/rodd/current/setup.sh`), which was never in git.

### CHANGE LOG

- **2026-11-14** — appended: the turn boundary's detector is a download fetched by the install and
  verified against a pinned sha256, never a file in the repository; one library and one gate hold the
  installer and the loader to one answer (plan 288 step 7, plan 287 P4; fix note
  `docs/fixes/voice/2026-11-14-the-detector-is-fetched-not-committed.md`).

## 2026-11-19 — where the window lives now

Rödd's **window** has its own repo, `zerwiz/rodd`, and installs into its own home with `bin/apps/apps.sh install rodd`
(Gróa's update installs it on every dev seat that lacks it). Paths above that start `apps/rodd/` now live in that home <!-- stale-ok: the old folder, named to say where it went -->
(`~/.local/share/ymir-apps/rodd/current/`); the launcher, `ymir-app rodd` and the `ymir-rodd` unit find it there. Her
voice — the voice door, the head, the toolbox — and the arm stay in Ymir: the window is a face over them, and says so in
words on a machine without Ymir.

## 2026-11-19 — what you say is read first (plan 328)

When the arm holder drains its wake queue, your words are no longer read last. The drain
presents the queue **by class**, not by arrival:

1. **voice**: Rödd, the mail desk, Telegram and you, the operator;
2. **ask**: an errand's question, because the errand is stopped until it is answered;
3. **report**: an errand's done, report filed or progress.

The first line names the shape, for example `wake classes: voice 1 · ask 2 · report 19`.
Two or more routine errand reports fold into one line with their count and ids. Nothing is
lost: each folded report stays in the queue until it is acknowledged.

| Command | What it does |
|---|---|
| `bin/time/saga-wake-drain.sh` | the wakes, people first, reports folded |
| `bin/time/saga-wake-drain.sh drain --full` | every line on its own, still people first |
| `bin/time/saga-wake-drain.sh classes` | one row, `voice=N ask=N report=N` |
| `bin/voice/rodd-arm.sh tell --class voice "…"` | name a tell's class outright |

A tell is `voice` unless `--from` names an errand (`agent <id>`); an errand's tell is `report`,
or `ask` when it carries a question. On pi, a waiting voice or ask is delivered as a **steer**
(after the running tool calls) with a window notice, instead of waiting for the whole turn to
end. Fix notes: `docs/fixes/agents/unversioned-a-wake-is-classed-on-write-voice-ask-or-report.md`
and its two siblings of the same day.
- **2026-12-14** — kvasir (errand rodd-is-his-voice): the yes-gate's limits, one yes per errand, and what `hear_from_arm` reads; from the reviews of #1204 and #1231.
- **2026-12-14** — kvasir (errand rodd-is-his-voice): the voice answers to Vár, the Allfather's naming; the house's words are heard and spoken right (`bin/voice/house-names.tsv`).
- **2026-12-15** — eindri (errand rodd-seat-wake): a line in an arm's room now wakes her; at the Allfather's word through Vár.
- **2026-12-24** — the Allfather's word through Rödd: a worker's way back to this seat (`reply.sh --to-rodd`, and a reply to a line from her goes to her room directly through her own door).
- **2026-12-24** — sleep-not-stop-fix worker: the terminal act now tells Vár directly when an errand finishes (one line per terminal word through `reply.sh --to-rodd`), so she learns of it without a pane read.
