#!/usr/bin/env bash
# utgard-apk — an APK is built in one labelled box on a build host, harvested and verified, then deleted by name with an empty proof (plan 462).
gate utgard-apk "an APK builds only on a build host, one at a time, is harvested with a verified checksum, and leaves an empty cleanup proof" \
     bash "$ROOT/bin/forge/tests/test_utgard_apk.sh"
