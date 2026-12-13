# The nightly home map ships even when another machine shipped first

## What was wrong

Two machines regenerate the same mirror files. The home door refuses a write whose base is older than the heart's copy,
all files or none, so the nightly job failed with `rc=4` and waited for a hand.

## What changed

`systems/skirnir/services/learn-home.sh`: on a stale base it takes the heart's copy of each named mirror file (the door
sets this machine's version aside), writes the map again and ships once more. Only files under the generated shelf are
taken, and only one retry is made.

## Proof

`bash systems/skirnir/tests/test_learn_home_ship.sh`: a refused first ship is mended and shipped.
