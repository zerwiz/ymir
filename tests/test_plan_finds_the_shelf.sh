#!/usr/bin/env bash
# test_plan_finds_the_shelf.sh — a plan is filed on the shelf of the project named, in any home (2026-11-12).
#
# Found on 2026-11-12: `plan.sh new … --realm R --project P` filed three plans for three other projects into the
# DEFAULT project's ledger, because the shelf was resolved before the arguments were read. It also failed in any
# home without a project of the default name. Every case runs in a throwaway home; nothing real is touched.
# Exit: 0 every case held · 1 a case failed.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
P="$ROOT/bin/records/plan.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
S="$T/svartalfaheim"
mkdir -p "$T/hodd" "$S/acme/projects/widget/plans" "$S/acme/projects/gadget" "$S/acme/projects/shared/plans" \
         "$S/beta/projects/shared/plans" "$S/beta/workspace/tool/plans"
printf '| # | Plan | State |\n|---|---|---|\n' | tee "$S/acme/projects/widget/plans/README.md" \
  "$S/acme/projects/shared/plans/README.md" "$S/beta/projects/shared/plans/README.md" "$S/beta/workspace/tool/plans/README.md" >/dev/null
run() { YMIR_HOME="$T" YMIR_HOARD="$T/hodd" YMIR_OFFLINE=1 YMIR_REALM=elsewhere YMIR_PROJECT=nothing bash "$P" "$@" 2>&1; }
fail=0
ok()  { printf 'ok   %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fail=1; }

out="$(run new first --title "First" --project widget)"
[ -f "$S/acme/projects/widget/plans/001-first.md" ] && ok "a project is found in its realm without --realm" || bad "widget plan not filed: $out"
grep -q '001-first.md' "$S/acme/projects/widget/plans/README.md" && ok "the index row lands on the same shelf" || bad "no index row"
grep -q '^owner_name: widget' "$S/acme/projects/widget/plans/001-first.md" && ok "the header names the project" || bad "owner_name wrong"

out="$(run new x --title "X" --project shared)"
case "$out" in *"more than one realm"*) ok "a name in two realms is refused";; *) bad "ambiguous name not refused: $out";; esac
out="$(run new x --title "X" --realm beta --project shared)"
[ -f "$S/beta/projects/shared/plans/001-x.md" ] && ok "--realm settles the ambiguity" || bad "--realm ignored: $out"

out="$(run new y --title "Y" --project tool)"
[ -f "$S/beta/workspace/tool/plans/001-y.md" ] && ok "a workspace project is found too" || bad "workspace shelf missed: $out"

out="$(run new z --title "Z" --project nosuch)"
case "$out" in *"no project folder called nosuch"*) ok "an unknown project is refused";; *) bad "unknown project not refused: $out";; esac
out="$(run new z --title "Z" --realm beta --project widget)"
case "$out" in *"in the realm beta"*) ok "an explicit wrong realm is refused, never searched past";; *) bad "wrong realm not refused: $out";; esac

out="$(run new z --title "Z" --project gadget)"
case "$out" in *"--new-shelf"*) ok "a project without a shelf is refused, with the way to open one";; *) bad "shelf created silently: $out";; esac
[ -d "$S/acme/projects/gadget/plans" ] && bad "a shelf was created without --new-shelf" || ok "no shelf was created without asking"
out="$(run new z --title "Z" --project gadget --new-shelf)"
[ -f "$S/acme/projects/gadget/plans/001-z.md" ] && grep -q '001-z.md' "$S/acme/projects/gadget/plans/README.md" \
  && ok "--new-shelf opens the shelf, its index and the first plan" || bad "--new-shelf failed: $out"

out="$(run new co --title "Company" --scope realm --owner acme)"
[ -f "$S/acme/plans/001-co.md" ] && ok "a company plan lands on the realm's shelf, with no project resolved" || bad "realm scope failed: $out"

out="$(run shelves)"
printf '%s\n' "$out" | grep -q '"acme","widget","svartalfaheim/acme/projects/widget/plans","1"' && ok "shelves names each project and its count" || bad "shelves: $out"

out="$(run list --project widget)"
case "$out" in *"#1 First"*) ok "list reads the named project's shelf";; *) bad "list: $out";; esac

