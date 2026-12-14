# shellcheck shell=bash
# utgard-lib.sh — what `utgard run` and `utgard box` both ask: which isolation a caller named, and which runtime
# gives it (plan 402 phase 1). Sourced, never run.
# card:
#   id: utgard-lib
#   does: resolve --isolation microvm to a registered kernel-walled runtime, or refuse and name why
#   when: a box or a sealed run asks for a separate kernel
#   run: . bin/forge/utgard-lib.sh
#   effect: read
#   test: tests/test_utgard_laws.sh
# end card

# <engine> → prints the runtime to pass as --runtime; 3 and the cause on stderr when this machine cannot give one.
# A missing wall is never silently a container (RULES/25: detected, not assumed).
utgard_microvm_runtime() {
  local engine="$1" kvm="${UTGARD_KVM_DEV:-/dev/kvm}" have r want="${UTGARD_MICROVM_RUNTIME:-}"
  [ -e "$kvm" ] || { printf 'refused: --isolation microvm needs KVM, and %s is not there on this machine\n' "$kvm" >&2; return 3; }
  have="$("$engine" info --format '{{range $k,$v := .Runtimes}}{{$k}} {{end}}' 2>/dev/null)"
  if [ -n "$want" ]; then
    case " $have " in *" $want "*) printf '%s' "$want"; return 0 ;; esac
    printf 'refused: the runtime %s is not registered with %s (registered: %s)\n' "$want" "$engine" "${have:-none}" >&2
    return 3
  fi
  for r in $have; do case "$r" in kata*|io.containerd.kata*) printf '%s' "$r"; return 0 ;; esac; done
  for r in $have; do case "$r" in runsc*) printf '%s' "$r"; return 0 ;; esac; done
  printf 'refused: no microVM runtime (kata or gVisor runsc) is registered with %s (registered: %s)\n' "$engine" "${have:-none}" >&2
  return 3
}
