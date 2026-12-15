#!/usr/bin/env bash
# electron-lib.sh — is a desktop shell's runtime actually there?
#
# The trap this exists for: npm blocks a package's install scripts by default
# (npm 11.16+ warns, npm 12 refuses), and Electron's postinstall is what downloads
# its ~100 MB runtime. Without it the install still reports SUCCESS and the web app
# still builds — `node_modules/electron/dist/` is simply partial and `path.txt` is
# never written. So the shell fails to launch while every check says healthy, and
# nobody is told.
#
# The second trap (2026-09-24): the WRONG directory was probed. package.json
# declares a workspace (apps/*), so npm HOISTS each app's electron to the ymir
# ROOT — the app's own node_modules/electron is never created. Every probe that
# looked only at the app dir found nothing that could ever exist, and every guard
# that treated absence as success skipped the mend, and the launcher exec'd a path
# npm will never make. One resolver below knows every shape npm leaves behind, and
# absence is NEVER success.
#
# Ymir refuses that silence: a shell is only "ready" when the runtime verifies.
# Source-safe, functions only.
#
#   electron_bin <app-dir> [root] [pkg]      the resolved electron binary (empty + exit 1 when none)
#   electron_pkg_dir <app-dir> [root] [pkg]  the electron PACKAGE dir (path.txt, dist/) — the fetch target
#   electron_place_dir <app-dir> [root] [pkg]where a fetch must PUT the runtime when none exists
#   electron_runtime_state <app-dir> [root] [pkg]   ok | partial | absent   (exit 0 only for ok)
#   electron_root <app-dir>                  the ymir tree that owns the app (heuristic)
#   electron_is_workspace_member <app-dir> [root]  0/1 — the app is inside a workspace root
#   electron_remedy                           the exact command that mends a partial one
#   electron_fetch_runtime <app-dir> [root] [pkg]   place the runtime without npm's permission
#   fetch_electron_zip <app-dir> [root] [pkg]       the PROVEN zip road
set -u

# The ymir tree root that owns an app dir, for callers that have not resolved
# one: the nearest ancestor whose package.json declares workspaces (a clone) or
# names @zerwiz/ymir (a package). Falls back to the app's grandparent.
electron_root() {  # <app-dir>
  local a="${1-}" c
  [ -n "$a" ] || return 1
  a="$(dirname "$a")"
  while [ -n "$a" ] && [ "$a" != "/" ]; do
    if [ -f "$a/package.json" ]; then
      if grep -q '"workspaces"' "$a/package.json" 2>/dev/null \
         || grep -q '"@zerwiz/ymir"' "$a/package.json" 2>/dev/null; then
        printf '%s' "$a"; return 0
      fi
    fi
    a="$(dirname "$a")"
  done
  printf '%s' "$(dirname "$(dirname "${1-}")")"
}

# A foreign ymir root on the climb (a sibling clone, the primary checkout a
# worktree sits on) must not feed this tree's resolution — its node_modules is
# not this install's. Called before descending each ancestor.
_electron_foreign_root() {  # <ancestor> <root>
  [ -n "$2" ] || return 1
  [ "$1" = "$2" ] && return 1          # the tree itself: keep walking through
  [ -f "$1/package.json" ] || return 1
  grep -q '@zerwiz/ymir' "$1/package.json" 2>/dev/null
}

# The runtime's binary inside dist/ and the release artifact differ per OS (2026-11-16: every path here said the Linux
# `dist/electron` and every fetch took linux-x64, so a Mac unpacked a Linux ELF and never found Electron.app).
_electron_exe() {  # → the binary's path inside dist/ on this OS
  case "$(uname -s 2>/dev/null)" in
    Darwin*) printf 'Electron.app/Contents/MacOS/Electron' ;;
    MINGW*|MSYS*|CYGWIN*) printf 'electron.exe' ;;
    *) printf 'electron' ;;
  esac
}
_electron_artifact() {  # <version> → the release zip for this OS and CPU
  local os arch
  case "$(uname -s 2>/dev/null)" in Darwin*) os=darwin ;; MINGW*|MSYS*|CYGWIN*) os=win32 ;; *) os=linux ;; esac
  case "$(uname -m 2>/dev/null)" in aarch64|arm64) arch=arm64 ;; i?86) arch=ia32 ;; *) arch=x64 ;; esac
  printf 'electron-v%s-%s-%s.zip' "$1" "$os" "$arch"
}

