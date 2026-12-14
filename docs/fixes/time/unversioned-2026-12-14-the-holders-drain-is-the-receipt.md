# The arm holder's drain is the receipt

**Date:** 2026-12-14 · **Component:** time · **Found by:** plan 410, Part A

## What broke

The arm holder drained every wake, but a drained wake carrying `[veil <id>]` was not receipted. The sweep sent the item
again and then went red, so the receipt backlog only grew until someone receipted it by hand.

## The fix

`saga-wake-drain.sh ack` now records RECEIVED for every veil id in the wakes it acknowledges (`veil.sh drained`), by
the arm holder, with the drain as the note. It is never ACCEPTED. The landing duty is written before the receipt, so
unpushed work stays in `veil.sh owed`. Only the ledger beside the drained queue is written, the `YMIR_ACK_ANY` override
from another session receipts nothing, no pane is typed into, and the work runs detached so the ack does not wait on
GitHub. The landing-warnings test now fences the Veil ledger, so a machine's own owed pushes no longer fail it.

## The test

`.agents/tests/saga-wake-drain-classes.test.sh`, last section: a drain alone receipts nothing, the ack receipts every
presented id (collapsed rows too) and not a later one, owed work stays owed, and the override receipts nothing.
