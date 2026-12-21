# Include the state guard in the Gróa fixture and run its integration test

The isolated updater lacked the guard, its home resolver and the ignore rule for
the local state link. It stopped before reporting the condition each test set up.
The fixture now uses the shipped files. It checks the actual link, a second read-only
check and a conflict where both directories must keep their original records.

The home state gate also runs the state link integration test. The test registry
can now account for it directly.

## CHANGE LOG

- **2026-12-18** — Runtime maintenance. Corrected the fixture and registered the missing test after the whole-tree check failed.
