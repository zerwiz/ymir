"""The home door, against real git repositories and a real listener on loopback.

The four proofs of the errand come first: a stale write is refused, an append never conflicts, the
journal flushes in order after an outage, and a plan number is unique under two seats at once.
"""
from __future__ import annotations

import base64
import json
import os
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

import pytest

from ymir.homedoor import cli, client, server
from ymir.homedoor.common import hold_reason

LOG = "hodd/memory/comms/telegram.jsonl"
DOC = "hodd/notes.md"
LEDGER = "svartalfaheim/r/projects/p/plans"


def git(path: Path, *args: str) -> str:
    return subprocess.run(["git", "-C", str(path), *args], check=True, capture_output=True, text=True).stdout.strip()


def identify(path: Path) -> None:
    for key, value in (("user.name", "tester"), ("user.email", "tester@example.org"), ("commit.gpgsign", "false")):
        git(path, "config", key, value)


def free_port() -> int:
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


class Fleet:
    def __init__(self, tmp: Path):
        self.tmp, self.port, self.server = tmp, free_port(), None
        self.heart = tmp / "heart"
        subprocess.run(["git", "init", "-q", "-b", "main", str(self.heart)], check=True)
        identify(self.heart)
        for rel, text in ((DOC, "one\n"), (LOG, '{"n":0}\n'), (f"{LEDGER}/README.md", "# Plans\n\n"),
                          (f"{LEDGER}/007-old.md", "# Plan 7\n"), (".gitignore", "hodd/secrets/\n")):
            (self.heart / rel).parent.mkdir(parents=True, exist_ok=True)
            (self.heart / rel).write_text(text)
        git(self.heart, "add", ".")
        git(self.heart, "commit", "-qm", "base")
        self.store = server.Store(self.heart)

    def up(self) -> None:
        self.server = server.make_server(self.store, self.port)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def down(self) -> None:
        if self.server:
            self.server.shutdown()
            self.server.server_close()
            self.server = None

    def seat(self, name: str) -> client.Seat:
        home = self.tmp / name
        subprocess.run(["git", "clone", "-q", str(self.heart), str(home)], check=True)
        identify(home)
        return client.Seat(home, self.tmp / f"{name}-state", client.Heart(f"http://127.0.0.1:{self.port}", timeout=20), name)

    def says(self, rel: str) -> str:
        return git(self.heart, "show", f"HEAD:{rel}") + "\n"


@pytest.fixture
def fleet(tmp_path):
    world = Fleet(tmp_path)
    world.up()
    yield world
    world.down()


def write(seat: client.Seat, rel: str, text: str) -> None:
    (seat.home / rel).parent.mkdir(parents=True, exist_ok=True)
    (seat.home / rel).write_text(text)


def add_line(seat: client.Seat, rel: str, line: str) -> None:
    with open(seat.home / rel, "a") as handle:
        handle.write(line + "\n")


def cut_short(seat: client.Seat, verb: str) -> None:
    """Make the seat's git die at its next `verb`, as a timeout or a crash would."""
    real = seat.repo.run

    def run(*args, **kwargs):
        if args and args[0] == verb:
            seat.repo.run = real
            raise client.Down(f"cut short at git {verb}")
        return real(*args, **kwargs)

    seat.repo.run = run


def cut_after_the_move(seat: client.Seat) -> None:
    """Die once HEAD has moved and the seat's own notes are being cleared."""
    real = seat.save

    def save(notes):
        if not notes.get("refreshing"):
            seat.save = real
            raise client.Down("cut short after the move")
        real(notes)

    seat.save = save


CUTS = {"before the files": lambda seat: cut_short(seat, "checkout"),
        "at the move": lambda seat: cut_short(seat, "reset"),
        "after the move": cut_after_the_move}


