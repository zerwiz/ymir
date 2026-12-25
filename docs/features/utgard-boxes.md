# Utgard boxes — a whole computer for one run

## What it is

`bin/forge/utgard.sh run` is a **locker**: it runs one untrusted command in a sealed container for thirty seconds and
throws the container away. That is right for a script.

A **box** is the other thing: a whole computer an agent owns for the length of a run. It has its own root, its own copy
of the work, its own tools, its own address on your machine, its own clock, and its own vanishing point. It has nothing
of yours.

That last sentence is the point. An agent running on your machine shares your home directory, your git identity and your
rail key — so a run that goes wrong reaches everything you have. A box shares none of it, and holds **no secret at all**:
the door outside it keeps the model credential and adds it to the traffic on the way out.

## What you need

- Ymir installed, and Docker or Podman running.
- The box image: `bin/forge/utgard.sh box build` (about two minutes, once).
- For a box that can reach the models: one firewall rule, printed for you if it is missing (see *Limits*).

## Do it

**Make a box and go in:**

```bash
bin/forge/utgard.sh box build                          # build utgard-box:latest
bin/forge/utgard.sh box new myrun --ttl 4h --repo .     # a copy of the work, not a mount
bin/forge/utgard.sh box enter myrun                     # a shell inside
bin/forge/utgard.sh box enter myrun -- "pi 'fix the tests'"
```

**Watch the estate:**

```bash
bin/forge/utgard.sh box list        # name · seal · state · time left · url · lane
bin/forge/utgard.sh box status myrun
bin/forge/utgard.sh box url myrun   # http://127.0.0.1:8800  (the box's own door)
```

**Bring the harvest home, then put the box down:**

```bash
bin/forge/utgard.sh box pull myrun /box/work /tmp/harvest
bin/forge/utgard.sh box rm myrun                 # container, network and volume
bin/forge/utgard.sh box rm myrun --keep-volume   # keep the work, drop the box
bin/forge/utgard.sh box gc                       # reclaim every box past its TTL
```

`rm` refuses while the box holds a commit nobody has pulled home, and `gc` keeps such a box and says so. Pull
`/box/work` first, or add `--discard` to destroy it on purpose.

**Prove the laws** (no host home, one road out, no credential, no SSH agent, no engine socket, no host path; exit 1
when one is broken):

```bash
bin/forge/utgard.sh box probe
```

**Ask for a kernel of its own.** A container shares the host's kernel. With `/dev/kvm` and Kata or gVisor registered
in Docker, a box or a sealed run can have its own; without them it is refused, never quietly a container. On a host
with no `/dev/kvm`, Kata is refused and a registered gVisor (`runsc`) is used instead: the door says so, and the box
records `isolation=gvisor`, never `microvm`:

```bash
bin/forge/utgard.sh box new myrun --isolation microvm
```

## The three seals

| seal | what the box can reach | when |
|---|---|---|
| `none` | nothing at all | untrusted code you only want to *run* |
| `door` | the rail, and only the rail, through one proxy | the ordinary agent run |
| `open` | the internet | a real build that must install packages — declared, labelled, and short-lived |

`box new` defaults to `door`. `box seal <name> open` says so out loud and records it, because an open box is a decision.

## Limits

- **A container on this host cannot reach a host service until one firewall rule exists.** `ufw` here drops input from a
  bridge, so the door cannot dial the rail. `box probe` prints the exact rule:

  `sudo ufw allow from <the door subnet> to any port <the rail port> proto tcp`

  `box probe` prints it with the real numbers, because a document does not carry an address. Nothing in the box's other
  two laws depends on it: the home, the vault and the key are absent either way.
- `box url` is **loopback only** today. Gate-fronting a box is not built.
- A box is one engine, one machine. The estate is not yet spread across the fleet.
- `--repo` **copies** the work in at `new`. It does not sync afterwards; use `box pull` to bring results out.

## If it does not work