# ── download once (plan 436, P-0190/P-0193) ──
# Every release build downloaded the ~100 MB zip again and capped curl at 300 s, so a slow line stopped the
# whole build at step 14 while the same zip sat in ~/.cache/electron. The fetch now: a verified cached zip
# first (NO network, NO timeout), then a copy from a previous release or the pin of the same version, and only
# then a download — retried with backoff, on a longer cap, and STORED so the next build is free. `unzip -t`
# is the integrity check the sha was for: a truncated or corrupt zip fails it here, never in dist/.
#
# Env: ELECTRON_CACHE (the cache dir, ~/.cache/electron by default) · ELECTRON_FETCH_ATTEMPTS (3) ·
#      ELECTRON_FETCH_BACKOFF (5 s, doubled per attempt) · ELECTRON_FETCH_MAX_TIME (900 s per attempt)
_electron_cache_dirs() {
  # ELECTRON_CACHE REPLACES the default (the @electron/get meaning), so a caller that names a cache is judged
  # against that one only — never a stray copy of another version in the operator's own ~/.cache.
  local d
  if [ -n "${ELECTRON_CACHE:-}" ]; then
    [ -d "$ELECTRON_CACHE" ] && printf '%s\n' "$ELECTRON_CACHE"
    return 0
  fi
  d="${HOME:-}/.cache/electron"
  [ -n "${HOME:-}" ] && [ -d "$d" ] && printf '%s\n' "$d"
  return 0
}

_electron_cached_zip() {  # <version> → the path of a VERIFIED cached zip (empty, exit 1, when none)
  local v="$1" art d f
  art="$(_electron_artifact "$v")"
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    for f in "$d/$art" "$d"/*/"$art" "$d"/*/*/"$art"; do
      [ -f "$f" ] && [ -s "$f" ] || continue
      if command -v unzip >/dev/null 2>&1 && unzip -tq "$f" >/dev/null 2>&1; then printf '%s' "$f"; return 0; fi
    done
  done < <(_electron_cache_dirs)
  return 1
}

_electron_store_zip() {  # <zip> <version> — keep a verified zip so the next build downloads nothing
  local zip="$1" v="$2" d art
  [ -n "${ELECTRON_CACHE:-}${HOME:-}" ] || return 1
  d="${ELECTRON_CACHE:-${HOME}/.cache/electron}"
  art="$(_electron_artifact "$v")"
  [ -d "$d" ] || mkdir -p "$d" 2>/dev/null || return 1
  [ -f "$d/$art" ] && return 0
  cp "$zip" "$d/$art" 2>/dev/null || return 1
}

