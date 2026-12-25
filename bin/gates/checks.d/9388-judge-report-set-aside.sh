#!/usr/bin/env bash
# judge-report-set-aside — a judge never sits down to a report it has not read (plan 459, fix 3).
#
# MEASURED 2026-12-25: the review id is the same for every head of a PR, so the last judge's report was already on
# the shelf when the next judge sat, and Claude Code refused the judge's first Write (130 times in 30 days). The
# spine now sets the earlier report aside before the judge sits, and the brief says to Read a file it finds.
gate judge-report-set-aside "an earlier judge's report is set aside, kept, and out of the verdict readers' globs" \
     bash "$ROOT/bin/agents/tests/test_review_report_set_aside.sh"
