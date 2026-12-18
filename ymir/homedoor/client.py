"""A seat's side: every write is journaled first, then sent to the heart in order.

The heart being down is not a different code path: the journal simply does not drain. The seat's
clone is a backup, moved forward from the heart's commits; a file the seat has changed and not yet
shipped is never overwritten, and keeps the base it was edited from.

Local state (this seat's own, never in the home): journal/ · refused/ · taken/ · state.json
"""
from __future__ import annotations

import base64
import hashlib
import json
import os
import subprocess
import tempfile
import time
import uuid
from collections import Counter
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlsplit
from urllib.request import ProxyHandler, Request, build_opener

from ymir.homedoor.common import (ABSENT, DoorError, Repo, _logical, hold_reason, is_append_only, is_log,
                                  is_retired_runtime, locked, safe_path, write_atomic)

LOOPBACK_HOSTS = ("127.0.0.1", "localhost", "::1")
CHUNK = 4 * 1024 * 1024


class Down(Exception):
    """The heart did not answer, or could not apply the request now. The write stays queued."""


class Heart:
    def __init__(self, url: str, token=lambda: "", timeout: float = 90):
        self.url, self.token, self.timeout = url.rstrip("/"), token, timeout
        # never through a proxy: the token goes to the heart and nowhere else
        self.opener = build_opener(ProxyHandler({}))

    def call(self, path: str, body: dict | None = None, raw: bool = False, timeout: float | None = None):
        request = Request(self.url + path, data=None if body is None else json.dumps(body).encode(),
                          headers={"Content-Type": "application/json"})
        if urlsplit(self.url).hostname not in LOOPBACK_HOSTS:
            token = self.token()
            if token:
                request.add_header("Authorization", token)
        try:
            with self.opener.open(request, timeout=timeout or self.timeout) as answer:
                data = answer.read()
        except HTTPError as error:
            try:
                said = json.loads(error.read())
            except (ValueError, OSError):
                said = {}
            message = said.pop("error", f"the heart answered HTTP {error.code}")
            # 401: the token is not accepted yet; 5xx: the heart cannot do it now. Both are retried.
            if error.code == 401 or error.code >= 500:
                raise Down(message) from error
            raise DoorError(message, error.code, **said) from error
        except (URLError, OSError, TimeoutError) as error:
            raise Down(f"the heart does not answer ({getattr(error, 'reason', error)})") from error
        return data if raw else json.loads(data)