_electron_borrow_runtime() {  # <place-dir> <version> — copy one release's runtime, same version, no network
  local dir="$1" v="$2" c pj have
  for c in "$(readlink -f "${YMIR_RUNTIME_DIR:-${HOME:-}/.local/share/ymir/current}" 2>/dev/null)" \
           ${HOME:+"$HOME"/.local/share/ymir/releases/*}; do
    [ -n "$c" ] && [ -d "$c" ] || continue
    pj="$c/node_modules/electron/package.json"
    [ -f "$pj" ] || continue
    have="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$pj" 2>/dev/null | head -1)"
    [ "$have" = "$v" ] || continue
    [ -x "$c/node_modules/electron/dist/$(_electron_exe)" ] || continue
    mkdir -p "$dir/dist" 2>/dev/null || continue
    cp -a "$c/node_modules/electron/dist/." "$dir/dist/" 2>/dev/null || continue
    _electron_exe >"$dir/path.txt"
    printf 'electron-lib: reused the runtime of %s (Electron %s) — no download\n' "$c" "$v" >&2
    return 0
  done
  return 1
}

_electron_download() {  # <version> <destination zip> — curl with retries and backoff (long cap on a slow line)
  local v="$1" dest="$2" url art n i wait
  command -v curl >/dev/null 2>&1 || { printf 'electron-lib: curl is absent and no cached runtime was found\n' >&2; return 1; }
  url="https://github.com/electron/electron/releases/download/v${v}/$(_electron_artifact "$v")"
  n="${ELECTRON_FETCH_ATTEMPTS:-3}"; case "$n" in ''|*[!0-9]*) n=3 ;; esac
  wait="${ELECTRON_FETCH_BACKOFF:-5}"; case "$wait" in ''|*[!0-9]*) wait=5 ;; esac
  i=1
  while [ "$i" -le "$n" ]; do
    rm -f "$dest"
    if curl -fsSL --max-time "${ELECTRON_FETCH_MAX_TIME:-900}" --retry 1 --retry-delay 2 -o "$dest" "$url" \
       && [ -s "$dest" ] && unzip -tq "$dest" >/dev/null 2>&1; then
      return 0
    fi
    printf 'electron-lib: download attempt %s/%s failed for %s\n' "$i" "$n" "$url" >&2
    [ "$i" = "$n" ] && break
    sleep "$wait"; wait=$(( wait * 2 )); i=$(( i + 1 ))
  done
  return 1
}

# THE one resolver (P1, 2026-09-24). Every shape npm can leave behind, searched
# in order:
#   (1) the app-local runtime       $app/node_modules/electron
#   (2) the nearest ancestor hoist  the first node_modules/electron up the tree —
#                                   the workspace-root hoist in a clone, the
#                                   shared scope in an npm install
#   (3) the sibling package         $(dirname $root)/@zerwiz/<pkg> — the app
#                                   hoisted OUT of the ymir package to sit beside it
# No caller hardcodes an app-local electron path again: this is the only place
# that knows the shapes. Each candidate is verified executable, never assumed.
# plan 275 (2026-11-13): an Electron of the WRONG MAJOR is not the app's Electron. A tree updated in place kept
# Electron 33 in node_modules after package.json pinned 43.8.9; the resolver took the first binary it met, and Rödd's
# window died with "WebSocket is not defined" (Node in Electron 33 has none) — a riddle where a sentence was owed.
_electron_want_major() {  # <app-dir> → the major the app declares (empty when it declares none)
  sed -n 's/.*"electron"[[:space:]]*:[[:space:]]*"[^0-9]*\([0-9][0-9]*\).*/\1/p' "$1/package.json" 2>/dev/null | head -1
}
_electron_have_major() {  # <binary> → the major of the package that ships it
  sed -n 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([0-9][0-9]*\).*/\1/p' "$(dirname "$(dirname "$1")")/package.json" 2>/dev/null | head -1
}
_electron_fits() {  # <app-dir> <binary> → 0 when the binary's major is the declared one (or either is unknown)
  local want have; want="$(_electron_want_major "$1")"; have="$(_electron_have_major "$2")"
  [ -z "$want" ] || [ -z "$have" ] || [ "$want" = "$have" ] && return 0
  printf 'electron-lib: %s is Electron %s but %s declares %s — run npm ci in the tree (skipped)\n' "$2" "$have" "$1/package.json" "$want" >&2
  return 1
}

electron_bin() {  # <app-dir> [root] [pkg] → prints the binary; exit 0 found / 1 not
  local app="${1-}" root="${2-}"; local pkg="${3:-${app##*/}}" c
  [ -n "$app" ] && [ -d "$app" ] || return 1
  [ -z "$root" ] && root="$(electron_root "$app")"
  # physical paths on both sides (plan 275): a pin that is a LINK to a release must not read as a foreign root
  app="$(cd "$app" && pwd -P)"; [ -d "$root" ] && root="$(cd "$root" && pwd -P)"
  local a="$app"
  # (1)+(2): walk up from the app, checking node_modules/electron at each stop —
  # and when a stop IS a node_modules dir, checking electron directly inside it.
  while [ -n "$a" ] && [ "$a" != "/" ]; do
    _electron_foreign_root "$a" "$root" && break
    if [ "${a##*/}" = node_modules ]; then c="$a/electron/dist/$(_electron_exe)"; else c="$a/node_modules/electron/dist/$(_electron_exe)"; fi
    [ -x "$c" ] && _electron_fits "$app" "$c" && { printf '%s' "$c"; return 0; }
    a="$(dirname "$a")"
  done
  # (3) the sibling package's own runtime
  c="$(dirname "$root")/$pkg/node_modules/electron/dist/$(_electron_exe)"
  [ -x "$c" ] && _electron_fits "$app" "$c" && { printf '%s' "$c"; return 0; }
  # (4) the house's own runtime. An app installed in its OWN home (the split, 2026-11-19:
  # ~/.local/share/ymir-apps/<app>/current) is no longer under the tree, so the climb above never
  # reaches the root's node_modules, and an app whose window IS the house's desktop shell (odrerir)
  # ships no Electron of its own. The shell's runtime at the root is the one it is opened with.
  c="$root/node_modules/electron/dist/$(_electron_exe)"
  [ -n "$root" ] && [ -x "$c" ] && _electron_fits "$app" "$c" && { printf '%s' "$c"; return 0; }
  return 1
}

# The electron PACKAGE dir (the parent of dist/, holding path.txt) — mirror of
# electron_bin's search, returning the dir instead of the binary.
electron_pkg_dir() {  # <app-dir> [root] [pkg]
  local app="${1-}" root="${2-}"; local pkg="${3:-${app##*/}}" c
  [ -n "$app" ] && [ -d "$app" ] || return 1
  [ -z "$root" ] && root="$(electron_root "$app")"
  # physical paths on both sides (plan 275): a pin that is a LINK to a release must not read as a foreign root
  app="$(cd "$app" && pwd -P)"; [ -d "$root" ] && root="$(cd "$root" && pwd -P)"
  local a="$app"
  while [ -n "$a" ] && [ "$a" != "/" ]; do
    _electron_foreign_root "$a" "$root" && break
    if [ "${a##*/}" = node_modules ]; then c="$a/electron"; else c="$a/node_modules/electron"; fi
    [ -d "$c" ] && { printf '%s' "$c"; return 0; }
    a="$(dirname "$a")"
  done
  c="$(dirname "$root")/$pkg/node_modules/electron"
  [ -d "$c" ] && { printf '%s' "$c"; return 0; }
  c="$root/node_modules/electron"   # (4) the house's own runtime, for an app in its own home
  [ -n "$root" ] && [ -d "$c" ] && { printf '%s' "$c"; return 0; }
  return 1
}

# Where a fetch must PUT the runtime when no electron package exists anywhere:
# the workspace root's node_modules/electron (the hoist seat npm guarantees)
# when the app is a member; the app's own node_modules only for a standalone
# app. The RUNNING search (electron_bin) already prefers the nearest installed
# one — this is only the *placement* answer for a missing runtime (P3).
electron_place_dir() {  # <app-dir> [root] [pkg]
  local app="${1-}" root="${2-}"; local pkg="${3:-${app##*/}}" d
  [ -n "$app" ] && [ -d "$app" ] || return 1
  [ -z "$root" ] && root="$(electron_root "$app")"
  d="$(electron_pkg_dir "$app" "$root" "$pkg")" && [ -n "$d" ] && { printf '%s' "$d"; return 0; }
  if electron_is_workspace_member "$app" "$root"; then
    printf '%s' "$root/node_modules/electron"; return 0
  fi
  printf '%s' "$app/node_modules/electron"; return 0
}

# Is the app inside a tree that declares workspaces? npm will hoist a workspace
# member's deps to that root — installing inside the member reconciles the tree
# and REMOVES the local node_modules (the 2026-09-24 deletion).
electron_is_workspace_member() {  # <app-dir> [root]
  local app="${1-}" root="${2-}"
  [ -n "$app" ] && [ -n "$root" ] || return 1
  [ -f "$root/package.json" ] || return 1
  grep -q '"workspaces"' "$root/package.json" 2>/dev/null || return 1
  case "$app" in "$root"/*) return 0 ;; *) return 1 ;; esac
}

# ok only when the resolver yields an executable binary. partial when an
# electron PACKAGE is present (npm did install it) but the binary is not there
# or not runnable — the gated-postinstall shape. absent when nothing is found.
# Absence is never 'ok'. (P2)
electron_runtime_state() {  # <app-dir> [root] [pkg] → ok | partial | absent
  local app="${1-}" root="${2-}"; local pkg="${3:-${app##*/}}" dir
  [ -n "$app" ] && [ -d "$app" ] || { printf 'absent'; return 1; }
  [ -z "$root" ] && root="$(electron_root "$app")"
  if electron_bin "$app" "$root" "$pkg" >/dev/null; then printf 'ok'; return 0; fi
  if dir="$(electron_pkg_dir "$app" "$root" "$pkg")" && [ -n "$dir" ]; then
    printf 'partial'; return 1
  fi
  printf 'absent'; return 1
}