# ── the taken number and the plan never written (plan 389) ────────────────────
out="$(run next --project widget)"
[ "$(printf '%s\n' "$out" | tail -1)" = 2 ] && ok "next answers after the named shelf's highest" || bad "next: $out"
printf '| # | Plan | State |\n|---|---|---|\n' > "$S/beta/workspace/tool/plans/README.md"
chmod a-w "$S/beta/workspace/tool/plans"
if [ -w "$S/beta/workspace/tool/plans" ]; then ok "unwritable-shelf case skipped: this user writes anywhere"; else
  out="$(run new w --title "W" --project tool)"; rc=$?
  { [ "$rc" != 0 ] && ! printf '%s' "$out" | grep -q '^created '; } && ok "a plan that cannot be written is never reported created" || bad "rc=$rc: $out"
fi
chmod u+w "$S/beta/workspace/tool/plans"
chmod a-w "$S/beta/workspace/tool/plans/README.md"
if [ -w "$S/beta/workspace/tool/plans/README.md" ]; then ok "unwritable-index case skipped: this user writes anywhere"; else
  out="$(run new v --title "V" --project tool)"; rc=$?
  { [ "$rc" != 0 ] && ! printf '%s' "$out" | grep -q '^created ' && printf '%s' "$out" | grep -q 'index row'; } \
    && ok "a missing index row fails loudly with the row to add" || bad "rc=$rc: $out"
fi
chmod u+w "$S/beta/workspace/tool/plans/README.md"

# a seat behind origin that overrides the stale refusal still skips a number origin already holds
G="$T/git"; mkdir -p "$G"
gitq() { git -c user.name=t -c user.email=t@example.invalid -c init.defaultBranch=main "$@" >/dev/null 2>&1; }
gitq init --bare "$G/origin.git"; gitq clone "$G/origin.git" "$G/home"
L="$G/home/svartalfaheim/acme/projects/widget/plans"; mkdir -p "$L" "$G/home/hodd"
printf '# l\n' > "$L/README.md"; : > "$L/004-a.md"
gitq -C "$G/home" add -A; gitq -C "$G/home" commit -m a; gitq -C "$G/home" push origin HEAD:main
: > "$L/005-b.md"; gitq -C "$G/home" add -A; gitq -C "$G/home" commit -m b; gitq -C "$G/home" push origin HEAD:main
gitq -C "$G/home" reset --hard HEAD~1
out="$(YMIR_HOME="$G/home" YMIR_HOARD="$G/home/hodd" YMIR_ALLOW_STALE_LEDGER=1 YMIR_PLAN_BOARD_CHECK=0 bash "$P" new c --title "C" --project widget 2>&1)"
[ -f "$L/006-c.md" ] && ok "a number origin already holds is never taken" || bad "stale override took a taken number: $out"

# a number names one plan: asked for again it is refused, here and when only origin holds it
run_g() { YMIR_HOME="$G/home" YMIR_HOARD="$G/home/hodd" YMIR_ALLOW_STALE_LEDGER=1 YMIR_PLAN_BOARD_CHECK=0 bash "$P" "$@" 2>&1; }
out="$(run_g new d --title "D" --project widget --number 4)"; rc=$?
{ [ "$rc" != 0 ] && [ ! -e "$L/004-d.md" ] && printf '%s' "$out" | grep -q '004-a.md'; } \
  && ok "a reused number is refused and its holder named" || bad "reused number accepted: rc=$rc $out"
rm -f "$L/006-c.md"
out="$(run_g new e --title "E" --project widget --number 005)"; rc=$?
{ [ "$rc" != 0 ] && [ ! -e "$L/005-e.md" ] && printf '%s' "$out" | grep -q '005-b.md'; } \
  && ok "a number only origin holds is refused too" || bad "origin's number accepted: rc=$rc $out"
out="$(run_g new f --title "F" --project widget --number 40)"; rc=$?
{ [ "$rc" = 0 ] && [ -f "$L/040-f.md" ]; } && ok "a free number asked for by name is taken" || bad "free number refused: rc=$rc $out"

# many callers at once: whatever each is told, no number ends up naming two files
for i in 1 2 3 4 5 6; do run_g new "race$i" --title "R$i" --project widget >/dev/null & done; wait
dups="$(ls "$L" | grep -oE '^[0-9]+' | sort | uniq -d)"
[ -z "$dups" ] && ok "callers at once never share a number" || bad "shared numbers: $dups"

exit "$fail"
