# A dead seat held the judge

**Date:** 2026-12-04 · **Component:** agents (the review spine)

## What was wrong

PR #993 had a green `whole-tree` gate, a green secret scan and a green gitleaks — and sat open for two hours while
the pr-watch raised the same line every ten minutes: *CI green — no agent answered in 10 min*. Nothing was wrong with
the pull request.

The review claim was held by **another seat**, whose last heartbeat was **2 h 02 m** old on a machine that had
been **offline for a day**. `claim.sh` defines a claim with no heartbeat for `CLAIM_STALE_SECONDS` (2 h) as **stale**, and
a stale claim is *offered*, never stolen: `take` refuses it unless the caller passes `--adopt-stale`.

`bin/agents/eindri-review-spawn.sh` stopped at that refusal. The door whose whole job is to seat a judge printed
*another seat already holds this PR as judge — … STALE and offered, not taken* and skipped. So a seat that was gone
held the judgement indefinitely, and every later attempt to seat a judge on that head skipped in the same way.

## How it was measured

    bin/agents/eindri-review-spawn.sh --pr …/pull/993 --force
    review-spawn: skipped — another seat already holds this PR as judge — another seat,
      errand <review-id>, role judge, started 2026-12-03T23:08:28Z,
      last heartbeat 2h02m ago

Taking it deliberately by hand (`claim.sh take … --adopt-stale`) seated the judge at once — so the ledger was right
and only the door was too polite.

## The change

The spine now reads the refusal: when it says **`is STALE and offered`**, the claim is adopted deliberately
(`--adopt-stale`, which records the previous holder), the run says so on stderr, and the judgement proceeds. A claim
that is *held* — a live seat — is still refused exactly as before, and the seat still stands down.

Two things this does not do. It does not shorten `CLAIM_STALE_SECONDS`: two hours without a heartbeat is the house's
definition of gone, and the fix belongs where the definition is applied. And it does not touch a claim held by a live
seat, even one this seat would rather have.

## Proof

`bin/agents/tests/test_review_stale_claim.sh` (gate row `9160-review-stale-claim`), 17 assertions, all passing:

- a fresh claim is taken by the first seat, and a second seat is refused and told it is **held**;
- after the heartbeat stops, the claim is **STALE and offered** and still refused without `--adopt-stale`;
- with `--adopt-stale` it is taken, and the claim names the adopting seat;
- the spine's own claim block is cut out of `eindri-review-spawn.sh` by its section markers and **executed** against
  the real `claim.sh`: a free claim proceeds; a live holder on the same head stands the seat down (and what it held is
  released); once the holder is stale the spine adopts the claim, says so, proceeds, and the ledger names the adopter.
  Removing the stale-adopt stanza while its strings survive in a comment turns four behavioural assertions red
  (13 passed, 4 failed) with the smoke grep still green; deleting only `--adopt-stale` turns three behavioural
  assertions and the smoke grep red (13 / 4); removing the whole claim block turns six red (11 / 6). All checked by
  hand. The greps remain only as smoke.

Everything runs in a throwaway home: no real claim is read, taken or released.

## Correction (2026-12-04)

*The change* above describes the first cut, and *Proof* gives its count. Neither holds for the code as it ships.

A claim `claim.sh` answers as **`is STALE and offered`** is no longer adopted on the clock alone. The spine
(`bin/agents/eindri-review-spawn.sh`, `stale_holder_dead`) adopts it only on a **second death signal** it can see: the
holder's errand record on this machine is terminal, or it is unfinished and no herdr seat stands in its
`.yggdrasil/<errand>` tree (read through `bin/seat/herdr-agents.py`). A claim stale by the clock whose holder still
lives is refused, as a held claim is: the record reads `working` or `needs-decision`, the seat still stands (working or
idle), there is no record on this machine, or herdr cannot be asked. The reason is printed on stderr. Adopting such a
claim stays a deliberate `claim.sh take … --adopt-stale` by hand. The full account is
`2026-12-04-a-stale-claim-needs-a-second-death.md`.

`bin/agents/tests/test_review_stale_claim.sh` (gate row `9160-review-stale-claim`) now runs **26** assertions, not 17,
and proves all six refusals and both adoptions.
