#!/usr/bin/env bash
# release.sh — Ymir runs from a RELEASE: a complete, built, proved copy behind one link (plan 275 S9; plans 80 and 226).
#
#   bin/engine/release.sh build [--ref <ref>] [--from <repo>]   build releases/<sha>: clone, install (Electron included),
#                                                              build every app, then prove it; prints the release dir
#   bin/engine/release.sh prove <dir|sha>                      the proof alone (every app; changes nothing)
#   bin/engine/release.sh flip <sha> [--no-restart]          point `current` at a PROVED release (one atomic rename),
#                                                              then RESTART the long-running services that run from a
#                                                              release (YMIR_RELEASE_RESTART=off or --no-restart holds)
#   bin/engine/release.sh restart [--only-stale] [--dry-run]  the restart alone (bin/engine/release-services.sh)
#   bin/engine/release.sh rollback                             point `current` back at the release before it
#   bin/engine/release.sh adopt                                turn the old in-place pin into the first release (once)
#   bin/engine/release.sh status                               what current is, what is kept, what is proved
#
# WHY (measured 2026-11-12 on the dev machine and on a second one). The pin was a git checkout moved in place with
# `git reset --hard` under open windows; dependencies were installed only on a fresh clone and without Electron
# (a dev dependency); no app was built (Hlidskjalf served Vite's DEV server, Sessrúmnir built itself at the click);
# and every app found its own Electron (v33.0.0, v33.4.11, v43.7.3, the distribution's 43.8.3 and 41). This door ends
# that: an update builds a NEW folder beside the running one, proves every app in it without opening a window on the
# desk, and only then moves one link. An open window keeps the release it started from; a rollback is the same move.
#
# Layout (Rule 07 — every path resolved, one documented default each):
#   YMIR_RELEASES       $XDG_DATA_HOME/ymir (~/.local/share/ymir)    releases/<sha>, current, shared/
#   YMIR_RUNTIME_DIR    ~/ymir-runtime — after `adopt` a LINK to <YMIR_RELEASES>/current, so every unit, launcher and
#                       script that names the pin keeps working unchanged
#   YMIR_RELEASE_KEEP   3 — releases kept beside current
# Runtime files (.run, .a2a, .yggdrasil, opencode.json, …) live in shared/. State uses hoard_state_dir
# and is linked directly into each release. Private data stays in $YMIR_HOME (RULES/04).

# card:
#   id: release
#   does: build, prove and switch the pinned runtime
#   when: build a release; update the pin; roll back the runtime
#   run: bin/engine/release.sh build --ref main
#   effect: write, network, operator
#   test: tests/test_release_ref.sh
# end card
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'release.sh — Ymir runs from a RELEASE: a complete, built, proved copy behind one link (plan 275 S9; plans 80 and 226).'; exit 0 ;; esac; fi
set -uo pipefail
# Portable shims (RULES/05, 2026-11-16): `mv -T`, `date -Is` and /proc are GNU/Linux. On a Mac the release road failed
# at its first step (adopt), and in_use() saw no process at all, so a release still running could have been pruned.
mv_t() {  # <src> <dst> — replace dst (a link or an absent dir) with src, never moving src INTO it
  if mv --version >/dev/null 2>&1; then mv -T "$1" "$2"; else mv -fh "$1" "$2"; fi
}
now_iso() { date +%Y-%m-%dT%H:%M:%S%z; }

SELF="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DEFAULT="$(CDPATH='' cd "$SELF/../.." && pwd)"
BASE="${YMIR_RELEASES:-${XDG_DATA_HOME:-$HOME/.local/share}/ymir}"
REL="$BASE/releases"; CUR="$BASE/current"; SHARED="$BASE/shared"
PIN="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"
KEEP="${YMIR_RELEASE_KEEP:-3}"
LOGDIR="$BASE/logs"
# the state a running tree writes into itself — shared across releases, never rebuilt
# state is never moved, removed or seeded by link_shared.
state_guard="$SELF/../vault/state-link.sh"
SHARED_PATHS=".run .a2a .yggdrasil .hermes.md opencode.json .pi/mcp-adapter.json apps/odrerir/public/livehall.json apps/odrerir/dist/livehall.json"
# the desktop apps: name · folder · how it is built · what must exist after the build
APPS="hlidskjalf odrerir sessrumnir bilskirnir rodd"

say()  { printf '%s\n' "$*"; }
fail() { printf 'FAIL\t%s\n' "$*" >&2; exit 1; }
row()  { printf '  "%s","%s","%s"\n' "$1" "$2" "$3"; }

