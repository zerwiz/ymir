#!/usr/bin/env bash
# yt-transcript — plan 316: the video door answers, or names every road that failed, and the media is gone when it
# is done. Proved against a fake yt-dlp, curl and whisper-cli, so the ladder, the exit codes, the cache and the
# cleanup are asserted without the network and without a GPU.
gate yt-transcript "the video door answers or names every failed road, and leaves no media behind" bash "$ROOT/bin/agents/tests/test_yt_transcript.sh"
