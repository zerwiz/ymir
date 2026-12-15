# A conversation is kept by date and title, and can be continued

**Date:** 2026-12-15 · **Component:** voice · **Found by:** plan 451 part 5 (a dropped session forgot; no list of old conversations)

## What broke

A conversation was saved only when it ended cleanly, as a new file each time, with no title; a lost line or closed window lost it, and nothing listed them.

## The fix

`save_session` treats the same id as the same conversation and replaces its record, so the window saves as it goes and a continued conversation extends its own file. Each record has a title (his first words). `list_sessions` and `read_session` back new toolbox routes `GET /sessions` and `GET /sessions/<id>?last=N`. The window half (Rödd, `patch/sessions.js`) re-primes the engine with the last 12 turns on a re-opened line and offers "Continue an old conversation".

## Test

`bin/voice/tests/test_voice_sessions.py` (17 checks).