# ── the four proofs ─────────────────────────────────────────────────────────
def test_a_stale_write_is_refused_and_nothing_is_lost(fleet):
    a, b = fleet.seat("a"), fleet.seat("b")
    write(a, DOC, "from a\n")
    write(b, DOC, "from b\n")
    assert a.ship("a edits", [DOC])["refused"] == []

    report = b.ship("b edits", [DOC])

    assert len(report["refused"]) == 1 and "stale base" in report["refused"][0]
    assert fleet.says(DOC) == "from a\n"
    assert (b.home / DOC).read_text() == "from b\n", "the loser's own file is left as it wrote it"
    assert len(b.refused()) == 1 and b.pending() == []
    # a second try without reading the new copy is still stale, even after the backup moved on
    b.refresh()
    assert b.ship("b again", [DOC])["refused"]
    assert fleet.says(DOC) == "from a\n"


def test_a_stale_write_that_merges_cleanly_is_rebased_and_ships(fleet):
    """Plan 442 (P-0020, P-0094): a stale write is re-based on the heart's copy when the two edits
    do not overlap, and sent again without a hand."""
    a, b = fleet.seat("a"), fleet.seat("b")
    base = "line one\nline two\nline three\nline four\nline five\n"
    write(a, DOC, base)
    assert a.ship("base", [DOC])["refused"] == []
    b.refresh()
    write(a, DOC, "heart changed one\nline two\nline three\nline four\nline five\n")
    assert a.ship("heart edit", [DOC])["refused"] == []
    write(b, DOC, "line one\nline two\nline three\nline four\nseat changed five\n")

    report = b.ship("seat edit", [DOC])

    assert report["refused"] == [] and report["rebased"] >= 1, report
    assert fleet.says(DOC) == "heart changed one\nline two\nline three\nline four\nseat changed five\n"
    assert b.refused() == []


def test_the_queue_state_is_visible_in_the_home(tmp_path):
    from ymir.resolve import Resolver
    home = tmp_path / "home"
    home.mkdir()
    tree = tmp_path / "tree"
    for name in (".pi", "RULES", "bin"):
        (tree / name).mkdir(parents=True, exist_ok=True)
    resolver = Resolver({"HOME": str(tmp_path / "user"), "YMIR_HOME": str(home),
                         "YMIR_ROOT": str(tree), "PATH": os.environ["PATH"]}, hostname="a", system="Linux")
    assert cli.state_dir(resolver) == home / "state" / "home-queue"


def test_a_refused_seat_takes_the_hearts_copy_and_ships_again(fleet):
    a, b = fleet.seat("a"), fleet.seat("b")
    write(a, DOC, "from a\n")
    a.ship("a", [DOC])
    write(b, DOC, "from b\n")
    assert b.ship("b", [DOC])["refused"]

    aside = b.take(DOC)

    assert aside.read_text() == "from b\n" and (b.home / DOC).read_text() == "from a\n"
    write(b, DOC, "from a\nand b\n")
    assert b.ship("b again", [DOC])["refused"] == []
    assert fleet.says(DOC) == "from a\nand b\n"


def test_the_mended_refusal_clears_and_the_canary_goes_green(fleet, monkeypatch):
    """The judge's item on pull request 1042: the documented mend left the entry in refused/ for ever,
    so `check` said 'wait for a hand' over a write that had already been made again."""
    a, b = fleet.seat("a"), fleet.seat("b")
    write(a, DOC, "from a\n")
    a.ship("a", [DOC])
    write(b, DOC, "from b\n")
    assert b.ship("b", [DOC])["refused"]
    for key, value in (("YMIR_HOME", str(b.home)), ("YMIR_HOME_DOOR_STATE", str(b.state)),
                       ("YMIR_HOME_DOOR_URL", f"http://127.0.0.1:{fleet.port}"), ("YMIR_HOME_DOOR", "1"),
                       ("YMIR_HOST", "the-heart"), ("YMIR_HEART", "the-heart"),
                       ("YMIR_ROOT", str(Path(__file__).resolve().parents[2]))):
        monkeypatch.setenv(key, value)
    assert cli.main(["check"]) == 1

    b.take(DOC)                                    # the mend the feature page states
    write(b, DOC, "from a\nand b\n")
    assert b.ship("b again", [DOC])["refused"] == []

    assert b.refused() == [], "a taken and shipped path waits for no hand"
    assert list((b.state / "refused" / "handled").glob("*.json")), "the refusal is kept, by being moved aside"
    assert cli.main(["check"]) == 0


