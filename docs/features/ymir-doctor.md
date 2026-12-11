# ymir doctor — is this seat healthy?

> **Status: live.** The first verb of the Ymir core (plan 318, step 1).

## What it is

One command that asks a machine whether it is what it claims to be, and answers in one table. It reads
only; it changes nothing.

| Check | What fails it |
|---|---|
| `currency` | the source clone, the home or the runtime pin is behind its origin, or origin could not be read |
| `units` | a systemd user unit's `ExecStart` names a file that is not there (`STALE`) |
| `mcp` | a record door (well, bolthorn, skuld, snotra) does not answer an MCP `initialize` |
| `a2a` | the a2a directory does not answer with its agent list |
| `arm` | no session holds the arm |
| `one-home` | `bin/seat/valknut-load.sh --check` is red |

The heart's record doors and a2a directory ask every other machine for its door token. `doctor` reads
this seat's token with `bin/ward/door-token.sh emit`, sends it to the heart's address only, and never
prints it. A seat with no token gets `HTTP 401` with the reason beside it.

## What you need

`git` and [uv](https://docs.astral.sh/uv/). uv reads `pyproject.toml`, `uv.lock` and `.python-version`,
and fetches that Python by itself.

## The commands

```bash
bin/ymir doctor
```

The output is a TOON table, one row each, then a verdict line:

```
doctor[3]{check,target,status,detail}:
  "currency","repo","FAIL","~/ymir is 3 commit(s) behind origin/main. git -C ~/ymir pull --ff-only"
  "units","systemd","OK","14 user units, every ExecStart file present"
  "arm","rodd","OK","held by <seat>"
verdict: FAIL — 1 failing of 3
```

`OK` passed. `SKIP` does not apply to this machine, and says why. `FAIL` and `STALE` make the exit
code 1.

On another machine of your fleet, run it over ssh in a login shell, so `PATH` is the one your seat uses:

```bash
ssh <user>@<host> 'bash -lc "~/ymir-runtime/bin/ymir doctor"'
```

## Settings

Every path, address and port comes from one resolver (`ymir/resolve.py`): the environment first, then
what the machine recorded, then one documented default.

| Setting | Overrides |
|---|---|
| `YMIR_HOME`, `YMIR_STATE_DIR` | the home and its state folder |
| `YMIR_REPO`, `YMIR_RUNTIME_DIR` | the source clone and the runtime pin |
| `YMIR_HOST`, `YMIR_HEART` | this machine's name in the fleet registry, and the heart |
| `YMIR_RECORD_WELL_URL` (`_BOLTHORN_`, `_SKULD_`, `_SNOTRA_`) | where a record door is |
| `A2A_DIRECTORY` | where the a2a directory is |
| `YMIR_DOCTOR_TIMEOUT` | seconds each probe may take (default 20; the one-home check gets ten times that) |

## Limits

- It repairs nothing. Each failing row names the file, the address or the command to run.
- A record door or a2a directory that nothing declares (no wiring, no fleet registry) and that is not
  up is a `SKIP`: a machine on its own owes no fleet.
- The unit check judges the program and, behind an interpreter, its script. Other arguments are not
  checked, because a program may create the file it is given.
- Currency asks origin with `git ls-remote`. With no network the row is `FAIL … unverified`.

## If it does not work

| You see | Do |
|---|---|
| `uv: not found` | install uv, then run it again |
| `ymir: the fleet registry … cannot be read` | fix the JSON in the file it names |
| `no Ymir tree at or above …` | set `YMIR_ROOT` to your Ymir tree |