electron_remedy() {
  printf 'the runtime download was skipped by npm — approve and rebuild:\n'
  printf '  npm install-scripts approve electron && npm rebuild electron\n'
  printf 'yonder: bin/engine/ymir-install.sh --no-desktop if the web surfaces are enough\n'
}


# ── the mend roads — all resolver-aware, all placing into the resolved dir ──

# npm 11+ gates postinstall scripts (allowScripts), so Electron's binary is
# often never downloaded even though the package installed. This fetches the
# release and places it, version-exact, npm-independent, into the RESOLVED
# electron dir (P3): the workspace root's hoist for a member, app-local else.
electron_fetch_runtime() {  # <app-dir> [root] [pkg]
  local app="${1-}" root="${2-}"; local pkg="${3:-${app##*/}}" dir v tmp
  [ -d "$app" ] || return 1
  [ -z "$root" ] && root="$(electron_root "$app")"
  dir="$(electron_place_dir "$app" "$root" "$pkg")" || return 1
  [ -d "$dir" ] || mkdir -p "$dir" || return 1
  [ -f "$dir/path.txt" ] && [ -x "$dir/dist/$(_electron_exe)" ] && return 0
  # The exact version: the app's own manifest when it pins electron, else the
  # electron package's manifest already sitting in the place dir.
  # The exact version npm INSTALLED comes first (the lock decides it); the app's declared range is only a fallback —
  # a range like ^43.7.3 is not the version the lock resolved (43.8.9 on 2026-11-12), and fetching the range's floor
  # put a runtime beside a package of another version (plan 275 S10).
  v="$(node -e "console.log(require('$dir/package.json').version)" 2>/dev/null || true)"
  if [ -z "$v" ] && [ -f "$app/package.json" ]; then
    v="$(sed -n 's/.*"electron"[[:space:]]*:[[:space:]]*"[^0-9]*\([0-9][0-9.]*\).*/\1/p' "$app/package.json" 2>/dev/null | head -1)"
  fi
  [ -n "$v" ] || { printf 'electron_fetch_runtime: no electron version to fetch for %s\n' "$app" >&2; return 1; }
  command -v unzip >/dev/null 2>&1 || return 1
  # curl is only needed for the third road; a cached or borrowed runtime needs no network at all
  # 1. a VERIFIED cached zip: no network at all, so no timeout and no second download (P-0190, P-0193)
  local zip=""
  zip="$(_electron_cached_zip "$v" || true)"
  if [ -n "$zip" ]; then
    mkdir -p "$dir/dist" && unzip -q -o "$zip" -d "$dir/dist" && _electron_exe >"$dir/path.txt"
    printf 'electron-lib: placed Electron %s from the cache (%s)\n' "$v" "$zip" >&2
  fi
  # 2. the same version, already unpacked by a previous release or the pin: copy it
  if [ ! -x "$dir/dist/$(_electron_exe)" ]; then
    _electron_borrow_runtime "$dir" "$v" || true
  fi
  # 3. download once — retried with backoff, on a longer cap, and kept for the next build
  if [ ! -x "$dir/dist/$(_electron_exe)" ]; then
    tmp="$(mktemp -d)" || return 1
    if _electron_download "$v" "$tmp/e.zip"; then
      mkdir -p "$dir/dist" && unzip -q -o "$tmp/e.zip" -d "$dir/dist" && _electron_exe >"$dir/path.txt"
      _electron_store_zip "$tmp/e.zip" "$v" || true
    fi
    rm -rf "$tmp"
  fi
  # A probe is not a browser: on a per-user install the packaged chrome-sandbox is never root-owned 4755, so a bare
  # `--version` aborts (measured 2026-11-20: "The SUID sandbox helper binary ... is not configured correctly").
  [ -f "$dir/path.txt" ] && [ -x "$dir/dist/$(_electron_exe)" ] && { ELECTRON_DISABLE_SANDBOX=1 "$dir/dist/$(_electron_exe)" --version --no-sandbox >/dev/null 2>&1; }
}