def test_appends_from_two_seats_at_once_never_conflict(fleet):
    seats = [fleet.seat("a"), fleet.seat("b")]
    for round_ in range(3):
        for seat in seats:
            add_line(seat, LOG, f'{{"seat":"{seat.name}","n":{round_}}}')
        results = []
        threads = [threading.Thread(target=lambda s=s: results.append(s.ship("log", [LOG]))) for s in seats]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        assert [r["refused"] for r in results] == [[], []]

    lines = fleet.says(LOG).splitlines()
    assert len(lines) == 7 and len(set(lines)) == 7, lines
    for seat in seats:
        seat.sync()
        assert (seat.home / LOG).read_text() == fleet.says(LOG)
        assert git(seat.home, "status", "--porcelain") == ""


def test_the_journal_flushes_in_order_after_an_outage(fleet):
    seat = fleet.seat("a")
    fleet.down()
    for step in ("two", "three", "four"):
        write(seat, DOC, f"{step}\n")
        report = seat.ship(f"step {step}", [DOC])
        assert report["down"] and not report["refused"]
        add_line(seat, LOG, f'{{"step":"{step}"}}')
        seat.ship(f"log {step}", [LOG])
    assert len(seat.pending()) == 6
    assert fleet.says(DOC) == "one\n"

    fleet.up()
    report = seat.sync()

    assert report["refused"] == [] and report["depth"] == 0
    subjects = git(fleet.heart, "log", "--reverse", "--format=%s").splitlines()[1:]
    assert subjects == ["step two", "log two", "step three", "log three", "step four", "log four"]
    assert fleet.says(DOC) == "four\n"
    assert [json.loads(x).get("step") for x in fleet.says(LOG).splitlines()[1:]] == ["two", "three", "four"]
    assert git(seat.home, "status", "--porcelain") == ""


def test_a_plan_number_is_unique_under_two_seats_at_once(fleet):
    seats = [fleet.seat("a"), fleet.seat("b")]
    got, errors = [], []

    def claim(seat, i):
        try:
            got.append(seat.claim_plan(LEDGER, f"__PAD__-{seat.name}{i}.md", "# Plan __N__\n",
                                       "| __N__ | [x](__FILE__) | open |", "", 0))
        except Exception as error:  # pragma: no cover - shown by the assert
            errors.append(error)

    threads = [threading.Thread(target=claim, args=(s, i)) for i in range(5) for s in seats]
    for t in threads:
        t.start()
    for t in threads:
        t.join()

    assert errors == []
    assert sorted(a["number"] for a in got) == list(range(8, 18))
    index = fleet.says(f"{LEDGER}/README.md")
    assert all(f"| {n} |" in index for n in range(8, 18))
    for answer in got:
        assert fleet.says(answer["path"]) == f"# Plan {answer['number']}\n"


# ── the rest of the contract ────────────────────────────────────────────────
def test_the_heart_pushes_off_site_and_stages_nothing_of_its_own(fleet, tmp_path):
    origin = tmp_path / "origin.git"
    subprocess.run(["git", "init", "-q", "--bare", "-b", "main", str(origin)], check=True)
    git(fleet.heart, "remote", "add", "origin", str(origin))
    git(fleet.heart, "push", "-q", "origin", "main")
    fleet.store.pusher = server.Pusher(fleet.heart, Path(__file__).resolve().parents[2])
    seat = fleet.seat("a")
    (fleet.heart / DOC).write_text("a process on the heart is half way\n")

    add_line(seat, LOG, '{"n":1}')
    assert seat.ship("log", [LOG])["refused"] == []

    head = git(fleet.heart, "rev-parse", "HEAD")
    for _ in range(200):
        if git(origin, "rev-parse", "main") == head:
            break
        time.sleep(0.1)
    assert git(origin, "rev-parse", "main") == head
    assert git(fleet.heart, "status", "--porcelain") == f"M {DOC}"


