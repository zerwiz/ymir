#!/usr/bin/env bash
# test_electron_cache.sh — the Electron runtime is downloaded ONCE (plan 436, P-0190 and P-0193).
#
# Two release builds saturated the line and both hit curl's 300 s cap while the same ~100 MB zip sat in
# ~/.cache/electron; a build stopped at step 14 and the pin could not move. The fetch now, proven here on a
# plant of fakes (a cache dir, a fake zip, a curl shim — no network, nothing real touched):
#
#   · a VERIFIED zip in ELECTRON_CACHE/~/.cache/electron is used with NO network and no timeout at all
#   · a corrupt cached zip is never trusted: the fetch runs instead
#   · the zip is found in the @electron/get hash layout (~/.cache/electron/<sha>/<artifact>) too
#   · a downloaded zip is STORED, so the next build downloads nothing
#   · the download is retried with backoff, and its cap is ELECTRON_FETCH_MAX_TIME (never a fixed 300 s)
#   · the same version already unpacked by the pin or a previous release is copied instead of downloaded
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
LIB="$ROOT/bin/desktop/electron-lib.sh"
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; [ -n "${2-}" ] && printf '      %s\n' "$2"; fail=1; }

[ -r "$LIB" ] || { bad "bin/desktop/electron-lib.sh exists"; exit 1; }
command -v node >/dev/null 2>&1 || { printf 'skip  no node on this host — the electron version comes from its manifest\n'; exit 0; }
case "$(uname -s)" in Darwin*) printf 'skip  a macOS host unpacks Electron.app, not dist/electron\n'; exit 0 ;; esac
command -v unzip >/dev/null 2>&1 || { printf 'skip  no unzip on this host\n'; exit 0; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
# a temp HOME: the check must never read (or write) the operator's real ~/.cache or his running releases
export HOME="$T/home"; mkdir -p "$HOME"
V="43.8.9"
ART="electron-v$V-linux-x64.zip"
export ELECTRON_CACHE="$T/cache"
export YMIR_RUNTIME_DIR="$T/no-runtime-here"
export ELECTRON_FETCH_BACKOFF=0
unset ELECTRON_FETCH_ATTEMPTS ELECTRON_FETCH_MAX_TIME 2>/dev/null || true
mkdir -p "$ELECTRON_CACHE" "$T/bin"

# a valid zip: one executable called `electron`
make_zip() {  # <out>
  mkdir -p "$(dirname "$1")"
  python3 - "$1" <<'PY'
import sys, zipfile
out = sys.argv[1]
with zipfile.ZipFile(out, "w") as z:
    i = zipfile.ZipInfo("electron")
    i.external_attr = (0o755 << 16)
    z.writestr(i, "#!/bin/sh\nexit 0\n")
PY
}

# a fake app tree whose electron PACKAGE is installed and whose runtime is NOT (the npm-gated shape)
mktree() {  # <dir>
  local a="$1/apps/x/node_modules/electron"
  mkdir -p "$a"
  printf '{"electron": "^%s"}\n' "$V" >"$1/package.json"
  printf '{"name": "electron", "version": "%s"}\n' "$V" >"$a/package.json"
  mkdir -p "$a/dist"
}

fetch() {  # <tree> — source the lib and fetch, in a subshell so the lib's variables stay private
  ( . "$LIB"; electron_fetch_runtime "$1/apps/x" "$1" x ) >/dev/null 2>&1
}
runtime_ok() { [ -x "$1/apps/x/node_modules/electron/dist/electron" ]; }

# a curl shim: logs every call, then does what the case asks
cat >"$T/bin/curl" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$CURL_LOG"
n="$(wc -l <"$CURL_LOG" 2>/dev/null || echo 0)"
out=""
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift 2 ;; *) shift ;; esac; done
case "${CURL_MODE:-fail}" in
  fail)       exit 7 ;;
  good)       cp "$CURL_ZIP" "$out" 2>/dev/null && exit 0; exit 7 ;;
  fail-once)  [ "$n" -le 1 ] && exit 7; cp "$CURL_ZIP" "$out" 2>/dev/null && exit 0; exit 7 ;;
esac
exit 7
SH
chmod +x "$T/bin/curl"
export PATH="$T/bin:$PATH" CURL_LOG="$T/curl.log" CURL_ZIP="$T/good.zip"
make_zip "$T/good.zip"
: >"$CURL_LOG"

# ── 1. a verified cached zip: no network at all ──────────────────────────────
make_zip "$ELECTRON_CACHE/$ART"
mktree "$T/t1"; fetch "$T/t1"
runtime_ok "$T/t1" && ok "a verified zip in the cache places the runtime" || bad "the cached zip did not place the runtime"
[ ! -s "$CURL_LOG" ] && ok "a cached zip means NO network — therefore no timeout at all" || bad "curl ran with a cached zip" "$(cat "$CURL_LOG")"

