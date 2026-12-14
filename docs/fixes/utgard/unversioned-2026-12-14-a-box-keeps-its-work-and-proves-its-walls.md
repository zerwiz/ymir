# A box keeps its work, proves its walls, and never fakes a microVM

**Date:** 2026-12-14 · **Component:** utgard · **Found by:** plan 402 phases 1, 2 and 6

## What broke

- `utgard box rm` and `gc` destroyed a box's volume even when the box held commits nobody had pulled out.
- `utgard box probe` exited 0 whatever it found, and printed no verdict for the credential law. It also read a sealed
  road as a failure: `curl` printed `000` and the `|| echo 000` added a second one.
- Nothing proved that a box holds no SSH agent, no engine socket and no host path.
- There was no way to ask for a kernel of its own.

## The fix

- `rm` refuses (exit 3) while the box holds a commit that is neither in the repository it was seeded from nor pulled
  with `utgard box pull <name> /box/work`. A box whose commits cannot be read is refused too. `--discard` destroys it
  on the operator's word; `--keep-volume` keeps the work. `gc` and `lane rm` keep such a box and say so.
- The probe checks three more laws and exits 1 when any law fails.
- `--isolation container|microvm` on `utgard box new` and `utgard run`. `microvm` needs `/dev/kvm` and a registered
  kata or gVisor runtime, and is refused by name without them. The default stays a container.

## Test

`tests/test_utgard_laws.sh` (30 checks, a stub engine, gate `utgard-laws`). On a real engine:
`tests/test_utgard_box.sh` 46 of 46, and `utgard box probe` PASS on every law.

## Not done

The microVM spike itself (plan 402 phase 0) needs Kata or gVisor installed, which is the operator's call. Phases 3 to 5
(an engine inside the box, a live allowlist, kits) wait for it.

The generated registers were rewoven for the new door `bin/forge/utgard-lib.sh`.