def test_a_write_answers_promptly_while_the_off_site_push_hangs(fleet):
    """The judge's item on pull request 1042: an unreachable GitHub held the home's writer lock across
    fetch and push (measured 20.2 s), so a seat's write — the canary's — timed out and was queued.
    The lock is for local work only: a push that hangs must cost a write nothing."""
    hang = socket.socket()
    hang.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    hang.bind(("127.0.0.1", 0))
    hang.listen(8)                                  # accepts the connection and never answers
    git(fleet.heart, "remote", "add", "origin", f"http://127.0.0.1:{hang.getsockname()[1]}/home.git")
    pusher = server.Pusher(fleet.heart, Path(__file__).resolve().parents[2])
    fleet.store.pusher = pusher
    try:
        seat = fleet.seat("a")
        add_line(seat, LOG, '{"n":1}')
        assert seat.ship("log", [LOG])["refused"] == []
        hang.settimeout(60)
        connection, _ = hang.accept()               # the push is in the network now, and stays there

        answer, started = {}, time.monotonic()

        def write_now():
            answer["report"] = fleet.store.append(
                {"id": "b:1:whilethepushhangs", "seat": "b", "path": LOG,
                 "content": base64.b64encode(b'{"n":2}\n').decode()})
            answer["took"] = time.monotonic() - started

        thread = threading.Thread(target=write_now)
        thread.start()
        thread.join(timeout=15)
        assert not thread.is_alive(), "the door's write waited for the hanging push"
        assert answer["took"] < 5, f"the write took {answer['took']:.1f} s behind a hanging push"
        assert answer["report"]["commit"]
    finally:
        pusher.stop()
        fleet.store.pusher = None
        hang.close()


def test_a_replayed_append_lands_once(fleet):
    request = {"id": "a:1:0123456789", "seat": "a", "path": LOG, "content": base64.b64encode(b'{"n":1}\n').decode()}
    fleet.store.append(request)
    for record in fleet.store.applied.glob("*.json"):
        record.unlink()           # the record was lost: the commit's own id still stops a second line
    assert fleet.store.append(request)["repeated"]
    assert fleet.says(LOG).count('{"n":1}') == 1


def test_several_edits_of_one_file_chain_before_the_backup_moves(fleet):
    seat = fleet.seat("a")
    for text in ("two\n", "three\n"):
        write(seat, DOC, text)
        assert seat.ship("edit", [DOC])["refused"] == []
    assert fleet.says(DOC) == "three\n"


def test_the_backup_follows_the_heart_and_keeps_what_was_not_shipped(fleet):
    a, b = fleet.seat("a"), fleet.seat("b")
    write(b, DOC, "b is still writing\n")
    add_line(b, LOG, '{"unsent":true}')
    write(a, DOC, "from a\n")
    write(a, "hodd/new.md", "new\n")
    add_line(a, LOG, '{"from":"a"}')
    a.ship("a", [DOC, "hodd/new.md", LOG])

    refreshed = b.refresh()

    assert refreshed["held"] == [DOC]
    assert (b.home / DOC).read_text() == "b is still writing\n"
    assert (b.home / "hodd/new.md").read_text() == "new\n"
    assert (b.home / LOG).read_text() == '{"n":0}\n{"from":"a"}\n{"unsent":true}\n'
    assert git(b.home, "rev-parse", "HEAD") == git(fleet.heart, "rev-parse", "HEAD")
    b.sync()
    assert fleet.says(LOG) == '{"n":0}\n{"from":"a"}\n{"unsent":true}\n'


# ── a refresh the clock cut short (the judge's item, PR #1042) ─────────────────────────────────
@pytest.mark.parametrize("how", list(CUTS))
def test_a_refresh_cut_short_never_sends_the_hearts_own_text_back(fleet, how):
    """A refresh interrupted between the move and its files leaves no stale copy behind: the next
    pass finishes it, and a ship of the path the seat still holds cannot revert the heart."""
    a, b = fleet.seat("a"), fleet.seat("b")
    write(a, DOC, "two\n")
    assert a.ship("a", [DOC])["refused"] == []
    assert fleet.says(DOC) == "two\n"

    CUTS[how](b)
    with pytest.raises(client.Down):
        b.refresh()

    b.ship(f"b names {DOC}", [DOC])
    assert fleet.says(DOC) == "two\n", "a cut refresh sent the heart's own newer text back over it"

    b.sync()
    assert (b.home / DOC).read_text() == "two\n", "the next pass finishes the move it started"
    assert git(b.home, "rev-parse", "HEAD") == git(fleet.heart, "rev-parse", "HEAD")
    assert git(b.home, "status", "--porcelain") == ""


