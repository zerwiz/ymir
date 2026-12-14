# The ear's doors start from their flat copy

**What broke.** `snotra-detect.service` failed on start, over and over, until systemd gave up
(`start-limit-hit`). The log said `//bin/gates/loud-stop.sh: No such file or directory`.

**Why.** The fleet step copies the ear's commands flat into `~/.fleet`. Three of them
(`snotra-capture.sh`, `snotra-detect.sh`, `snotra-live.sh`) loaded the stop hook from four folders up, which is right
in the tree and is `/` from the flat copy. Under `set -e` the missing file ended the door on its first lines.

**What changed.** The doors look for `loud-stop.sh` beside themselves first, then in the tree, and start without it when
neither has it. `bin/fleet/fleet-ensure.sh` now copies it with them. A flat copy sends the stop notice through the
pinned release's door.

**Guard.** `bin/gates/tests/test_snotra_flat_copy.sh` copies exactly the listed files into an empty folder and loads the
hook from there.

**On a seat.** After the pin moves, run the fleet step so `~/.fleet` is refreshed, then restart the
`snotra-detect` user unit.
