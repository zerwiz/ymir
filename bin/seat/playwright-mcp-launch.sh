#!/usr/bin/env bash
# playwright-mcp-launch.sh — the browser door: Microsoft's Playwright MCP server on Playwright's own
# chrome-headless-shell, for every harness (plan 373).
#
# What the door is: `@playwright/mcp` (open source, Microsoft) speaking MCP over stdio, so it has no
# listening port at all and cannot be reached from the network (RULES/24). The browser is the
# headless shell Playwright installs: no window, and the same engine a frame-by-frame filmer needs.
# The profile is in memory (`--isolated`): the operator's own browser, its logins and its tabs are
# never read or written.
#
# Nothing is hard-coded (RULES/07): the shell is found at run time.
#   YMIR_PLAYWRIGHT_SHELL         the chrome-headless-shell binary (default: found, newest revision)
#   PLAYWRIGHT_BROWSERS_PATH      where Playwright keeps browsers (default ~/.cache/ms-playwright)
#   YMIR_PLAYWRIGHT_MCP_VERSION   the exact server version (default below; never "latest")
#   YMIR_PLAYWRIGHT_VIEWPORT      e.g. 1280x800 (default 1280x800; the tool can resize)
#   YMIR_PLAYWRIGHT_PROFILE       a directory: keep a profile there instead of `--isolated`, so a site
#                                 signed in once stays signed in for the next session (plan 398 F4).
#                                 Off by default. It is the agent's own profile — never the operator's
#                                 browser profile; the door refuses a path inside ~/.config or ~/.mozilla.
#   YMIR_PLAYWRIGHT_HEADED=1      open a visible window (for the one sign-in a person does by hand)
#   YMIR_PLAYWRIGHT_OUTPUT_DIR    the server's output dir, which is also one of its two allowed file roots
#                                 (the other is the workspace). Default: the seat's OWN state dir when the
#                                 harness runs in a seat (TMPDIR under <state>/ymir/seats/<id>/), so a
#                                 screenshot into the seat's scratchpad is allowed (plan 459, fix 4); no
#                                 seat, no flag. Never wider than that one seat: no sibling seat, no $HOME.
#                                 Set, it may only NARROW the root to a dir inside this seat's own state
#                                 dir, checked after every `..` and symlink is resolved; outside a seat,
#                                 or anywhere else, it is refused.
#
# Usage:
#   playwright-mcp-launch.sh            exec the MCP server on stdio (what a harness calls)
#   playwright-mcp-launch.sh --check    one row: shell found or missing, version; exit 0 / 1
#   playwright-mcp-launch.sh --shell    print the resolved shell path (exit 1 if none)
#   playwright-mcp-launch.sh --print-args  the browser flags it would pass (headless, profile), and exit
set -u

VERSION="${YMIR_PLAYWRIGHT_MCP_VERSION:-0.0.86}"
BROWSERS="${PLAYWRIGHT_BROWSERS_PATH:-$HOME/.cache/ms-playwright}"
VIEWPORT="${YMIR_PLAYWRIGHT_VIEWPORT:-1280x800}"
FETCH="npx playwright install chromium-headless-shell"

find_shell() {
  if [ -n "${YMIR_PLAYWRIGHT_SHELL:-}" ]; then
    [ -x "$YMIR_PLAYWRIGHT_SHELL" ] && printf '%s\n' "$YMIR_PLAYWRIGHT_SHELL"
    return
  fi
  # newest revision first: chromium_headless_shell-1254 beats -1248
  local d f
  for d in $(ls -d "$BROWSERS"/chromium_headless_shell-* 2>/dev/null | sort -t- -k2 -n -r); do
    f="$(find "$d" -maxdepth 2 -type f -name chrome-headless-shell -perm -u+x 2>/dev/null | head -1)"
    [ -n "$f" ] && { printf '%s\n' "$f"; return; }
  done
}

SHELL_BIN="$(find_shell)"

case "${1-}" in
  --shell) [ -n "$SHELL_BIN" ] && { printf '%s\n' "$SHELL_BIN"; exit 0; }; exit 1 ;;
  --check)
    if [ -n "$SHELL_BIN" ]; then
      printf 'playwright-door[1]{state,version,shell}:\n  "ready","%s","%s"\n' "$VERSION" "$SHELL_BIN"; exit 0
    fi
    printf 'playwright-door[1]{state,version,shell}:\n  "missing","%s","no chrome-headless-shell under %s — fetch it: %s"\n' "$VERSION" "$BROWSERS" "$FETCH"
    exit 1 ;;
  -h|--help) sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac

if [ -z "$SHELL_BIN" ]; then
  printf '[playwright] REFUSED: no chrome-headless-shell under %s\n[playwright] fetch it with: %s\n' "$BROWSERS" "$FETCH" >&2
  exit 1
fi
command -v npx >/dev/null 2>&1 || { printf '[playwright] REFUSED: npx is not on PATH\n' >&2; exit 1; }