- `error: no container engine` — install Docker or Podman, or set `YMIR_CONTAINER_ENGINE`.
- `new: image utgard-box:latest is missing` — `bin/forge/utgard.sh box build`.
- `new: the box started but its door did not` — the engine's own words are printed under it; usually a taken subnet,
  which the script already retries across eleven neighbours.
- `refused: box X has no door` — it was made with `--seal none` or without a port. Make another with `--port 3000`.
- The rail answers 401 — the vault holds no `LLAMA_SWAP_API_KEY`; `new` warned about this when it started the box.

## The factory inside, the budget, and the estate

Four things the first pass did not have, taken from the full transcript of the talk this feature answers:

- **The factory runs inside the box.** `utgard box factory <name>` copies Smíðja in (its modules, its chains, its config
  shelf), and `utgard box run <name> -- <command>` runs one command there. The image bakes the factory's Python
  dependencies, because a box sealed to one road cannot reach PyPI — a factory that installs itself would work on the
  host and fail in the box.
- **A budget is part of the credential.** `--budget N` caps what the door serves. Past the cap it refuses with the number
  it stopped at, and `box status` shows `spent/budget`. `box revoke <name>` takes the credential back at once — which is
  also what `stop` and `rm` do.
- **Two doors per box.** The application's port and the factory's own (default 4601). `box url` names both and says which
  one answers right now; one global visualizer cannot watch five boxes.
- **The estate in one gesture.** `box estate` lists every live box with both doors and who answers; `enter --all` opens
  one pane per live box, and when herdr is absent it says so and prints what each pane would have run.

Lanes — best of N — are their own page: [utgard-lanes.md](utgard-lanes.md).

## The agents are in the box

A box used to install `pi` and nothing to be: no agents, no skills, no commands. `utgard box new` now seats the harness
with the box — the seat's own agent files, its skills and its commands, plus the project's skill shelf at
`/box/work/.agents/skills`. `utgard box harness <name> --from <dir>` seats a different one; `--no-harness` makes a bare
box on purpose.

The copy travels as a tar extracted by the box's own user, so the agent owns its harness and can replace it — and it is
never a mount, so nothing inside can write home.

## Building elsewhere: a borrowed host, one run, nothing left

A box is still **one engine, one machine** — the estate is not yet spread across the fleet, and neither the phone
(`hand`) nor the machine that holds the record (`heart`) is a build host (`builds: false`). A big build is sent to a
machine whose row says `builds: true`.

**The cycle on a borrowed build host, over ssh:**

1. **Push** the branch. The host needs no credential of yours to build a public repo.
2. **Create a disposable container** for one run — never a long-lived one:
   `docker run -d --name <run> <builder-image> sleep infinity`
3. **Build and test inside it:** `docker exec <run> bash -lc 'git clone <url> -b <branch> /work && cd /work && … && npm test'`.
4. **Read the result** (exit code, test output) back over ssh.
5. **Delete everything:** `docker rm -f <run>`, remove any volume, network, image or temp dir of ours.

**The cleanup check** — run before you leave a borrowed host; every line must print nothing:

```sh
docker ps -a --format '{{.Names}}' | grep -iE 'utgard|box|build' ; docker volume ls ; \
docker network ls ; docker images ; ls /tmp
```

**Nothing of ours is installed there, and nothing of ours stays there** — no Ymir install, no vault, no record.

### Isolation levels

| Where | Isolation | Needs |
|---|---|---|
| container (`runc`) | shared kernel, namespaces | Docker/Podman — the default (`--isolation container`) |
| **microVM** (`--isolation microvm`) | own kernel | `/dev/kvm` **and** Kata or gVisor registered as a Docker runtime; **refused without them**, never quietly a container |
| **gVisor** (`runsc`) | userspace kernel, no hardware virt | only a registered `runsc` runtime — the no-KVM middle ground; `--isolation microvm` on a no-KVM host gives this and names it (plan 462 P2) |
| **Docker Sandboxes** (`sbx`, 2026) | one microVM per agent session: own kernel, private Docker daemon inside the VM, no path to the host daemon, workspace mounts, network allow/deny, credentials injected by a host-side proxy | Linux via **KVM**, or Docker-managed **cloud** sandboxes when a job outgrows the machine |

