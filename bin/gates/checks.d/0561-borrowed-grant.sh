#!/usr/bin/env bash
# borrowed-grant — a letter borrows a grant over the road, and the outbound gate does not move (plan 393).
gate borrowed-grant "a borrowed letter carries no token, declares the borrow, and leaves only on the word" \
     python3 "$ROOT/systems/snotra/tests/test_borrowed_grant.py"
