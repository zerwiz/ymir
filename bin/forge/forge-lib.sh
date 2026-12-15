#!/usr/bin/env bash
# forge-lib.sh — sourced by every door that opens, reads, judges or merges a pull request: it puts
# bin/forge/road first on PATH, so the door's `gh` calls reach the forge that serves the repository.
#   forge_slug <url>    owner/repo of a remote or pull-request URL on any forge
#   FORGE_PR_URL_RE     a pull request's web URL on any forge (grep -E)
_forge_road="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/road"
# command -v gh: a machine with no gh keeps saying so
case ":${PATH:-}:" in
  ":$_forge_road:"*) ;;
  *) command -v gh >/dev/null 2>&1 && export PATH="$_forge_road:${PATH:-}" ;;
esac
unset _forge_road
FORGE_PR_URL_RE='https?://[^/[:space:]]+/[^/[:space:]]+/[^/[:space:]]+/pulls?/[0-9]+'
forge_slug() {
  printf '%s\n' "${1:-}" | sed -E 's#/pulls?/[0-9]+.*$##; s#/+$##; s#\.git$##; s#^.*[:/]([^/:]+/[^/]+)$#\1#'
}
pr_web_url() {  # <owner/repo> <n> — the pull request's web page on the forge that serves it
  local host
  host="$(python3 "${BASH_SOURCE[0]%/*}/forge_road.py" which -R "$1" 2>/dev/null)" \
    && { printf 'https://%s/%s/pulls/%s\n' "$host" "$1" "$2"; return; }
  printf 'https://github.com/%s/pull/%s\n' "$1" "$2"
}