**Measured on a plain rented VPS (2026-12-17):** no `/dev/kvm`, zero `vmx`/`svm` flags in `/proc/cpuinfo`, Docker with
`runc` only. There a box is a container — a microVM request is refused as the door already specifies. MicroVM-grade
isolation belongs on a KVM-capable machine (a dev/forge desktop with the virtualization extensions exposed), or on
Docker's cloud sandboxes.

**A build-host door, when it is written, must:** resolve the host from the fleet registry and require `builds: true`
(never a `hand`, never the `heart`), create one ephemeral container per run, and prove the cleanup check above before
it calls the run done.

**The door (2026-12-17): `bin/forge/utgard-remote.sh`** — `--run <name> --image <img> [--ttl] [--image-rm] -- "<cmd>"` ·
`--status` · `--rm` · `--cleanup-check` · `--ssh <alias>` when the fleet row's name is not the ssh alias. It resolves
the host from `$YMIR_HOME/hodd/data/fleet.json` and refuses unless `builds: true`; labels the one container
(`utgard.run=<name>`, `utgard.ttl=<ttl>`); removes the container on success (and the image with `--image-rm`); **keeps
the container on failure** for inspection/copy-out and prints the `--rm` line; `--cleanup-check` exits 1 if anything
of ours prints.

## An Android APK on a build host

`bin/forge/utgard-apk.sh` builds one APK in one box and brings it home:

```sh
bin/forge/utgard-apk.sh <build-host> --ssh <alias> --repo <owner/name> --ref <tag> --app <label> \
    --prop <appUrl>=https://<app>.invalid/
```

- The host's fleet row must say `builds: true`. **One APK build at a time**: a running box labelled `utgard.kind=apk`
  refuses a second.
- The box is named `utgard-<run>` and labelled `utgard.run=<run>`, capped at 6 GB and 4 CPUs. Inside it: JDK 17 (the
  `eclipse-temurin:17-jdk` image), the Android SDK downloaded into the box, an anonymous clone of the tag, and Gradle
  with one worker and no daemon.
- **Harvest before delete.** The APK, its sha256 and the build log are copied to `~/apk/<app>-<ref>/` here, and the
  checksum is verified on both ends. Then the box, its temp folder and the image (only if this run pulled it) are
  deleted by name. The cleanup proof (`--cleanup-check <run>`) must print nothing, or the run exits 4.
- **No private value goes to a shared build host:** no signing key (the build signs with the Android debug key) and no
  operator address. `--prop` travels over stdin into the box, never to the host's disk. On a shared host, give it a
  neutral placeholder (`https://<app>.invalid/`). That APK proves the build; it is not the release. A release that bakes
  in the real address is built where that address lives.
- Two ssh connections carry the run: one shared master (`ControlMaster` socket) for the status, copy-out and
  cleanup calls — retried up to three times when it drops — and one separate connection for the build stream, so a
  stdin-fed session cannot hang the master. A hardened host's fail2ban counts connections.

## The heart does not build

`bin/forge/heavy-build-guard.sh` sits in every PreToolUse seam: Claude (`bin/gates/checks/claude-pretool.sh` and the
worker/judge profiles under `.agents/harnesses/`), Pi (`.pi/extensions/syn-turnend-guard.ts`), Codex
(`.codex/hooks.json`), OpenCode (`.agents/harness/opencode/plugins/syn-pretool-check.js`) and Cursor
(`.cursor/hooks.json`). A `gradlew` or `gradle` task, `tauri build` or `next build`, at the start of a command or under
`bash -c`, `flock`, `timeout`, `npx` or `pnpm exec`, is:

- **refused** on a machine whose fleet row says `builds: false`. The message names `utgard-apk.sh` and
  `utgard-remote.sh`;
