## fleet · unversioned · 2026-12-15 — the power-cap boot unit runs nothing a user can write

A judge found two faults in the power-cap change (PR 1283).

- The root boot unit ran a script, sourced a library and read a config that the user could write, so a user account
  could gain root at the next boot. The `sudo install` of a user-owned temporary file had the same fault.
  `bin/fleet/power-cap.sh install` now reads the home as the operator and prints one command that carries the whole
  unit inline. At boot root runs only `/bin/sh` writing sysfs, or a `ryzenadj` whose whole path is root's. No message
  or page says to run the house script under sudo.
- The page, the catalogue entry and two fix notes named a machine and its CPU model. They name neither now.

Test: `bin/fleet/tests/test_power_cap.sh` 30/0, room and governor 56/0, governor cap note 10 run, OK, Eir register 19/0.
