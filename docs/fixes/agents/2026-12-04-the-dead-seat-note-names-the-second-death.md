# The dead-seat note names the second death signal

**Date:** 2026-12-04 · **Component:** agents (the review spine's stale-claim gate)

## What was wrong

`2026-12-04-a-dead-seat-held-the-judge.md` still said, in *The change*, that a claim answered `is STALE and offered`
is adopted and the judgement proceeds, and that only a held claim is refused. Its *Proof* counted 17 assertions. The
shipped spine adopts only on a second death signal (`stale_holder_dead`), and the shipped test runs 26.

## The change

A dated correction is appended to that note: the second death signal (the holder's errand record terminal, or
unfinished with no seat standing, read through `bin/seat/herdr-agents.py`) governs the adopt; a claim stale by the
clock whose holder lives is refused; the test's count is 26. No code changed.