- on a build host, **refused unless it runs in a lane** (`heavy-build-guard.sh run -- <cmd>` or
  `bin/heavy-slot.sh run -- <cmd>`). `run` also refuses when less than `YMIR_BUILD_MIN_FREE_MB` (4096) is available;
- **allowed** on a machine with no fleet row, and when the operator sets `YMIR_BUILD_GUARD=off`.

A heredoc's body is data, not a command, and is not read. `gradlew --stop` and `--version` pass.

## Keep the work: the delete-order law

A container's writable layer dies with the container; `--rm` also takes its anonymous volumes; a named volume
outlives the container but belongs to whoever's host it is — and a box has its own vanishing point. **Work is only
durable once it is pushed (or pulled out).** The order is fixed:

1. **Branch before you change anything**, commit early and often (`git add -A && git commit`).
2. **Push the branch to a remote** (or, in a box, `box pull <name> /box/work <dest>`), and check that it landed.
3. **Only then delete.** A clean tree is the precondition of every `rm`:
   `git status --porcelain` prints nothing **and** `git log @{u}..` prints nothing (every commit is on the remote).
4. If push is impossible, write a **bundle** first: `git bundle create /tmp/work.bundle --all` and copy it out
   (`docker cp <c>:/tmp/work.bundle .`), then delete.

The door already enforces the last step where it can: `box rm` refuses while the box holds a commit nobody has pulled
home, `box gc` keeps such a box and says so, and `--discard` is the explicit "I mean it".

**Never run a global sweep on a shared host.** `docker system prune -a`, `docker volume prune --all`,
`docker rm $(docker ps -aq)`, `docker rmi $(docker images -q)` delete other people's containers, volumes, images and
networks — on a shared machine that is damage, not cleanup. Delete by **name** or by **label**::

```sh
docker rm -f $(docker ps -aq --filter label=utgard.run=<run>)
docker volume rm <named-volume-of-ours>
```

**Label everything you create** (`--label utgard.run=<name> --label utgard.ttl=<date>`) so the cleanup can find
exactly yours and nobody else's. Prefer a **named container** for a real build: `--rm` hides the container when the
build fails or the process exits, leaving nothing to inspect; a named one can be looked at, copied out from, and then
removed. `docker rm -f` is a kill without a final breath — stop, copy out, then remove.

## CHANGE LOG

- **2026-11-06** — Carved. The box, the door, the three seals, and the one firewall rule that is owed before a box can
  reach the rail.
- **2026-12-14** — plan 402: `rm` guards unpulled commits, the probe proves three more laws and exits 1 on a broken
  one, and `--isolation microvm`.
- **2026-12-17** — building elsewhere: the borrowed-host cycle (push → disposable container → build/test → delete →
  verify), the isolation levels (container · microVM · gVisor · Docker Sandboxes), and what a build-host door must prove.
- **2026-12-17 (later)** — keep the work: the delete-order law (branch → commit → push or pull → clean tree →
  delete; bundle fallback; never a global prune on a shared host; labels; named containers over `--rm`).
- **2026-12-17 (later 2)** — the build-host door: `bin/forge/utgard-remote.sh` (run · status · rm · cleanup-check;
  keeps the container on failure, removes on success; refuses a host that is not `builds: true`).
- **2026-12-25** — forseti seat, errand ymir-462-frankfurt-utgard-canary (plan 462 P2, P3 and the heart guard): the APK
  door `utgard-apk.sh`, the heavy-build guard in the PreToolUse seam, and gVisor named as the no-KVM wall. Source: plan
  462 and its PR.
- **2026-12-25 (rework)** — forseti seat, errand rework-1319-59f4bd9: folded the four dated sections that sat after
  this log into the body (RULES/06), moved the stray 2026-12-17 (later 2) entry into the log, corrected the ssh claim
  to two connections (shared master plus the build stream), and named every PreToolUse seam that carries the
  heavy-build guard. Source: judge rework items on PR #1319.