mkdir -p "$REL" "$SHARED" "$LOGDIR"
# The cloth (bin/desktop/ymir-style.sh): decoration to stderr for a human, data stays on stdout.
_cloth_u="$-"; . "$SELF/../desktop/ymir-style.sh"; style_init; case "$_cloth_u" in *u*) ;; *) set +u ;; esac

resolve_sha() {  # <dir|sha> → a release dir
  local a="$1"
  if [ -d "$a" ]; then (cd "$a" && pwd -P); return; fi
  local d; d="$(ls -d "$REL/$a"* 2>/dev/null | head -1)"
  [ -n "$d" ] && printf '%s' "$d"
}

# ── the shared state: one copy, linked into every release ──────────────────────────────────────────────────────
link_shared() {  # <release-dir>
  local d="$1" p
  for p in $SHARED_PATHS; do
    # an app's shared file is linked only while that app is in this tree: once it has left for its own home (the
    # split, 2026-11-19) its state lives there, and a link here would recreate apps/<app>/ in every release
    case "$p" in apps/*/*) [ -d "$d/apps/$(printf '%s' "$p" | cut -d/ -f2)" ] || continue ;; esac
    mkdir -p "$(dirname "$SHARED/$p")" "$(dirname "$d/$p")"
    if [ -e "$d/$p" ] && [ ! -L "$d/$p" ]; then
      # the release shipped or made one: the shared copy wins once it exists, else this one seeds it
      if [ -e "$SHARED/$p" ]; then rm -rf "$d/$p"; else mv "$d/$p" "$SHARED/$p"; fi
    fi
    case "$p" in .run|.a2a|.yggdrasil) mkdir -p "$SHARED/$p" ;; esac   # the folders; the rest are files
    [ -L "$d/$p" ] || ln -s "$SHARED/$p" "$d/$p"
  done
  # the links and the release's own stamps are the release's, not edits: git is told so, so a release's
  # `git status` stays empty and no reader mistakes them for local changes ("dirty (4)", 2026-11-20)
  if [ -d "$d/.git" ] && mkdir -p "$d/.git/info" 2>/dev/null; then
    for p in $SHARED_PATHS state .release-proved .release-adopted; do
      grep -qxF "/$p" "$d/.git/info/exclude" 2>/dev/null || printf '/%s\n' "$p" >> "$d/.git/info/exclude"
    done
  fi
}

# ── the proof: every app, judged on fit, not presence ──────────────────────────────────────────────────────────
electron_for() {  # <release> <app> → the binary this app will run
  local d="$1" a="$2"
  # shellcheck disable=SC1091
  ( . "$d/bin/desktop/electron-lib.sh"; electron_bin "$d/apps/$a" "$d" ) 2>/dev/null
}
declared_major() {  # <release> <app> → the Electron major the app declares (empty when it declares none)
  python3 - "$1/apps/$2/package.json" <<'PY' 2>/dev/null
import json,re,sys
d=json.load(open(sys.argv[1]))
v=(d.get('dependencies',{}) or {}).get('electron') or (d.get('devDependencies',{}) or {}).get('electron') or ''
m=re.search(r'(\d+)',v); print(m.group(1) if m else '')
PY
}
prove() {  # <release> → prints a TOON table, exit 0 only when every row passes
  local d="$1" bad=0 a bin ver want out n
  n=$(echo $APPS | wc -w)
  [ -d "$d/apps/smidja-factory/apps/visualizer" ] && n=$((n+1))   # the smithy's eye is judged too
  say "release-proof[$n]{app,state,detail}:"
  for a in $APPS; do
    [ -d "$d/apps/$a" ] || { row "$a" skip "not in this release"; continue; }
    bin="$(electron_for "$d" "$a")"
    case "$a" in bilskirnir|rodd) [ -n "$bin" ] || bin="" ;; esac
    if [ -z "$bin" ]; then row "$a" FAIL "no Electron inside the release"; bad=1; continue; fi
    case "$bin" in "$d"/*) ;; *) row "$a" FAIL "Electron comes from outside the release: $bin"; bad=1; continue ;; esac
    # A PROBE IS NOT A BROWSER (2026-11-20, measured). `electron --version` aborts on a machine where the packaged
    # `chrome-sandbox` is not root-owned 4755 — which is every per-user install — so the proof failed on a box whose
    # release was perfectly good: "The SUID sandbox helper binary was found, but is not configured correctly", exit 14.
    # The version is a FILE the package ships (`dist/version`); ask that first, and only fall back to running the
    # binary with the sandbox disabled, which is exactly what a version probe is.
    ver=""
    for vf in "$(dirname "$bin")/version" "$(dirname "$bin")/dist/version"; do
      [ -r "$vf" ] && { ver="$(tr -d 'v\n' <"$vf")"; break; }
    done
    [ -n "$ver" ] || ver="$(ELECTRON_DISABLE_SANDBOX=1 "$bin" --version --no-sandbox 2>/dev/null | tr -d v)"
    [ -n "$ver" ] || { row "$a" FAIL "$bin does not answer --version (no dist/version file, and the sandbox helper is not usable)"; bad=1; continue; }
    want="$(declared_major "$d" "$a")"
    if [ -n "$want" ] && [ "${ver%%.*}" != "$want" ]; then row "$a" FAIL "declares Electron $want, would run $ver"; bad=1; continue; fi
    case "$a" in
      hlidskjalf|odrerir) [ -f "$d/apps/$a/dist/index.html" ] || { row "$a" FAIL "not built (no dist/index.html)"; bad=1; continue; } ;;
      sessrumnir) [ -d "$d/apps/$a/out/main" ] || { row "$a" FAIL "not built (no out/main)"; bad=1; continue; }
                  out="$(cd "$d/apps/$a" && ELECTRON_RUN_AS_NODE=1 ELECTRON_DISABLE_SANDBOX=1 "$bin" --no-sandbox -e "require('node-pty');console.log('ok')" 2>&1 | tail -1)"
                  [ "$out" = ok ] || { row "$a" FAIL "node-pty does not load in Electron $ver: $out"; bad=1; continue; } ;;
      bilskirnir) [ -f "$d/apps/$a/web/dist/index.html" ] || { row "$a" FAIL "not built (no web/dist/index.html)"; bad=1; continue; } ;;
      rodd) [ -d "$d/apps/$a/ui" ] || { row "$a" FAIL "the face is not fetched (no ui/)"; bad=1; continue; } ;;
    esac
    row "$a" ok "Electron $ver from the release"
  done
  # the smithy's eye (plan 288 step 7): its bundle is built in the release, and the server that serves it
  # reads ./dist — so a release without it answers :8437 with an empty view. Judged, never assumed.
  if [ -d "$d/apps/smidja-factory/apps/visualizer" ]; then
    if [ -f "$d/apps/smidja-factory/apps/visualizer/dist/index.html" ]; then
      row visualizer ok "UI built in the release (served on :8437)"
    elif command -v bun >/dev/null 2>&1; then
      row visualizer FAIL "not built (no dist/index.html) — bun is present, so the build was skipped, not impossible"; bad=1
    else
      row visualizer skip "not built and no bun on this machine — the smithy serves its API with no UI"
    fi
  fi
  return "$bad"
}

# ── the dependency closure: borrow a proved one, or install it ─────────────────────────────────────────────────
# borrow_closure <prev> <new> — hard-link prev's installed modules into a new release; exit 1 when it cannot be honest.
#
# npm HOISTS most packages to the root node_modules, but it NESTS a package inside the workspace that owns it
# whenever it cannot hoist it. Measured on 2026-11-20: @xterm/xterm 6 lives at apps/hlidskjalf/node_modules/@xterm/xterm
# and nowhere else. Copying the root closure alone therefore drops it, Hlidskjalf's `tsc --noEmit` fails with TS2307,
# and the release still reported that it had borrowed a proved closure. So every nested node_modules is borrowed too,
# and a borrow that cannot deliver what the destination's own lock declares is REFUSED — the caller installs instead.
borrow_closure() {  # <prev-dir> <new-dir>
  local src="${1%/.}" dst="${2%/.}" nm rel ws
  for ws in $(grep -oE '"(apps|packages|systems|tools|src)/[^"]+/node_modules/' "$dst/package-lock.json" 2>/dev/null | tr -d '"' | sed 's#/node_modules/$##' | sort -u); do
    [ -d "$src/$ws/node_modules" ] || return 1
  done
  cp -al "$src/node_modules" "$dst/node_modules" || return 1
  while IFS= read -r nm; do
    rel="${nm#"$src"/}"
    [ "$rel" = node_modules ] && continue
    # only into a workspace the NEW tree has: an app that left (the split) keeps its modules in the old release,
    # and recreating its folder here made the build compile an app that is no longer in this tree (2026-11-20)
    [ -d "$dst/$(dirname "$rel")" ] || continue
    cp -al "$nm" "$dst/$rel" || return 1
  done < <(find "$src" -mindepth 2 -maxdepth 4 -type d -name node_modules -not -path '*/node_modules/*' -prune -print 2>/dev/null)
  return 0
}

# ── build ──────────────────────────────────────────────────────────────────────────────────────────────────────
build() {
  local ref="origin/main" from="$SRC_DEFAULT" sha url tmp log d prev
  while [ $# -gt 0 ]; do case "$1" in
    --ref) ref="$2"; shift 2 ;; --from) from="$2"; shift 2 ;; *) fail "unknown option $1" ;; esac; done
  # `--from` may be a URL (plan 366): the release engine keeps one bare mirror of it and updates that, so a build never
  # reads a stale local branch. `--ref main` means the REMOTE main: origin/<ref> is tried before a local <ref>, because
  # the runtime's own local main lags (it rebuilt e5ebd388 on 2026-11-24, a day behind).
  local mirror=0 cache c
  case "$from" in
    *://*|git@*)
      mkdir -p "$REL"; cache="$REL/.source-$(printf '%s' "$from" | cksum | cut -d' ' -f1).git"
      if [ -d "$cache" ]; then git -C "$cache" remote update -q 2>/dev/null || say "warning	fetch of $from failed — building from the last mirror"
      else git clone -q --mirror "$from" "$cache" || fail "cannot clone $from"; fi
      from="$cache"; mirror=1 ;;
    *) git -C "$from" fetch -q origin 2>/dev/null || say "warning	fetch failed — building from what $from already has" ;;
  esac
  sha=""
  for c in "origin/${ref#origin/}" "$ref"; do
    [ "$mirror" = 1 ] && c="${c#origin/}"
    sha="$(git -C "$from" rev-parse --verify -q "$c^{commit}" 2>/dev/null)" && break
  done
  [ -n "$sha" ] || fail "no commit $ref in $from"
  [ "${YMIR_RELEASE_RESOLVE_ONLY:-0}" = 1 ] && { say "resolved	${sha:0:12}"; return 0; }   # the test seam: which commit would be built
  sha="${sha:0:12}"; d="$REL/$sha"
  if [ -d "$d" ]; then
    [ -f "$d/.release-proved" ] || fail "existing unproved release at $d — inspect it before rebuilding"
    bash "$state_guard" "$SHARED" "$d" || fail "conflicting release state"
  fi
  if [ -f "$d/.release-proved" ]; then say "release	$d	already built and proved"; return 0; fi
  tmp="$(mktemp -d "$REL/.building-$sha-XXXXXXXX")" || fail "cannot stage release"
  log="$LOGDIR/build-$sha.log"
  say "build	$sha	from $from ($ref) — log $log"
  style_title "release" "building $sha — a release is cut whole, proved, and only then flipped"
  # the build body runs under the cloth's step: one rune while it works, one line when it ends.
  # Its own detailed trace (set -x) still goes to $log, which the failure branch below tails.
  _build_body() (
    # a build must never touch the running machine: no service restart, no launcher or key redrawn from this folder
    export YMIR_FLEET_DEPLOY=off YMIR_SKIP_DESKTOP=1 BILSKIRNIR_DESKTOP=0
    set -x
    git clone -q --no-checkout --local "$from" "$tmp" || exit 10
    url="$(git -C "$from" remote get-url origin 2>/dev/null)"; [ -n "$url" ] && git -C "$tmp" remote set-url origin "$url"
    git -C "$tmp" checkout -q -B main "$sha" || exit 11
    bash "$state_guard" --ref HEAD "$tmp" "$SHARED" || exit 11
    git -C "$tmp" branch -q --set-upstream-to=origin/main main 2>/dev/null || true
    # GENERATED REGISTERS ARE BUILT HERE (plan 443): they are ignored by git and never committed by
    # a PR, so a release is the one place they are materialised for the runtime that reads them.
    if [ -f "$tmp/bin/gates/registers.sh" ]; then
      ( cd "$tmp" && bash bin/gates/registers.sh generate ) >> "$log" 2>&1 || exit 20
    fi
    if [ -f "$tmp/bin/records/weave-features.sh" ]; then
      ( cd "$tmp" && bash bin/records/weave-features.sh ) >> "$log" 2>&1 || exit 20
    fi
    prev="$(readlink -f "$CUR" 2>/dev/null)"
    # the dependency closure — a release whose lock files match the running one borrows its modules as hard links
    for m in . apps/bilskirnir apps/rodd; do
      [ -f "$tmp/$m/package-lock.json" ] || continue
      if [ -n "$prev" ] && [ -d "$prev/$m/node_modules" ] && cmp -s "$prev/$m/package-lock.json" "$tmp/$m/package-lock.json" \
         && borrow_closure "$prev/$m" "$tmp/$m"; then
        :   # borrowed as hard links, whole (the root closure AND every workspace's own nested modules)
      else
        rm -rf "$tmp/$m/node_modules"
        ( cd "$tmp/$m" && npm ci --include=dev --no-audit --no-fund ) || exit 13
      fi
    done
    # Electron's own runtime: npm may refuse its download script; the house fetch places it without npm's permission
    for a in hlidskjalf sessrumnir rodd; do
      [ -d "$tmp/apps/$a" ] || continue
      ( . "$tmp/bin/desktop/electron-lib.sh"; [ "$(electron_runtime_state "$tmp/apps/$a" "$tmp")" = ok ] || electron_fetch_runtime "$tmp/apps/$a" "$tmp" ) || exit 14
    done
    # every app built inside the release — nothing builds at a click, nothing serves a dev server
    ( cd "$tmp" && npm run build -w apps/hlidskjalf ) || exit 15
    # Óðrerir only while it is in this tree (the split, 2026-11-19: apps.sh builds it into its own release)
    if [ -d "$tmp/apps/odrerir" ]; then ( cd "$tmp" && npm run build -w apps/odrerir ) || exit 15; fi
    # once Sessrúmnir has left for its own repo (the split, 2026-11-19), apps.sh builds it into its own release
    if [ -d "$tmp/apps/sessrumnir" ]; then
      ( cd "$tmp/apps/sessrumnir" && npm run build ) || exit 16
      ( cd "$tmp/apps/sessrumnir" && npx --no-install electron-builder install-app-deps ) || exit 17
    fi
    # Once the hall has left for its own repo (the split, 2026-11-19), apps.sh builds it into its own release.
    if [ -d "$tmp/apps/bilskirnir" ]; then ( cd "$tmp/apps/bilskirnir" && npm run build -w web ) || exit 18; fi
    # The smithy's EYE is a nested app with its own bun lockfile, so the root `npm ci` never installs it
    # and its bundle was never built here — a release therefore served :8437 with no UI at all
    # ("No ./dist build found"), while the tree kept a committed dist/ that hid the fault. The bundle
    # left git on 2026-11-14 (plan 288 step 7, plan 287 P4); the release builds it, or says it did not.
    # Once the smithy has left for its own repo (the split, 2026-11-19) a release carries no viewer to
    # build: bin/apps/apps.sh builds it into the smithy's own release.
    if [ ! -d "$tmp/apps/smidja-factory/apps/visualizer" ]; then
      printf 'visualizer SKIP the smithy is not in this tree — it installs into its own home (bin/apps/apps.sh)\n'
    elif command -v bun >/dev/null 2>&1; then
      ( cd "$tmp/apps/smidja-factory/apps/visualizer" && bun install --frozen-lockfile && bunx vite build ) || exit 19
    else
      printf 'visualizer SKIP no bun on this machine — the smithy serves its API with no UI\n'
    fi
    # the house's git guards, as the installer seats them in a working tree (Eir judges the pin's hooks too)
    for h in "$tmp"/.githooks/*; do [ -f "$h" ] && install -m 755 "$h" "$tmp/.git/hooks/$(basename "$h")"; done
    bash "$state_guard" --check "$tmp" "$SHARED" || exit 11
    link_shared "$tmp"
  )
  # `blog`, not `log`: style_step keeps its own local `log`, and bash scopes locals dynamically
  local blog="$log"
  _build_run() { _build_body > "$blog" 2>&1; }
  style_step "cloning, installing and building $sha" -- _build_run
  local rc=$?
  if [ "$rc" != 0 ]; then say "FAIL	build stopped at step $rc — the last lines of $log:"; tail -15 "$log"; return 1; fi
  # the house's own per-app setup runs IN the release (the data home links, Rödd's face, the launcher entries)
  if [ -x "$tmp/apps/rodd/setup.sh" ]; then ( cd "$tmp/apps/rodd" && YMIR_FLEET_DEPLOY=off YMIR_SKIP_DESKTOP=1 YMIR_RUNTIME_DIR="$PIN" ./setup.sh ) >> "$log" 2>&1 || { say "FAIL	apps/rodd/setup.sh — see $log"; return 1; }; fi
  if [ -x "$tmp/apps/bilskirnir/scripts/data-home.sh" ]; then ( "$tmp/apps/bilskirnir/scripts/data-home.sh" ) >> "$log" 2>&1 || true; fi
  # Óðrerir's live board is written by a nightly job into the app's folder; a release whose shared copy is still
  # empty gets one now, so the hall never opens on a 404 (plan 275 S16)
  if [ -d "$tmp/apps/odrerir" ] && [ ! -s "$SHARED/apps/odrerir/public/livehall.json" ] && [ -x "$tmp/bin/time/nornir-job-hall-snapshot.sh" ]; then
    BROKK_ROOT_OVERRIDE="$tmp" bash "$tmp/bin/time/nornir-job-hall-snapshot.sh" >> "$log" 2>&1 || true
  fi
  # After the split (2026-11-19) the hall lives in its own home and its board is STATE
  # (${XDG_STATE_HOME:-~/.local/state}/odrerir/livehall.json); the gate above never fires again, so the same
  # first board is written there when the hall is installed and its board is still empty.
  _odrerir_board="${ODRERIR_BOARD:-${XDG_STATE_HOME:-$HOME/.local/state}/odrerir/livehall.json}"
  if [ ! -d "$tmp/apps/odrerir" ] && [ ! -s "$_odrerir_board" ] && [ -x "$tmp/bin/time/nornir-job-hall-snapshot.sh" ] \
     && [ "$(bash "$tmp/bin/apps/app-path.sh" odrerir 2>/dev/null)" != "" ]; then
    BROKK_ROOT_OVERRIDE="$tmp" bash "$tmp/bin/time/nornir-job-hall-snapshot.sh" >> "$log" 2>&1 || true
  fi
  unset _odrerir_board
  if ! prove "$tmp"; then say "FAIL	the release did not prove — it stays unbuilt at $tmp"; return 1; fi
  mv_t "$tmp" "$d" || fail "cannot place built release at $d"
  core_venv "$d" "$log" || { say "FAIL	the core's environment did not build — see $log"; return 1; }
  now_iso > "$d/.release-proved"
  say "release	$d	built and proved"
}

# The core's own environment (plan 318 §6 step 1): `.venv` built from the lock, in the release's FINAL folder,
# because a venv holds absolute paths. A machine without uv says so; `ymir` there is not available yet.
core_venv() {  # <release-dir> <log>
  [ -f "$1/uv.lock" ] || return 0
  local PATH="$PATH:$HOME/.local/bin"   # uv's own install road; a non-login ssh shell does not carry it
  command -v uv >/dev/null 2>&1 || { say "venv	SKIP	no uv on this machine — bin/ymir will not run from this release"; return 0; }
  uv sync --frozen --no-dev --project "$1" >>"$2" 2>&1
}

# ── flip and rollback: one atomic rename ──────────────────────────────────────────────────────────────────────
# A flip is not finished when the link moves: every service raised from the pin
# before it keeps answering from the release it started in (the gate API and the
# SPA served e713188ca4e2 for eight hours after the pin moved, plan 275 item 27).
# So a flip RESTARTS the long-running services that run from a release, and says
# which of them answered — a restart that fails is printed, never swallowed.
# Desktop windows are deliberately NOT restarted: an open window keeps the release
# it started from (that is the design), and closing a window the operator is using
# to apply an update is not this door's work.
restart_services() {  # <release-dir> [--only-stale] [--dry-run]
  local d="$1"; shift || true
  [ "${YMIR_RELEASE_RESTART:-on}" = off ] && { say "restart	skipped	YMIR_RELEASE_RESTART=off — the services still run the release they started in"; return 0; }
  [ -x "$d/bin/engine/release-services.sh" ] || { say "restart	skipped	no bin/engine/release-services.sh in $d"; return 0; }
  say "restart[]: "
  YMIR_RUNTIME_DIR="$PIN" YMIR_RELEASES="$BASE" YMIR_RELEASE_SERVICES_ROOT="$d" \
    bash "$d/bin/engine/release-services.sh" restart "$@"
}

repoint_roots() {  # <release-dir> — the root configs follow the pin, so a seat started in it loads ONE home
  # A flip is not finished when the link moves (2026-12-11): every root agent's config names the RELEASE, not
  # the pin, because pi de-duplicates on `path.resolve` (follows no symlink) while its cwd is physical — a
  # config naming the pin is a second home beside the same tree, and the seat refuses every extension it would
  # load. So the release that lands re-points them, and a held path is printed, never guessed at.
  local d="$1"
  [ -x "$d/bin/seat/runtime-root.sh" ] || { say "roots\tskipped\tno bin/seat/runtime-root.sh in $d"; return 0; }
  say "roots[]: "
  YMIR_RUNTIME_DIR="$PIN" bash "$d/bin/seat/runtime-root.sh" repoint \
    || say "roots\tFAILED\tbin/seat/runtime-root.sh repoint exited $? — the root configs still name the old release"
}

write_units() {  # <release-dir> — a pin move re-renders the units (plan 417 §3.11)
  # The update loop's pin road calls only `flip`, so a release that changed a unit left every seat running the old
  # text until a hand ran `units.sh write` (heimdall, 2026-12-13). Written from the NEW release, restarting nothing
  # (the restart below does that). Only when the running pin really is this release: a flip of a scratch shelf
  # never touches this machine's units.
  local d="$1"
  [ "${YMIR_RELEASE_UNITS:-on}" = off ] && { say "units\tskipped\tYMIR_RELEASE_UNITS=off"; return 0; }
  [ "$(readlink -f "$PIN" 2>/dev/null)" = "$(readlink -f "$d")" ] || return 0
  [ -x "$d/bin/engine/units.sh" ] || { say "units\tskipped\tno bin/engine/units.sh in $d"; return 0; }
  say "units[]: "
  YMIR_RUNTIME_DIR="$PIN" bash "$d/bin/engine/units.sh" write --no-restart \
    || say "units\tFAILED\tbin/engine/units.sh write exited $? — run it by hand on this seat"
}

flip() {
  local no_restart=0 a; local args=()
  for a in "$@"; do case "$a" in
    --no-restart) no_restart=1 ;;
    *) args+=("$a") ;;
  esac; done
  set -- "${args[@]}"
  local d; d="$(resolve_sha "${1:?flip <sha>}")"
  [ -n "$d" ] && [ -f "$d/.release-proved" ] || fail "no PROVED release for $1"
  local roots=("$d" "$SHARED")
  if [ -d "$CUR" ]; then roots+=("$CUR"); fi
  bash "$state_guard" "${roots[@]}" || fail "conflicting release state"
  # THE RELEASE'S KEY (plan 304 phase 4): a second flip to the release that is current AND was restarted is a no-op;
  # it used to restart every service again and overwrite `previous` with itself, which lost the rollback target.
  local key="release:${d##*/}" brk=(env "YMIR_BREAKER_DIR=${YMIR_BREAKER_DIR:-$BASE/breaker}" bash "$(dirname "${BASH_SOURCE[0]}")/../agents/breaker.sh") said
  if [ "$(readlink -f "$CUR" 2>/dev/null)" = "$(readlink -f "$d")" ]; then
    said="$("${brk[@]}" key claim "$key")"
    case "$?" in 10|11) say "current	$d"; say "flip	$said"; return 0 ;; esac
    "${brk[@]}" key release "$key"
  else
    readlink -f "$CUR" 2>/dev/null > "$BASE/previous" || true
  fi
  ln -sfn "$d" "$CUR.tmp-$$" && mv_t "$CUR.tmp-$$" "$CUR" || fail "the flip did not land"
  say "current	$d"
  repoint_roots "$d" || true
  write_units "$d"
  if [ "$no_restart" = 1 ]; then
    say "restart	skipped	--no-restart — the services still run the release they started in"
  else
    if restart_services "$d" && [ "${YMIR_RELEASE_RESTART:-on}" != off ]; then "${brk[@]}" key done "$key"; fi
  fi
  # THE FLIP'S EXIT LIST (plan 435 item 1): a scheduler loop or a stray process that still names an
  # older release is restarted when the register owns it, and named (non-zero) when it does not.
  if [ "${YMIR_RELEASE_SETTLE:-on}" != off ] && [ -x "$d/bin/engine/flip-settle.sh" ]; then
    say "settle[]: "
    YMIR_RUNTIME_DIR="$PIN" YMIR_RELEASES="$BASE" bash "$d/bin/engine/flip-settle.sh" \
      || fail "the flip is red: a process or unit still runs an older release (bin/engine/flip-settle.sh)"
  fi
  # keep KEEP releases besides current and previous; never delete either. This runs AFTER the restart, so the
  # pruner sees an honest picture: a release a *desktop window* still runs from is kept, one only a service held
  # (and which has now been restarted) is free to go.
  local keep_cur keep_prev n=0 r
  keep_cur="$(readlink -f "$CUR")"; keep_prev="$(cat "$BASE/previous" 2>/dev/null)"
  for r in $(ls -1dt "$REL"/*/ 2>/dev/null); do
    r="${r%/}"; [ "$r" = "$keep_cur" ] || [ "$r" = "$keep_prev" ] && continue
    # a release a running process still uses (its folder, its command line) is never deleted: an app server
    # started from it would answer 404 the moment its files vanished (a second machine, 2026-11-12: Óðrerir's page)
    if in_use "$r"; then say "kept	$r	(still in use by a running process)"; continue; fi
    if { [ -e "$r/state" ] || [ -L "$r/state" ]; } && ! bash "$state_guard" --check "$r"; then
      say "kept	$r	(conflicting state)"; continue
    fi
    n=$((n+1)); if [ "$n" -gt "$KEEP" ]; then rm -rf "$r" && say "pruned	$r"; fi
  done
  return 0
}
in_use() {  # <release-dir> → 0 when any process runs from it
  local p
  if [ ! -d /proc/self ]; then  # no /proc (a Mac): ask lsof for working directories and ps for command lines
    lsof -nP -a -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | grep -qE "^$1(/|$)" && return 0
    ps -axo command= 2>/dev/null | grep -qF "$1/" && return 0
    return 1
  fi
  for p in /proc/[0-9]*; do
    case "$(readlink "$p/cwd" 2>/dev/null)" in "$1"|"$1"/*) return 0 ;; esac
    { tr '\0' ' ' < "$p/cmdline"; } 2>/dev/null | grep -qF "$1/" && return 0
  done
  return 1
}
rollback() {
  local p; p="$(cat "$BASE/previous" 2>/dev/null)"
  [ -n "$p" ] && [ -d "$p" ] || fail "no previous release recorded"
  flip "$p"
}

# ── adopt: the old in-place pin becomes the first release, and its path becomes the link ───────────────────────
adopt() {
  bash "$state_guard" "$PIN" "$SHARED" || fail "conflicting state before adoption"
  # Moving the checkout would change the meaning of a relative link.
  if [ ! -L "$PIN" ]; then
    case "$(readlink "$PIN/state")" in /*) ;; *) fail "use an absolute state link before moving the pin" ;; esac
  fi
  [ -L "$PIN" ] && { say "adopt	$PIN is already a link → $(readlink "$PIN")"; return 0; }
  [ -d "$PIN/.git" ] || fail "no pin at $PIN"
  local sha d; sha="$(git -C "$PIN" rev-parse --short=12 HEAD)"; d="$REL/$sha"
  [ -e "$d" ] && fail "$d already exists — build a release and flip it instead"
  # the links are made in the same breath as the move, so the pin's path is absent for microseconds, not for the
  # whole of link_shared (a dev machine, 2026-11-12: a timer started in that gap and failed its CHDIR)
  ln -sfn "$d" "$CUR.tmp-$$" && mv_t "$PIN" "$d" && mv_t "$CUR.tmp-$$" "$CUR" && ln -sfn "$CUR" "$PIN" \
    || fail "could not move the pin"
  link_shared "$d"
  now_iso > "$d/.release-adopted"
  say "adopt	$PIN → $CUR → $d"
}

status() {
  say "release[1]{current,previous,pin}:"
  say "  \"$(readlink -f "$CUR" 2>/dev/null || echo none)\",\"$(cat "$BASE/previous" 2>/dev/null || echo none)\",\"$PIN$([ -L "$PIN" ] && echo " (link)")\""
  say "releases:"; ls -1dt "$REL"/*/ 2>/dev/null | while read -r r; do r="${r%/}"; printf '  %s %s\n' "$(basename "$r")" "$([ -f "$r/.release-proved" ] && echo proved || echo adopted)"; done
}

case "${1:-}" in
  build) shift; build "$@" ;;
  prove) shift; d="$(resolve_sha "${1:?prove <dir|sha>}")"; [ -n "$d" ] || fail "no release $1"; prove "$d" ;;
  flip) shift; flip "$@" ;;
  restart) shift; restart_services "$(readlink -f "$CUR")" "$@" ;;
  rollback) rollback ;;
  adopt) adopt ;;
  status) status ;;
  *) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