@pytest.mark.parametrize("how", list(CUTS))
def test_an_edit_made_after_a_cut_refresh_is_never_overwritten(fleet, how):
    """The seat edits a planned file between a cut refresh and the next pass (the judge's item on
    head bae315858): the resumed plan must not write the heart's copy over it. It is held instead."""
    a, b = fleet.seat("a"), fleet.seat("b")
    write(a, DOC, "two\n")
    assert a.ship("a", [DOC])["refused"] == []

    CUTS[how](b)
    with pytest.raises(client.Down):
        b.refresh()
    write(b, DOC, "mine, unshipped\n")

    b.sync()
    assert (b.home / DOC).read_text() == "mine, unshipped\n", "the resumed refresh overwrote the seat's edit"
    assert DOC in b.notes()["held"], "the edit is not held, so the next ship has no base to be judged by"
    assert fleet.says(DOC) == "two\n", "the heart's newer text was reverted"


def test_a_cut_refresh_finishes_without_doubling_the_seats_own_lines(fleet):
    a, b = fleet.seat("a"), fleet.seat("b")
    add_line(a, LOG, '{"from":"a"}')
    assert a.ship("log", [LOG])["refused"] == []
    add_line(b, LOG, '{"unsent":true}')

    cut_short(b, "checkout")
    with pytest.raises(client.Down):
        b.refresh()
    for _ in range(2):
        b.refresh()

    assert (b.home / LOG).read_text() == '{"n":0}\n{"from":"a"}\n{"unsent":true}\n'
    added = [line for line in git(b.home, "diff", "--unified=0", "--", LOG).splitlines()
             if line.startswith("+") and not line.startswith("+++")]
    assert added == ['+{"unsent":true}'], "the seat's own line waits in the working tree, once"


def test_the_door_refuses_what_must_not_enter(fleet):
    seat = fleet.seat("a")
    call = seat.heart.call
    content = base64.b64encode(b"x").decode()
    for path in ("../outside", "/etc/passwd", ".git/config", "hodd/secrets/platform.env"):
        with pytest.raises(Exception) as refused:
            call("/v1/write", {"id": "a:1:abcdefghij", "seat": "a",
                               "files": [{"path": path, "base": "absent", "content": content}]})
        assert "Down" not in type(refused.value).__name__, path
    with pytest.raises(Exception, match="not an append-only log"):
        call("/v1/append", {"id": "a:2:abcdefghij", "seat": "a", "path": DOC, "content": content})
    assert git(fleet.heart, "status", "--porcelain") == ""


def test_the_heart_commits_its_own_files_once(fleet, tmp_path):
    (fleet.heart / "hodd/data").mkdir(parents=True)
    registry = fleet.heart / "hodd/data/fleet.json"
    registry.write_text(json.dumps({"heart": "heartbox", "home_door": True,
                                    "hosts": {"heartbox": {"roles": ["heart"]}}}))
    with open(fleet.heart / LOG, "a") as handle:
        handle.write('{"n":1}\n')
    env = {k: v for k, v in os.environ.items() if not k.startswith(("YMIR_", "BROKK_"))}
    env.update(HOME=str(tmp_path), YMIR_HOME=str(fleet.heart), YMIR_HOST="heartbox",
               YMIR_HOME_DOOR_URL=f"http://127.0.0.1:{fleet.port}", YMIR_OFFLINE="1")
    script = Path(__file__).resolve().parents[2] / "bin/vault/home_door.py"

    subprocess.run([sys.executable, str(script), "migrate", "--apply"], env=env, capture_output=True, text=True)

    assert (fleet.heart / LOG).read_text() == '{"n":0}\n{"n":1}\n'
    assert fleet.says(LOG) == '{"n":0}\n{"n":1}\n'


