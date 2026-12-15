#!/usr/bin/env bash
# house-probe — plan 337: the disk and the containers. The probe finds each planted fault, the mend restarts only an
# owned container and the reap removes only a marked, old, exited one — against a fake docker, never the real one.
gate house-probe "the disk and the containers are measured, judged, mended and reaped by the law of plan 337" \
     bash "$ROOT/bin/ward/tests/test_house_probe.sh"
