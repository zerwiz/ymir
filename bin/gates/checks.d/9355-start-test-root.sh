#!/usr/bin/env bash
# start-test-root — YMIR_TEST_ROOT fences eindri-start: a test cannot seat a real worker outside its fixture (plan 445 item 3, P-0114).
gate start-test-root "YMIR_TEST_ROOT makes eindri-start refuse a seat outside the fixture, before any backend or claim" \
     bash "$ROOT/bin/agents/tests/test_start_test_root.sh"