@pytest.mark.parametrize("path,data,why", [
    ("config/cron.yaml.pre-role-gate.bak", b"", "backup"),
    ("hodd/x.md.bak", b"", "backup"),
    ("config/agents.yaml", b"", "per-seat"),
    ("hodd/state/approvals/a.json", b"", "retired"),  # retired-path-ok: the hold under test
    ("hodd/notes.md", b"token = 'abcdefghijklmnopqrstuvwxyz012345'", "secret-like"),
    ("hodd/notes.md", b"-----BEGIN OPENSSH " + b"PRIVATE KEY-----", "secret-like"),
    ("hodd/notes.md", b"a plain note about a token", ""),
])
def test_the_migration_holds(path, data, why):
    assert (why in hold_reason(path, data)) if why else hold_reason(path, data) == ""


def test_migration_sends_by_name_once_and_never_overwrites_the_heart(fleet):
    seat, other = fleet.seat("a"), fleet.seat("b")
    write(seat, "hodd/mine.md", "uncommitted\n")
    write(seat, "config/cron.yaml.bak", "old\n")
    write(seat, "hodd/leak.md", "api_key=abcdefghijklmnopqrstuvwxyz0123\n")
    write(seat, DOC, "a's stale edit\n")
    git(seat.home, "commit", "-qm", "never pushed", "--", DOC)
    write(other, DOC, "the newer truth\n")
    other.ship("b", [DOC])

    dry = seat.migrate(apply=False)
    assert dry["send"] == ["hodd/mine.md", DOC] or dry["send"] == [DOC, "hodd/mine.md"]
    assert {p for p, _ in dry["held"]} == {"config/cron.yaml.bak", "hodd/leak.md"}
    assert not (fleet.heart / "hodd/mine.md").exists()

    done = seat.migrate(apply=True)

    assert fleet.says("hodd/mine.md") == "uncommitted\n"
    assert fleet.says(DOC) == "the newer truth\n"
    assert len(done["flush"]["refused"]) == 1
    assert (seat.home / DOC).read_text() == "a's stale edit\n"
    assert git(seat.home, "for-each-ref", "refs/ymir/before-door"), "the unpushed commit keeps a ref"
    assert not (fleet.heart / "hodd/leak.md").exists()


def test_a_refresh_over_hundreds_of_held_files_costs_a_fixed_number_of_git_calls(fleet):
    """One git process per held file made a claim release take minutes on a seat holding thousands (P-0107)."""
    a, b = fleet.seat("a"), fleet.seat("b")
    names = [f"hodd/bulk/{n:03d} [x].md" for n in range(300)]
    for rel in names:
        write(a, rel, "from a\n")
    a.ship("bulk", ["hodd/bulk"])
    b.refresh()
    assert (b.home / names[7]).read_text() == "from a\n"
    for rel in names:
        write(b, rel, "b's own\n")            # changed here, not shipped: held
    write(a, DOC, "moved on\n")
    a.ship("move", [DOC])
    calls, real = [], b.repo.run
    b.repo.run = lambda *args, **kwargs: (calls.append(args[0]), real(*args, **kwargs))[1]
    for rel in names:
        write(a, rel, "a again\n")
    a.ship("again", ["hodd/bulk"])
    assert len(b.refresh()["held"]) == 300
    report = b.refresh()

    # 45, not 40: the missing-file restore (P-0154) adds ONE fixed `ls-files -d` call per refresh, not one per file
    assert len(report["held"]) == 300 and len(calls) < 45, (len(report["held"]), len(calls))
    assert (b.home / names[0]).read_text() == "b's own\n" and (b.home / DOC).read_text() == "moved on\n"
def test_a_tracked_file_missing_on_a_seat_comes_back(fleet):
    seat = fleet.seat("a")
    seat.begin() if hasattr(seat, "begin") else seat.sync()
    (seat.home / DOC).rename(seat.home / "moved-away.md")          # a sweep or a migration moved it

    report = seat.sync()

    assert (seat.home / DOC).read_text() == "one\n"
    assert (seat.home / "moved-away.md").is_file()                 # nothing is deleted
    assert report["refreshed"]["restored"] == [DOC]
    assert DOC in (seat.state / "restored.log").read_text()


