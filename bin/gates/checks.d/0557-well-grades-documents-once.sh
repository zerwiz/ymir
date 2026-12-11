#!/usr/bin/env bash
# well-grades-documents-once — `grade --no-documents` moves and reports no document; the default still moves one.
gate well-grades-documents-once "grade --no-documents moves no document; the default still moves a superseded one" \
     python3 "$ROOT/bin/records/test_mimir_grade_documents.py"
