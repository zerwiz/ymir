# The judge seat makes its room again after a reap

**Date:** 2026-12-12 · **Component:** forge · **Found by:** `review-seat.service` failing on the heart, every pass:
"review-seat: the room wC0 gave no pane for the judge"

## What broke

`review-seat.sh ensure` resolves the `review` workspace once, then closes every pane in it that holds no agent.
herdr removes a workspace when its last pane closes. So when the reap closed the room's last pane, the script went on
asking that vanished workspace for a new tab. herdr answered `workspace_not_found`, and the keeper died. The heart
then had no judge seat.

## The fix

After the reap, the room is resolved again. If it is gone, the existing path makes a fresh `review` room, exactly as it
does on a seat that never had one.

## Test

`bin/forge/tests/test_review_seat_keeper.sh`, case 9: herdr's fixture drops the room when its last pane closes. The
seat is raised and the room is made again. 30 of 30 pass; main's copy fails 3.
