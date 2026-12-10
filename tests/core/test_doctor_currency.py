"""Seat currency: a tree behind origin is a FAIL. A tree nobody could verify is never "current"."""
from __future__ import annotations

from conftest import git
from ymir import doctor


def rows(results):
    return {r.target: r for r in results}


def test_a_current_tree_is_ok(seat, origin_and_clone):
    repo, _ = origin_and_clone("repo")
    row = rows(doctor.check_currency(seat(YMIR_REPO=str(repo))))["repo"]
    assert row.status == "OK", row.detail


def test_a_repo_behind_origin_fails_even_before_any_fetch(seat, origin_and_clone):
    repo, advance = origin_and_clone("repo")
    advance(2)
    row = rows(doctor.check_currency(seat(YMIR_REPO=str(repo))))["repo"]
    assert row.status == "FAIL", row.detail
    assert "behind" in row.detail


def test_a_fetched_tree_says_how_many_commits_behind(seat, origin_and_clone):
    repo, advance = origin_and_clone("repo")
    advance(3)
    git(repo, "fetch", "-q")
    row = rows(doctor.check_currency(seat(YMIR_REPO=str(repo))))["repo"]
    assert "3 commit(s) behind" in row.detail


def test_the_check_writes_nothing_into_the_tree(seat, origin_and_clone):
    repo, advance = origin_and_clone("repo")
    advance()
    before = git(repo, "for-each-ref")
    doctor.check_currency(seat(YMIR_REPO=str(repo)))
    assert git(repo, "for-each-ref") == before


def test_the_home_behind_origin_fails(seat, origin_and_clone):
    home, advance = origin_and_clone("home")
    advance()
    row = rows(doctor.check_currency(seat(YMIR_HOME=str(home))))["home"]
    assert row.status == "FAIL", row.detail


def test_the_pin_behind_its_branch_fails(seat, origin_and_clone):
    pin, advance = origin_and_clone("pin")
    advance()
    row = rows(doctor.check_currency(seat(YMIR_RUNTIME_DIR=str(pin))))["runtime"]
    assert row.status == "FAIL", row.detail


def test_ahead_of_origin_is_not_behind(seat, origin_and_clone):
    repo, _ = origin_and_clone("repo")
    git(repo, "commit", "-q", "--allow-empty", "-m", "local")
    row = rows(doctor.check_currency(seat(YMIR_REPO=str(repo))))["repo"]
    assert row.status == "OK", row.detail
    assert "ahead" in row.detail


def test_an_unreachable_origin_is_a_fail_never_current(tmp_path, seat, origin_and_clone):
    repo, _ = origin_and_clone("repo")
    git(repo, "remote", "set-url", "origin", str(tmp_path / "gone.git"))
    row = rows(doctor.check_currency(seat(YMIR_REPO=str(repo))))["repo"]
    assert row.status == "FAIL", row.detail
    assert "unverified" in row.detail


def test_a_tree_that_is_not_seated_is_a_skip_with_a_reason(tmp_path, seat):
    got = rows(doctor.check_currency(seat(YMIR_HOME=str(tmp_path / "no-home"))))
    assert {got[t].status for t in ("repo", "home", "runtime")} == {"SKIP"}
    assert all(r.detail for r in got.values())


def test_a_home_whose_branch_is_not_main_is_compared_with_its_own_upstream(seat, origin_and_clone):
    home, _ = origin_and_clone("home")
    git(home, "push", "-q", "origin", "HEAD:trunk")
    git(home, "checkout", "-q", "-b", "trunk", "--track", "origin/trunk")
    git(home.parent / "home-origin.git", "update-ref", "-d", "refs/heads/main")
    row = rows(doctor.check_currency(seat(YMIR_HOME=str(home))))["home"]
    assert row.status == "OK", row.detail