# 2. the @electron/get hash layout is found too
rm -rf "$T/t2"; make_zip "$ELECTRON_CACHE/0123456789abcdef/$ART"; rm -f "$ELECTRON_CACHE/$ART"
mktree "$T/t2"; fetch "$T/t2"
runtime_ok "$T/t2" && [ ! -s "$CURL_LOG" ] && ok "the zip is found in the @electron/get hash layout" || bad "hash layout" "$(cat "$CURL_LOG")"

# ── 3. a corrupt cached zip is not trusted ───────────────────────────────────
rm -rf "$T/t3" "$ELECTRON_CACHE"/*; printf 'not a zip at all' >"$ELECTRON_CACHE/$ART"; : >"$CURL_LOG"
mktree "$T/t3"
CURL_MODE=good fetch "$T/t3"
runtime_ok "$T/t3" && [ -s "$CURL_LOG" ] && ok "a corrupt cached zip is refused and the fetch runs" || bad "corrupt cache trusted" "$(cat "$CURL_LOG")"

# ── 4. a download is stored for the next build ───────────────────────────────
rm -rf "$T/t4" "$ELECTRON_CACHE"/*; : >"$CURL_LOG"
mktree "$T/t4"
CURL_MODE=good fetch "$T/t4"
runtime_ok "$T/t4" && [ -s "$ELECTRON_CACHE/$ART" ] && ok "a downloaded zip is STORED in the cache" || bad "the download was not stored" "$(ls "$ELECTRON_CACHE")"
: >"$CURL_LOG"
rm -rf "$T/t5"; mktree "$T/t5"; fetch "$T/t5"
runtime_ok "$T/t5" && [ ! -s "$CURL_LOG" ] && ok "the next build downloads nothing (the stored zip is used)" || bad "the second build downloaded again" "$(cat "$CURL_LOG")"

# ── 5. retries with backoff, and the cap is configurable (never a fixed 300 s) ─
rm -rf "$T/t6" "$ELECTRON_CACHE"/*; : >"$CURL_LOG"
mktree "$T/t6"
ELECTRON_FETCH_ATTEMPTS=3 YMIR_FETCH_IGNORED=1 CURL_MODE=fail-once ELECTRON_FETCH_MAX_TIME=30 fetch "$T/t6"
[ "$(wc -l <"$CURL_LOG")" = 2 ] && runtime_ok "$T/t6" && ok "a failed download is retried, and the second attempt lands it" || bad "retry" "$(cat "$CURL_LOG")"
grep -q -- '--max-time 30' "$CURL_LOG" && ok "the download's cap is ELECTRON_FETCH_MAX_TIME (no fixed 300 s)" || bad "cap" "$(cat "$CURL_LOG")"

# every attempt failing is a failure, not a silent empty dist
rm -rf "$T/t7" "$ELECTRON_CACHE"/*; mktree "$T/t7"; : >"$CURL_LOG"
ELECTRON_FETCH_ATTEMPTS=2 CURL_MODE=fail fetch "$T/t7"
runtime_ok "$T/t7" && bad "a failed download left a runtime" || ok "every attempt failing leaves no runtime"
[ "$(wc -l <"$CURL_LOG")" = 2 ] && ok "the fetch tried exactly ELECTRON_FETCH_ATTEMPTS times" || bad "attempts" "$(wc -l <"$CURL_LOG")"

# ── 6. a previous release (or the pin) of the same version is reused ──────────
rm -rf "$T/t8" "$ELECTRON_CACHE"/*; : >"$CURL_LOG"
RT="$HOME/.local/share/ymir/releases/abc123"
mkdir -p "$RT/node_modules/electron/dist"
printf '{"name": "electron", "version": "%s"}\n' "$V" >"$RT/node_modules/electron/package.json"
printf '#!/bin/sh\nexit 0\n' >"$RT/node_modules/electron/dist/electron"; chmod +x "$RT/node_modules/electron/dist/electron"
mktree "$T/t8"
( unset YMIR_RUNTIME_DIR; CURL_MODE=fail fetch "$T/t8" )
runtime_ok "$T/t8" && [ ! -s "$CURL_LOG" ] && ok "the same version from a previous release is copied, with no network" || bad "borrow" "$(cat "$CURL_LOG" 2>&1)"

[ "$fail" = 0 ] && printf 'PASS  test_electron_cache\n' || printf 'FAIL  test_electron_cache\n'
exit "$fail"
