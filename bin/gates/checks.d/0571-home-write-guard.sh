#!/usr/bin/env bash
# home-write-guard — the private home refuses a commit written outside its door, and a retired lock/save path.
gate home-write-guard "the home refuses a commit written outside its door, names the owner, and refuses retired paths and deletions" \
     bash "$ROOT/bin/vault/tests/test_home_write_guard.sh"