def test_retired_saves_and_runtime_locks_are_not_held_and_are_archived(fleet):
    """Plan 442 (P-0197): a held retired saves/lock path is dropped from the held set, archived
    once outside the record, and is not restored if a seat removes it."""
    a, b = fleet.seat("a"), fleet.seat("b")
    keeps = "hodd/saves/assistant/a/2026-01-01/identity/card.md"
    lock = "hodd/memory/rodd/.lock"
    notes = b.notes()
    notes["held"][keeps] = "absent"
    notes["held"][lock] = "absent"
    b.save(notes)
    write(b, keeps, "a save only here\n")
    write(b, lock, "lock only here\n")
    write(a, DOC, "moved on\n")
    assert a.ship("move", [DOC])["refused"] == []

    report = b.refresh()

    assert report["held"] == [], report
    assert b.notes()["held"] == {}
    assert (b.state / "retired" / keeps).read_text() == "a save only here\n"
    assert (b.state / "retired" / lock).read_text() == "lock only here\n"
    (b.home / DOC).unlink()
    b.sync()
    assert not (b.home / DOC).exists() or (b.home / DOC).read_text() == "moved on\n"
    assert hold_reason(keeps, b"") == "a retired path"
    assert "runtime artefact" in hold_reason(lock, b"")


def test_safe_path_follows_a_home_symlink_to_the_path_git_tracks(tmp_path):
    """The 17 Dec home reorg: hodd -> private-hodd. A path through the link is spelled as git tracks it."""
    from ymir.homedoor.common import safe_path, DoorError

    home = tmp_path / "home"
    (home / "private-hodd" / "memory").mkdir(parents=True)
    (home / "hodd").symlink_to("private-hodd")
    assert safe_path(home, "hodd/memory/notes.md") == "private-hodd/memory/notes.md"
    assert safe_path(home, "private-hodd/memory/notes.md") == "private-hodd/memory/notes.md"
    outside = tmp_path / "outside"
    outside.mkdir()
    (home / "escape").symlink_to(outside)
    with pytest.raises(DoorError):
        safe_path(home, "escape/x")


def test_a_path_named_through_the_symlinked_hodd_shelf_keeps_its_policy(tmp_path):
    from ymir.homedoor.common import (hold_reason, is_append_only, is_log, is_retired_runtime,
                                      plaintext_secret_path, safe_path)
    home = tmp_path / "home"
    (home / "private-hodd" / "memory").mkdir(parents=True)
    (home / "hodd").symlink_to("private-hodd")
    assert plaintext_secret_path("private-hodd/secrets/platform.env") is True
    assert is_log("private-hodd/memory/runes_audit.md") is True
    assert is_append_only(None, "private-hodd/memory/runes_audit.md", merge="") is True
    assert is_retired_runtime("private-hodd/saves/assistant/x/card.md") is True
    assert hold_reason("private-hodd/saves/assistant/x/card.md", b"") == "a retired path"
    assert "runtime artefact" in hold_reason("private-hodd/memory/rodd/.lock", b"")
    assert safe_path(home, "hodd/memory/runes_audit.md") == "private-hodd/memory/runes_audit.md"


def test_a_door_write_named_through_the_symlinked_hodd_shelf_lands_at_private_hodd(tmp_path):
    home = tmp_path / "home"
    (home / "private-hodd").mkdir(parents=True)
    (home / "private-hodd" / "notes.md").write_text("one\n")
    (home / "hodd").symlink_to("private-hodd")
    subprocess.run(["git", "init", "-q", "-b", "main", str(home)], check=True)
    identify(home)
    (home / ".git" / "info" / "exclude").write_text("/hodd\n")
    git(home, "add", ".")
    git(home, "commit", "-qm", "base")
    store = server.Store(home)
    base = store.repo.file_hash("private-hodd/notes.md")
    answer = store.write({"id": "symlink-write-1", "seat": "a", "message": "via hodd",
                          "files": [{"path": "hodd/notes.md", "base": base,
                                     "content": base64.b64encode(b"two\n").decode()}]})
    assert answer["commit"]
    assert git(home, "show", "HEAD:private-hodd/notes.md") == "two"
    assert git(home, "ls-files", "hodd") == ""
    assert git(home, "status", "--porcelain") == ""