# The profile: in memory by default; a kept profile only when the operator names a directory for it.
PROFILE_ARGS=(--isolated)
if [ -n "${YMIR_PLAYWRIGHT_PROFILE:-}" ]; then
  prof="${YMIR_PLAYWRIGHT_PROFILE/#\~/$HOME}"
  case "$prof" in
    /*) ;;
    *) printf '[playwright] REFUSED: YMIR_PLAYWRIGHT_PROFILE must be an absolute path, not %s\n' "$prof" >&2; exit 1 ;;
  esac
  case "$prof/" in
    "$HOME/.config/"*|"$HOME/.mozilla/"*|"$HOME/snap/"*)
      printf '[playwright] REFUSED: %s is a browser'"'"'s own profile area — give the agent a profile of its own\n' "$prof" >&2; exit 1 ;;
  esac
  mkdir -p "$prof" && chmod 700 "$prof"
  PROFILE_ARGS=(--user-data-dir "$prof")
fi
HEAD_ARGS=(--headless)
[ "${YMIR_PLAYWRIGHT_HEADED:-0}" = 1 ] && HEAD_ARGS=()

# The seat's own state dir as the output dir (plan 459, fix 4). Playwright allows a file only inside its output
# dir or the workspace; the seat's scratchpad (<state>/ymir/seats/<id>/tmp/…) was neither, and 14 of 43 screenshots
# in 30 days were refused. The dir is derived from TMPDIR, which the seat sets to <state>/ymir/seats/<id>/tmp, and
# it is that one seat's dir only (the council, 2026-12-25: widen to each seat's own state dir, nothing more).
seat_output_dir() {
  local seats="${XDG_STATE_HOME:-$HOME/.local/state}/ymir/seats" t="${TMPDIR:-}" id
  case "$t" in "$seats"/*) ;; *) return 0 ;; esac
  id="${t#"$seats"/}"; id="${id%%/*}"
  case "$id" in ''|.|..) return 0 ;; esac
  printf '%s/%s\n' "$seats" "$id"
}
# A path made canonical with every `..` and symlink resolved (the leaf need not exist yet), so a check on it
# cannot be walked out of (the judge's review of PR #1309, item 3: `$HOME/..` and `$HOME/.ssh` passed).
canon() { realpath -m -- "$1" 2>/dev/null || readlink -m -- "$1" 2>/dev/null; }
OUT_ARGS=()
own_dir="$(seat_output_dir)"
if [ -n "$own_dir" ]; then
  seats_root="$(canon "${XDG_STATE_HOME:-$HOME/.local/state}/ymir/seats")"
  own_dir="$(canon "$own_dir")"
  # the seat's dir must still lie one level inside the seats root once its symlinks are resolved
  case "$own_dir" in "$seats_root"/*/*|"$seats_root"/) own_dir="" ;; "$seats_root"/?*) ;; *) own_dir="" ;; esac
fi
out_dir="$own_dir"
if [ -n "${YMIR_PLAYWRIGHT_OUTPUT_DIR:-}" ]; then
  # The override may only narrow the root to a dir inside this seat's own state dir, never widen it: no sibling
  # seat, no $HOME subtree, nothing outside the seat (the boundary of plan 459, fix 4).
  case "$YMIR_PLAYWRIGHT_OUTPUT_DIR" in
    /*) ;;
    *) printf '[playwright] REFUSED: YMIR_PLAYWRIGHT_OUTPUT_DIR must be an absolute path, not %s\n' "$YMIR_PLAYWRIGHT_OUTPUT_DIR" >&2; exit 1 ;;
  esac
  want="$(canon "$YMIR_PLAYWRIGHT_OUTPUT_DIR")"
  if [ -z "$own_dir" ]; then
    printf '[playwright] REFUSED: YMIR_PLAYWRIGHT_OUTPUT_DIR=%s, but this is not a seat (TMPDIR is not under a seat'"'"'s state dir), so no output root may be named\n' "$YMIR_PLAYWRIGHT_OUTPUT_DIR" >&2
    exit 1
  fi
  case "$want" in
    "$own_dir"|"$own_dir"/*) out_dir="$want" ;;
    *) printf '[playwright] REFUSED: %s (resolved %s) lies outside this seat'"'"'s own state dir %s — name a dir inside it\n' \
         "$YMIR_PLAYWRIGHT_OUTPUT_DIR" "$want" "$own_dir" >&2; exit 1 ;;
  esac
fi
if [ -n "$out_dir" ]; then
  mkdir -p "$out_dir" 2>/dev/null || true
  OUT_ARGS=(--output-dir "$out_dir")
fi

if [ "${1-}" = --print-args ]; then
  printf '%s\n' "${HEAD_ARGS[@]}" "${PROFILE_ARGS[@]}" "${OUT_ARGS[@]}"; exit 0
fi

exec npx -y "@playwright/mcp@$VERSION" \
  "${HEAD_ARGS[@]}" "${PROFILE_ARGS[@]}" "${OUT_ARGS[@]}" --browser chromium \
  --executable-path "$SHELL_BIN" \
  --viewport-size "$VIEWPORT"
