#!/usr/bin/env bash
# door-token — the record doors refuse a request without a bearer token, and the warden fails on an open one (plan 194).
gate door-token "a record door refuses a tokenless request, passes the seat's token, and the warden fails an open tailnet door" \
     python3 "$ROOT/bin/ward/tests/test_door_ward.py"