class Seat:
    def __init__(self, home: Path, state: Path, heart: Heart, name: str):
        self.home, self.state, self.heart, self.name = Path(home), Path(state), heart, name
        self.repo = Repo(self.home)
        for sub in ("journal", "refused", "taken"):
            (self.state / sub).mkdir(parents=True, exist_ok=True)

    # ── the seat's notes ─────────────────────────────────────────────────────
    def notes(self) -> dict:
        try:
            notes = json.loads((self.state / "state.json").read_text())
        except (OSError, ValueError):
            notes = {}
        for key, empty in (("held", {}), ("known", {}), ("refreshed_at", 0), ("seq", 0)):
            notes.setdefault(key, empty)
        return notes

    def save(self, notes: dict) -> None:
        write_atomic(self.state / "state.json", json.dumps(notes, indent=1).encode())

    def lock(self):
        return locked(self.state / "lock")

    # ── the journal ──────────────────────────────────────────────────────────
    def pending(self) -> list[tuple[Path, dict]]:
        return [(f, json.loads(f.read_text())) for f in sorted((self.state / "journal").glob("*.json"))]

    def refused(self) -> list[Path]:
        return sorted((self.state / "refused").glob("*.json"))

    def refused_paths(self, entry: dict) -> set[str]:
        """The files a refused entry was about."""
        body = entry.get("body") or {}
        if body.get("path"):
            return {str(body["path"])}
        return {str(row.get("path")) for row in body.get("files") or [] if isinstance(row, dict) and row.get("path")}

    def clear_refused(self, rels: set[str]) -> int:
        """A path that has been mended (`take`, then shipped) or has landed again waits for no hand.

        Its entry is not deleted — it is moved to refused/handled/ with the rest of the settled ones (Rule 11),
        so the record of the refusal stays and the canary stops asking for a hand it already has.
        """
        cleared = 0
        for file in self.refused():
            try:
                entry = json.loads(file.read_text())
            except (OSError, ValueError):
                continue
            if not self.refused_paths(entry) & rels:
                continue
            handled = self.state / "refused" / "handled" / file.name
            handled.parent.mkdir(parents=True, exist_ok=True)
            file.replace(handled)
            cleared += 1
        return cleared

    def _queue(self, notes: dict, kind: str, body: dict) -> str:
        notes["seq"] += 1
        key = f"{self.name}:{notes['seq']}:{uuid.uuid4().hex}"
        entry = {"kind": kind, "ts": int(time.time()), "body": {**body, "id": key, "seat": self.name}}
        # the sequence is saved before the entry: a number is never used twice
        self.save(notes)
        write_atomic(self.state / "journal" / f"{notes['seq']:012d}.json", json.dumps(entry).encode())
        return key

    def _rebase_entry(self, entry: dict, stale: list[dict]) -> bool:
        """Re-base a stale write on the heart's newest copy by a clean three-way merge (plan 442).
        Returns True when every stale file merged cleanly and the entry can be sent again."""
        rows = entry.get("body", {}).get("files") or []
        by_path = {row.get("path"): row for row in rows if isinstance(row, dict)}
        for item in stale:
            rel = item.get("path")
            row = by_path.get(rel)
            if row is None:
                return False
            answer = self.heart.call("/v1/read?" + urlencode({"path": rel}))
            theirs = base64.b64decode(answer.get("content") or "")
            ours = base64.b64decode(row.get("content") or "")
            if ours == theirs:
                row["base"], row["content"] = answer["hash"], base64.b64encode(ours).decode()
                continue
            base = row.get("base")
            if base == ABSENT:
                return False
            try:
                base_data = self.repo.content(base)
            except DoorError:
                return False
            with tempfile.TemporaryDirectory() as tmp:
                files = {name: Path(tmp) / name for name in ("ours", "base", "theirs")}
                files["ours"].write_bytes(ours)
                files["base"].write_bytes(base_data)
                files["theirs"].write_bytes(theirs)
                done = subprocess.run(["git", "merge-file", "-p", str(files["ours"]), str(files["base"]),
                                       str(files["theirs"])], capture_output=True)
            if done.returncode != 0:
                return False
            row["base"] = answer["hash"]
            row["content"] = base64.b64encode(done.stdout).decode()
        return True

    def flush(self) -> dict:
        """Send the journal, oldest first. Stops at the first sign the heart is away; a stale write is
        rebased on the heart's copy and tried again (plan 442); a conflict waits in refused/ with its reason."""
        report = {"sent": [], "refused": [], "down": "", "rebased": 0}
        notes = self.notes()
        for file, entry in self.pending():
            attempt, answer = 0, None
            while attempt < 3 and answer is None:
                try:
                    answer = self.heart.call(f"/v1/{entry['kind']}", entry["body"])
                except Down as why:
                    report["down"] = str(why)
                    break
                except DoorError as why:
                    if why.status == 409 and why.extra.get("stale") and self._rebase_entry(entry, why.extra["stale"]):
                        write_atomic(file, json.dumps(entry).encode())
                        report["rebased"] += 1
                        attempt += 1
                        continue
                    entry["why"] = str(why)
                    write_atomic(self.state / "refused" / file.name, json.dumps(entry).encode())
                    file.unlink()
                    report["refused"].append(str(why))
                    break
            if report["down"] and answer is None:
                break
            if answer is None:
                continue
            for rel, blob in answer.get("hashes", {}).items():
                notes["known"][rel] = {"hash": blob, "commit": answer["commit"]}
                notes["held"].pop(rel, None)
            report["sent"].append(entry["body"]["id"])
            self.save(notes)
            file.unlink()
            self.clear_refused(self.refused_paths(entry))   # it landed: nothing about it waits for a hand
        return report

    # ── what a seat sends ────────────────────────────────────────────────────
    def queued_content(self) -> dict[str, str]:
        """path -> the newest content (base64) still waiting in the journal."""
        return {row["path"]: row["content"] for _, e in self.pending() for row in e["body"].get("files", [])}

    def base_of(self, rel: str, notes: dict, head: dict[str, str], queued: dict[str, str]) -> str:
        """The hash the seat's edit was made from. head is blobs("HEAD"), queued is queued_content()."""
        if rel in queued:
            return self.repo.hash_bytes(rel, base64.b64decode(queued[rel]))
        known = notes["known"].get(rel)
        if known and not self.repo.is_ancestor(known["commit"], "HEAD"):
            return known["hash"]
        return notes["held"].get(rel) or head.get(rel, ABSENT)

    def _taken_file(self, rel: str) -> Path:
        return self.state / "taken" / hashlib.sha256(rel.encode()).hexdigest()

    def new_lines(self, rel: str, local: bytes, notes: dict, head: dict[str, str],
                  queued: dict[str, str]) -> tuple[bytes, bytes] | None:
        """(lines not yet queued, the log as queued after this), or None when the file was
        edited rather than appended to."""
        taken = self._taken_file(rel)
        before = taken.read_bytes() if taken.is_file() else self.repo.content(self.base_of(rel, notes, head, queued))
        if local.startswith(before):
            tail = local[len(before):]
            tail = tail[:tail.rfind(b"\n") + 1]        # a half-written line waits for the next pass
            return tail, before + tail
        if not is_log(rel):
            return None
        have = Counter(before.splitlines(keepends=True))
        added = []
        for line in local.splitlines(keepends=True):
            if have[line]:
                have[line] -= 1
            elif line.endswith(b"\n"):
                added.append(line)
        return b"".join(added), local

    def _queue_append(self, notes: dict, rel: str, tail: bytes, after: bytes, message: str) -> int:
        count, start = 0, 0
        while start < len(tail):
            end = len(tail) if len(tail) - start <= CHUNK else tail.rfind(b"\n", start, start + CHUNK) + 1
            end = end if end > start else len(tail)
            self._queue(notes, "append", {"path": rel, "message": message,
                                          "content": base64.b64encode(tail[start:end]).decode()})
            count, start = count + 1, end
        write_atomic(self._taken_file(rel), after)
        return count

    def changed_files(self, named: str) -> list[str]:
        rel = safe_path(self.home, named.rstrip("/"))
        target = self.home / rel
        if target.is_dir():
            listed = self.repo.run("ls-files", "-z", "-m", "-o", "--exclude-standard", "--", rel).stdout
            return sorted({p for p in listed.decode().split("\0") if p and (self.home / p).is_file()})
        if not target.is_file():
            if self.repo.tracked(rel):
                raise DoorError(f"refusing to delete tracked {rel} (Rule 11 — retire by moving)")
            raise DoorError(f"no such file in the home: {rel}")
        if self.repo.ignored(rel):
            raise DoorError(f"{rel} is ignored by the home — nothing new there enters by this door")
        return [rel]

    def queue_paths(self, message: str, paths: list[str]) -> int:
        """Journal the named paths: logs as appends, everything else as one base-checked write."""
        with self.lock():
            return self._queue_files(message, [r for named in paths for r in self.changed_files(named)])

    def _queue_files(self, message: str, rels: list[str]) -> int:
        """Under the lock. git is asked about all the files at once, never once a file."""
        if not rels:
            return 0
        notes = self.notes()
        attrs, hashes = self.repo.attrs(rels), self.repo.file_hashes(rels)
        contents = self.repo.cleaned_all(rels, attrs, hashes)
        head, waiting = self.repo.blobs("HEAD"), self.queued_content()
        queued, writes = 0, []
        for rel in rels:
            local = contents[rel]
            if is_append_only(self.repo, rel, attrs[rel]["merge"]):
                found = self.new_lines(rel, local, notes, head, waiting)
                if found is not None:
                    if found[0]:
                        queued += self._queue_append(notes, rel, found[0], found[1], message)
                    continue
            base = self.base_of(rel, notes, head, waiting)
            mine = self.repo.hash_bytes(rel, local) if attrs[rel]["filter"] else hashes[rel]
            if mine != base:
                writes.append({"path": rel, "base": base, "content": base64.b64encode(local).decode()})
        if writes:
            self._queue(notes, "write", {"message": message, "files": writes})
            queued += 1
        return queued

    def collect_logs(self) -> int:
        """The logs the house writes by itself (runes, messages, the daily) travel without a ship."""
        listed = self.repo.run("ls-files", "-z", "-m", "-o", "--exclude-standard").stdout.decode()
        here = [p for p in sorted(set(listed.split("\0"))) if p and (self.home / p).is_file()]
        # only a log, a daily file or a union-merged path can pass: ask git about nothing else
        attrs = self.repo.attrs([p for p in here if is_log_or_daily(p)])
        why = {name: self.repo.no_filter(name) for name in {a["filter"] for a in attrs.values()}}
        logs = [safe_path(self.home, p) for p, a in attrs.items()
                if is_append_only(self.repo, p, a["merge"]) and not why[a["filter"]]]
        if not logs:
            return 0
        with self.lock():
            return self._queue_files("records: the seat's logs", logs)

    def append(self, rel: str, text: bytes) -> dict:
        """One line straight to a log on the heart (journaled like every write)."""
        rel = safe_path(self.home, rel)
        with self.lock():
            self._queue(self.notes(), "append", {"path": rel, "content": base64.b64encode(text).decode()})
            return self.flush()

    def ship(self, message: str, paths: list[str]) -> dict:
        queued = self.queue_paths(message, paths)
        with self.lock():
            report = self.flush()
        report["queued"] = queued
        if not report["down"]:
            self.try_refresh()
        report["depth"] = len(self.pending())
        return report

    # ── the backup ───────────────────────────────────────────────────────────
    def fetch_head(self) -> str:
        head = self.heart.call("/health")["head"]
        if not self.repo.has_commit(head):
            haves = [self.repo.out("rev-parse", r) for r in ("HEAD", "refs/remotes/heart/main", "refs/remotes/origin/main")
                     if self.repo.ok("rev-parse", "-q", "--verify", r)]
            bundle = self.heart.call("/v1/bundle?" + urlencode([("have", h) for h in haves]), raw=True, timeout=600)
            if bundle:
                with tempfile.NamedTemporaryFile(suffix=".bundle") as file:
                    file.write(bundle)
                    file.flush()
                    self.repo.run("fetch", "-q", file.name, "HEAD")
            if not self.repo.has_commit(head):
                raise Down("the heart's newest commit did not arrive")
        self.repo.run("update-ref", "refs/remotes/heart/main", head)
        return head

    def refresh(self) -> dict:
        """Move the backup to the heart's head. A file changed here and not on the heart yet stays.

        The decision is recorded in state.json before a file is touched, every file is written
        before HEAD moves, and the record is cleared last: a refresh cut short (the session-start
        timeout, a killed canary probe, a crash) is finished by the next one from the head it was
        planned from. Moving HEAD first would leave the heart's newer files behind as stale
        working copies, which the next ship would send back over the heart's own text.
        """
        with self.lock():
            notes = self.notes()
            if notes.get("refreshing"):          # a refresh was cut short: finish it before planning
                self._apply(notes, notes["refreshing"], resume=True)
            new = self.fetch_head()
            notes = self.notes()
            plan = self._plan(notes, new)
            notes["refreshing"] = plan
            self.save(notes)
            report = self._apply(notes, plan)
            report["restored"] = self._restore_missing()
            return report

    def _restore_missing(self) -> list[str]:
        """Under the lock. A tracked file missing on a seat is put back (Rule 11, P-0154).

        A seat cannot ship a removal, so a file the heart still holds and this tree lacks was taken by
        something local: a move by a migration or a retiring sweep, a cleanup that removed a folder.
        Left alone it stayed gone for good. Only the missing file is written; whatever was made by the
        move stays. Each restore is logged with its time, which is how the taker is found. A retired
        runtime path is not restored: it was retired to the state shelf on purpose (plan 442)."""
        gone = [p for p in self.repo.run("ls-files", "-z", "-d").stdout.decode().split("\0")
                if p and not is_retired_runtime(p)]
        if not gone:
            return []
        self.repo.run("checkout", "-q", "HEAD", "--pathspec-from-file=-", "--pathspec-file-nul",
                      input="".join(f"{rel}\0" for rel in gone).encode())
        notes = self.notes()
        for rel in gone:
            notes["held"].pop(rel, None)
        self.save(notes)
        stamp = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
        with open(self.state / "restored.log", "a", encoding="utf-8") as log:
            log.writelines(f"{stamp} {rel}\n" for rel in gone)
        return gone

    def _plan(self, notes: dict, new: str) -> dict:
        """What the move from HEAD to the heart's head does to this seat's files."""
        old = self.repo.head()
        if self.repo.ok("rev-parse", "-q", "--verify", "MERGE_HEAD"):
            raise DoorError("a merge is open in this seat's home — finish it first", 3)
        if not self.repo.ok("merge-base", old, new):
            raise DoorError("this home shares no history with the heart's", 3)
        fork = self.repo.out("merge-base", old, new)
        local_commits = self._diff(fork, old)
        waiting = {row["path"] for _, e in self.pending() for row in e["body"].get("files", [])}
        waiting |= {e["body"]["path"] for _, e in self.pending() if e["kind"] == "append"}
        update, remove, held, tails = [], [], dict(notes["held"]), {}
        seen, bases = {}, {}
        # Retired runtime paths are never held or walked again (plan 442, P-0197): archive a copy
        # outside the record once and drop them from the held set.
        for rel in [r for r in held if is_retired_runtime(r)]:
            held.pop(rel, None)
            if (self.home / rel).is_file():
                archive = self.state / "retired" / rel
                if not archive.is_file():
                    write_atomic(archive, (self.home / rel).read_bytes())
        rels = sorted(r for r in (self._diff(fork, new) | local_commits | set(held)) if not is_retired_runtime(r))
        # every file's blobs, hash and attributes in one pass: a seat can hold thousands of files
        in_new, in_old, in_fork = self.repo.blobs(new), self.repo.blobs(old), self.repo.blobs(fork)
        mine_of = self.repo.file_hashes(rels)
        attrs = self.repo.attrs([r for r in rels if mine_of[r] != in_new.get(r, ABSENT)])
        head, queued = self.repo.blobs("HEAD"), self.queued_content()
        for rel in rels:
            theirs, mine = in_new.get(rel, ABSENT), mine_of[rel]
            was = held.pop(rel, None) or in_fork.get(rel, ABSENT)
            known = notes["known"].get(rel, {}).get("hash")
            if mine == theirs:
                continue
            clean = mine == was or mine == known or (rel not in local_commits and mine == in_old.get(rel, ABSENT))
            if (not clean and (self.home / rel).is_file() and rel not in waiting
                    and is_append_only(self.repo, rel, attrs[rel]["merge"])):
                local = self.repo.cleaned_all([rel], attrs, mine_of)[rel]
                found = self.new_lines(rel, local, notes, head, queued)
                if found is not None:
                    taken = self._taken_file(rel)
                    # lines never queued are carried over onto the heart's copy
                    tails[rel] = found[0] if taken.is_file() or rel not in local_commits else b""
                    clean = rel not in local_commits or taken.is_file()
            if clean:
                (update if theirs != ABSENT else remove).append(rel)
                seen[rel], bases[rel] = mine, was
            else:
                held[rel] = was
        for rel in tails:
            seen.setdefault(rel, mine_of[rel])
            bases.setdefault(rel, held.get(rel) or in_fork.get(rel, ABSENT))
        return {"old": old, "new": new, "update": update, "remove": remove, "held": held,
                "tails": {r: base64.b64encode(t).decode() for r, t in tails.items()},
                "seen": seen, "bases": bases}

    def _still_planned(self, plan: dict) -> dict:
        """A resumed plan touches a file only while it is as planned or already done.

        Between a cut refresh and the next pass the seat may edit a planned file; writing the
        heart's copy over it would lose that edit without a word. Such a file is held with its
        base instead, as the normal plan holds any file changed here and not on the heart."""
        new, seen, bases = plan["new"], plan.get("seen", {}), plan.get("bases", {})
        update, remove, tails, held = [], [], dict(plan["tails"]), dict(plan["held"])
        for rel in plan["update"] + plan["remove"] + sorted(set(tails) - set(plan["update"] + plan["remove"])):
            theirs = self.repo.blob(new, rel)
            done = {theirs}
            if rel in tails:
                body = b"" if rel in plan["remove"] else self.repo.content(theirs)
                done = {self.repo.hash_bytes(rel, body + base64.b64decode(tails[rel]))}
            now = self.repo.file_hash(rel)
            if rel not in seen or now == seen[rel] or now in done:
                if rel in plan["update"]:
                    update.append(rel)
                elif rel in plan["remove"]:
                    remove.append(rel)
                continue
            tails.pop(rel, None)
            held[rel] = bases.get(rel) or self.repo.blob(plan["old"], rel)
        return {**plan, "update": update, "remove": remove, "tails": tails, "held": held}

    def _apply(self, notes: dict, plan: dict, resume: bool = False) -> dict:
        """Do a planned refresh, twice if need be: every step writes the same bytes again."""
        if resume:
            plan = self._still_planned(plan)
        old, new, update, remove, tails = (plan["old"], plan["new"], plan["update"], plan["remove"],
                                           plan["tails"])
        if update:     # an empty list would not be "no file" to checkout
            self.repo.run("checkout", "-q", new, "--pathspec-from-file=-", "--pathspec-file-nul",
                          input="".join(f"{rel}\0" for rel in update).encode())
        for rel in remove:
            (self.home / rel).unlink(missing_ok=True)
        for rel, tail in tails.items():
            # the seat's lines never queued ride on the heart's copy; the whole file is written, so
            # finishing an interrupted refresh writes the same bytes instead of appending them twice
            body = b"" if rel in remove else self.repo.content(self.repo.blob(new, rel))
            write_atomic(self.home / rel, body + base64.b64decode(tail))
        for rel in set(update) | set(remove):
            self._taken_file(rel).unlink(missing_ok=True)
        if old != new:
            if not self.repo.is_ancestor(old, new):
                self.repo.run("update-ref", f"refs/ymir/before-door/{int(time.time())}", old)
            # HEAD moves only once every file is written, and the index with it: a crash here
            # leaves files that already match new, never files that trail it
            self.repo.run("reset", "-q", new)      # HEAD and index only; no file is touched
        notes["held"] = dict(plan["held"])
        notes["known"] = {r: k for r, k in notes["known"].items() if not self.repo.is_ancestor(k["commit"], new)}
        notes["refreshed_at"], notes["head"] = int(time.time()), new
        notes.pop("refreshing", None)
        self.save(notes)
        return {"head": new, "updated": len(update) + len(remove), "held": sorted(plan["held"])}

    def _diff(self, a: str, b: str) -> set[str]:
        listed = self.repo.run("diff", "--name-only", "--no-renames", "-z", a, b).stdout.decode()
        return {p for p in listed.split("\0") if p}

    def try_refresh(self) -> tuple[dict | None, str]:
        try:
            return self.refresh(), ""
        except (Down, DoorError) as why:
            return None, str(why)

    def sync(self) -> dict:
        """One cycle: queue the logs, flush, refresh the backup. The timer and session start run it."""
        self.collect_logs()
        with self.lock():
            report = self.flush()
        refreshed, why = (None, report["down"]) if report["down"] else self.try_refresh()
        report.update(refreshed=refreshed, why=why, depth=len(self.pending()), refused_total=len(self.refused()))
        return report

    def take(self, rel: str) -> Path | None:
        """After a refused write: set this seat's version aside and put the heart's copy in its
        place, so the change can be made again on top of it. Returns where the old version went."""
        rel = safe_path(self.home, rel)
        answer = self.heart.call("/v1/read?" + urlencode({"path": rel}))
        if answer["hash"] == ABSENT:
            raise DoorError(f"the heart has no {rel}")
        with self.lock():
            file, aside = self.home / rel, None
            if file.is_file():
                aside = self.state / "aside" / f"{int(time.time())}-{rel.replace('/', '__')}"
                write_atomic(aside, file.read_bytes())
            write_atomic(file, base64.b64decode(answer["content"]))
            notes = self.notes()
            notes["held"].pop(rel, None)
            notes["known"][rel] = {"hash": answer["hash"], "commit": answer["head"]}
            # the notes that hold the base are durable before the marker they replace is dropped
            self.save(notes)
            self._taken_file(rel).unlink(missing_ok=True)
            self.clear_refused({rel})       # taken and about to be edited: the refusal is answered
        return aside

    def settle_refused(self, since: set[Path]) -> None:
        """A caller that handles its own refusal (a lost claim) leaves nothing waiting for a hand."""
        for file in set(self.refused()) - since:
            handled = self.state / "refused" / "handled" / file.name
            handled.parent.mkdir(exist_ok=True)
            file.replace(handled)

    # ── the plan number ──────────────────────────────────────────────────────
    def claim_plan(self, ledger: str, name: str, body: str, row: str, seed: str, floor: int) -> dict:
        """Not journaled: a number cannot be promised while the one writer is away."""
        answer = self.heart.call("/v1/plan", {
            "id": f"{self.name}:plan:{uuid.uuid4().hex}", "seat": self.name, "ledger": ledger,
            "name": name, "body": body, "row": row, "seed": seed, "floor": floor})
        readme = self.home / ledger / "README.md"
        if readme.is_file() and not self.repo.tracked(f"{ledger}/README.md") and readme.read_text() == seed:
            readme.unlink()      # the shelf's first index now lives on the heart
        _, why = self.try_refresh()
        answer["backup"] = why
        return answer

    # ── the one-time migration ───────────────────────────────────────────────
    def uncommitted(self) -> list[str]:
        """Every file this seat holds that its last shared commit does not."""
        try:
            self.fetch_head()
            fork = self.repo.out("merge-base", "HEAD", "refs/remotes/heart/main")
        except (Down, DoorError):
            fork = "HEAD"
        modified = self.repo.run("diff", "--name-only", "--no-renames", "-z", fork).stdout.decode()
        untracked = self.repo.run("ls-files", "-z", "-o", "--exclude-standard").stdout.decode()
        return sorted({p for p in (modified + untracked).split("\0") if p})

    def migrate(self, apply: bool) -> dict:
        """Send this seat's unshared files through the door once, by name, with the holds."""
        send, held = [], []
        for rel in self.uncommitted():
            file = self.home / rel
            if not file.is_file():
                held.append((rel, "deleted here — a file is retired by moving it (Rule 11)"))
                continue
            if self.repo.unfiltered(rel):
                held.append((rel, "this seat cannot redact it"))
                continue
            reason = hold_reason(rel, file.read_bytes())
            if not reason and file.stat().st_size > 8 * 1024 * 1024:
                reason = "larger than 8 MiB"
            if reason:
                held.append((rel, reason))
            else:
                send.append(rel)
        report = {"send": send, "held": held, "applied": False}
        if apply and send:
            try:
                head = self.fetch_head()
                fork = self.repo.out("merge-base", "HEAD", head)
            except Down:
                fork = self.repo.head()
            with self.lock():
                notes = self.notes()
                # a file this seat committed and never pushed was edited from the shared commit
                for rel in send:
                    if self.repo.blob("HEAD", rel) != self.repo.blob(fork, rel):
                        notes["held"][rel] = self.repo.blob(fork, rel)
                self.save(notes)
            # one write per file: a stale one is refused alone and does not hold the rest back
            for rel in send:
                self.queue_paths(f"home: {self.name} moves {rel} to the heart", [rel])
            with self.lock():
                report["flush"] = self.flush()
            if not report["flush"]["down"]:
                self.try_refresh()
            report["applied"] = True
        return report


def is_log_or_daily(rel: str) -> bool:
    return is_log(rel) or _logical(rel).startswith("hodd/memory/daily/")


def ward_header(root: Path):
    """This seat's bearer header, from the ward's own reader. Never printed, never stored."""
    said: list[str] = []

    def get() -> str:
        if said:
            return said[0]
        done = subprocess.run(["python3", str(root / "bin" / "ward" / "door_ward.py"), "header"],
                              capture_output=True, text=True, timeout=60)
        header = done.stdout.strip() if done.returncode == 0 else ""
        if header:
            said.append(header)
        return header

    return get