# fetch_electron_zip — the PROVEN road (2026-09-23): the postinstall's silent
# failures leave locales/ without the binary; the zip's direct fetch + unzip
# always lands the runtime. Now resolver-aware (P1): it fetches into the
# RESOLVED electron dir, never an app-local hardcode.
fetch_electron_zip() {  # <app-dir> [root] [pkg]
  local app="${1-}" root="${2-}"; local pkg="${3:-${app##*/}}"
  local dir="$app/node_modules/electron"
  [ -z "$root" ] && root="$(electron_root "$app")"
  dir="$(electron_place_dir "$app" "$root" "$pkg")" || return 1
  [ -d "$dir" ] || mkdir -p "$dir" 2>/dev/null || return 1
  local pkgj="$dir/package.json" v tmp zip
  [ -f "$pkgj" ] || return 1
  v="$(node -e "console.log(require('$pkgj').version)" 2>/dev/null)" || return 1
  zip="$(_electron_cached_zip "$v" || true)"
  if [ -n "$zip" ]; then
    ( cd "$dir" && unzip -oq "$zip" -d dist 2>/dev/null )
    [ -x "$dir/dist/$(_electron_exe)" ] && return 0
  fi
  tmp="$(mktemp -d)" || return 1
  if _electron_download "$v" "$tmp/e.zip"; then
    ( cd "$dir" && unzip -oq "$tmp/e.zip" -d dist 2>/dev/null )
    _electron_store_zip "$tmp/e.zip" "$v" || true
    rm -rf "$tmp"
  else
    rm -rf "$tmp"; return 1
  fi
  [ -x "$dir/dist/$(_electron_exe)" ]
}