"""One `begin` costs a fixed number of git processes, however many files the seat holds.

A seat with 2358 held files started several git processes for each on every `begin`: 918 new
processes a second on the machine, each seen for an instant under the parent's own command line.
"""
from __future__ import annotations

from ymir.homedoor import client

from tests.core.test_homedoor import DOC, Fleet, fleet, write  # noqa: F401 (fleet is a fixture)


def counted(seat: client.Seat, work) -> int:
    """How many git processes `work` starts on the seat."""
    real, calls = seat.repo.run, []

    def run(*args, **kwargs):
        calls.append(args[0])
        return real(*args, **kwargs)

    seat.repo.run = run
    try:
        work()
    finally:
        seat.repo.run = real
    return len(calls)


def begin_with_held(world: Fleet, name: str, files: int) -> int:
    seat = world.seat(name)
    notes = seat.notes()
    for n in range(files):
        write(seat, f"hodd/held/{n}.md", f"only here {n}\n")
        notes["held"][f"hodd/held/{n}.md"] = "absent"
    seat.save(notes)
    calls = counted(seat, seat.sync)
    assert len(seat.notes()["held"]) == files, "the files are still held, not sent and not lost"
    return calls


def test_begin_asks_git_about_held_files_once_not_per_file(fleet):
    assert begin_with_held(fleet, "few", 2) == begin_with_held(fleet, "many", 40)


def queue_logs(world: Fleet, name: str, files: int) -> int:
    seat = world.seat(name)
    for n in range(files):
        write(seat, f"hodd/memory/{name}-{n}.jsonl", f'{{"n":{n}}}\n')
        write(seat, f"hodd/notes-{n}.md", "not a log\n")
    calls = counted(seat, seat.collect_logs)
    assert len(seat.pending()) == files
    return calls


def test_the_logs_are_collected_without_a_git_call_per_file(fleet):
    assert queue_logs(fleet, "few", 2) == queue_logs(fleet, "many", 40)


def refresh_after(world: Fleet, name: str, files: int) -> int:
    writer, reader = world.seat(f"{name}-w"), world.seat(name)
    for n in range(files):
        write(writer, f"hodd/{name}/{n}.md", f"{n}\n")
    write(writer, DOC, f"changed by {name}\n")
    assert writer.ship("new files", [f"hodd/{name}", DOC])["refused"] == []
    calls = counted(reader, reader.refresh)
    assert (reader.home / f"hodd/{name}/{files - 1}.md").is_file()
    assert (reader.home / DOC).read_text() == f"changed by {name}\n"
    return calls


def test_a_refresh_takes_the_hearts_files_in_one_checkout(fleet):
    assert refresh_after(fleet, "few", 2) == refresh_after(fleet, "many", 40)
