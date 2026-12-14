# A notification opens its app, and never a placeholder

**2026-12-14 · component: notify · `bin/notify/open-target.sh` · `bin/notify/send.sh` · `.agents/config/gimle.env.example`**

Steps 1 to 3 of the operator's approved plan for the Gimlé notification address. Step 4, one spoken yes
covering a whole errand, landed in #1204 and its follow-up, and is not redone here.

## What was wrong

A clicked house notification opened the template's placeholder host, `gimle.example.org`, not Gimlé.

- **Which app wrote the address:** `bin/notify/open-target.sh`. A toast that names no target gets the
  default target `gimle:/`, and `gimle_base()` reads `YMIR_GIMLE_URL` from the home's `config/gimle.env`.
- **Where the placeholder came from:** that file was `.agents/config/gimle.env.example`, copied as it
  stood. The template set `YMIR_GIMLE_URL="https://gimle.example.org"` on a live line, and the door took any
  `https://` value as an address. Every untargeted toast, from `send.sh` (through `ymir-say.sh`),
  `display-lib.sh` and the other callers, carried a click to the placeholder.
- **The exact URL a click opened:** `https://gimle.example.org/`, run as `open-target.sh gimle /`.

## What changed

1. **A placeholder is never an address.** `placeholder_url()` knows the reserved example hosts
   (`example.org`, `example.com`, `example.net` and every name under them, RFC 2606). `gimle_base()` refuses
   such a base and names the file that holds it. A `pr:` target on such a host is refused, and so is any
   click whose resolved URL lands on one.
2. **The template no longer hands out a live placeholder.** The line in `gimle.env.example` is commented out,
   so a copy left unedited gives the seat no Gimlé. Its toasts then open the local seat instead of a dead link.
3. **Every notification opens the app it came from.** `app_target()` picks a toast's target when it names
   none. An `--app` that is a hall route (Snotra) opens `yl:<route>`, Gimlé opens `gimle:/`, and any other
   app opens Gimlé's front, else the local seat `yl:fleet`. `send.sh` does the same from its `--source`
   when that is a hall page.
4. **No working target, no toast.** `verb_toast` now refuses a toast with no working click (exit 4, the
   reason named on stderr). That covers no target at all, a missing one, one that cannot resolve here, or a
   placeholder. Before, it showed the toast titled `(no link)` or `(target missing)`. The dry run still
   prints those titles. A seat whose notifier cannot carry a click back still shows a good target's toast as
   `(no link)`, because the target works and only the seat lacks the road.
5. **Refused at send time in the hotline.** New verb `open-target.sh vet <kind>:<value>`. `send.sh --target`
   runs it before a line is written: a placeholder, an unknown kind or an empty value is exit 2.
   A target that is merely missing is not refused there. The phone and the record must still hear an alarm,
   and the desktop leg refuses its own toast.

New verbs: `vet` and `app-target`. Version `1.2.0`.

## Proof

`bin/notify/tests/test_notify_opens_its_app.sh` has 19 proofs. On the old head, 15 of them fail: the
placeholder resolves, `send.sh` takes a placeholder target, dead toasts are sent, and there is no `app-target`.
On this branch all 19 hold. `test_open_target.sh` now expects an untargeted toast to open the local seat,
and to be refused when nothing can open. The guard proofs in `test_toast_never_leaks.py` now give their toast a
target. `TheClick::test_the_waiter_survives_a_caller_whose_cgroup_is_killed` fails on the old head too, so this
change did not cause it.

## The home

The seat's own `config/gimle.env` must carry the real address. That is private and is set in the home,
never here.

## CHANGE LOG

- **2026-12-14** — written with the change (an Eindri, errand gimle-notify-opens-its-app). Source: the
  operator's approved plan, steps 1-3.

- **2026-12-14** — the judge's two items on #1269: the shipped refusals now say "example address" (the mocks scan reads the bare word as a stub), and ymir-say.sh and .agents/home-contract.yaml no longer promise a "(no link)" toast: an untargeted toast opens its app or is refused.
