#!/usr/bin/env bash
# ssh-scope.sh — ssh sessions and ssh-forced commands run under the build-nice ceiling (plan 448, P-0185).
#
# Work started over ssh from another fleet machine used to stand in the plain sshd session
# slice, at full priority, outside the governor and build-nice. On a seat that declares it
# ($YMIR_HOME/config/machines/<host>/ssh-ceiling, or YMIR_SSH_CEILING=1), this door:
#
#   ssh-scope.sh install [--rc FILE]   seat this door in ~/.ssh/rc (owned by the user, no sudo)
#   ssh-scope.sh session               adopt the sshd session (its parent) under the ceiling
#   ssh-scope.sh exec -- <command...>  run a command under the ceiling (a ForceCommand/wrapper)
#
# `session` runs from ~/.ssh/rc before sshd starts the login shell or the remote command, so
# both an interactive session and `ssh host 'command'` inherit the cgroup and nice level.
# It writes nothing to stdout (scp and git-over-ssh read that stream) and never fails a login.
#
# card:
#   id: ssh-scope
#   does: put ssh sessions and ssh-forced commands under the build-nice ceiling on a seat that declares it
#   when: work over ssh bypasses the governor; ssh session priority; remote nice
#   run: bin/seat/ssh-scope.sh install
#   effect: write
#   test: bin/seat/tests/test_ssh_scope.sh
# end card
#
# Env: YMIR_SSH_CEILING=1 declares it for one check/tests · YMIR_HOME · YMIR_SSH_RC (rc path)
# Exit: 0 ok · 1 refused or install failed · 2 usage.
set -u
SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="1.0.0"

usage() { sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

declared() {
  [ "${YMIR_SSH_CEILING:-0}" = 1 ] && return 0
  local home host
  if [ -n "${YMIR_HOME:-}" ]; then
    home="$YMIR_HOME"
  else
    . "$SCRIPT_DIR/../vault/hoard-lib.sh" 2>/dev/null || return 1
    ymir_home_root home 2>/dev/null || return 1
  fi
  host="$(hostname -s 2>/dev/null || hostname)"
  [ -f "$home/config/machines/$host/ssh-ceiling" ]
}

rc_block() {
  cat <<'RC'
# >>> ymir ssh scope >>>
if [ -n "${SSH_CONNECTION:-}" ]; then
  _ymir_ssh_scope="$HOME/ymir-runtime/bin/seat/ssh-scope.sh"
  [ -x "$_ymir_ssh_scope" ] || _ymir_ssh_scope="$HOME/ymir/bin/seat/ssh-scope.sh"
  [ -x "$_ymir_ssh_scope" ] && "$_ymir_ssh_scope" session >/dev/null 2>&1 || true
  unset _ymir_ssh_scope
fi
# <<< ymir ssh scope <<<
RC
}

install_rc() {
  local rc="$1" tmp existing
  mkdir -p "$(dirname "$rc")" || return 1
  tmp="$(mktemp)" || return 1
  if [ -f "$rc" ]; then
    cp "$rc" "$rc.bak-ymir-ssh-scope" 2>/dev/null || true
    awk '/^# >>> ymir ssh scope >>>$/{skip=1; next} /^# <<< ymir ssh scope <<<$/{skip=0; next} !skip{print}' "$rc" > "$tmp"
  else
    : > "$tmp"
  fi
  # drop a trailing blank left by a replaced block, then append the one block
  while [ -s "$tmp" ] && [ -z "$(tail -n1 "$tmp")" ]; do
    sed '$d' "$tmp" > "$tmp.head" && mv -f "$tmp.head" "$tmp"
  done
  rc_block >> "$tmp"
  mv -f "$tmp" "$rc" || return 1
  chmod 600 "$rc" 2>/dev/null || true
}

session() {
  declared || return 0
  local parent="${PPID:-}" name
  [ -n "$parent" ] && [ -d "/proc/$parent" ] || return 0
  if [ -r "/proc/$parent/cgroup" ] && grep -q 'ymir-ssh-' "/proc/$parent/cgroup" 2>/dev/null; then
    return 0
  fi
  [ -x "$SCRIPT_DIR/agent-scope.sh" ] || return 0
  name="ymir-ssh-$$"
  "$SCRIPT_DIR/agent-scope.sh" adopt --ceiling --name "$name" "$parent" >/dev/null 2>&1 || true
  return 0
}

a="${1:-}"
case "$a" in
  -h|--help|"") usage $([ -n "$a" ] && echo 0 || echo 2) ;;
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  install)
    shift; rc="${YMIR_SSH_RC:-$HOME/.ssh/rc}"
    while [ $# -gt 0 ]; do
      case "$1" in
        --rc) rc="${2:-}"; shift 2 ;;
        *) printf 'error: unknown option %s\n' "$1" >&2; exit 2 ;;
      esac
    done
    install_rc "$rc" || { printf 'ssh-scope: could not write %s\n' "$rc" >&2; exit 1; }
    printf 'ssh-scope[1]{action,rc}:\n  "installed","%s"\n' "$rc"
    ;;
  session) session; exit 0 ;;
  exec)
    shift
    [ "${1:-}" = "--" ] && shift
    [ $# -gt 0 ] || { printf 'error: exec needs -- <command...>\n' >&2; exit 2; }
    exec "$SCRIPT_DIR/agent-scope.sh" --ceiling --name "ymir-ssh-exec-$$" -- "$@"
    ;;
  *) printf 'error: unknown verb %s (install | session | exec)\n' "$a" >&2; exit 2 ;;
esac
