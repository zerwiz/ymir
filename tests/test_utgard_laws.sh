#!/usr/bin/env bash
# test_utgard_laws.sh — plan 402: the laws a box keeps that need no real engine to prove.
#
# A stub engine stands in for docker: it records what it was asked and answers from files, so the three new probe
# laws, the refusal of a microVM with no kernel wall, and the guard against destroying unpulled commits run anywhere.
#
#   bash tests/test_utgard_laws.sh
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BOX="$ROOT/bin/forge/utgard-box.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/utgard-laws.XXXXXX")"; trap 'rm -rf "$TMP"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   : %s\n' "$*"; }
bad() { fail=$((fail+1)); printf 'FAIL : %s\n' "$*"; }
has()  { case "$2" in *"$1"*) ok "$3" ;; *) bad "$3 (got: $(printf '%s' "$2" | tr '\n' ' ' | cut -c1-240))" ;; esac; }
hasnt() { case "$2" in *"$1"*) bad "$3 (got: $(printf '%s' "$2" | tr '\n' ' ' | cut -c1-240))" ;; *) ok "$3" ;; esac; }

# --- the stub engine ----------------------------------------------------------
cat > "$TMP/engine" <<'STUB'
#!/usr/bin/env bash
S="$STUB_DIR"
printf '%s\n' "$*" >> "$S/calls"
get() { cat "$S/$1" 2>/dev/null; }
case "$1" in
  info)
    case "$*" in *Runtimes*) get runtimes ;; esac; exit 0 ;;
  image|network|volume) exit 0 ;;
  container) [ -e "$S/exists" ]; exit $? ;;
  inspect)
    case "$*" in
      *ymir.utgard.repo*) get label_repo ;;
      *State.Running*) get running ;;
      *Mounts*) get mounts ;;
      *ExtraHosts*) get extrahosts ;;
      *Labels*) echo "-" ;;
      *) [ -e "$S/exists" ] || exit 1 ;;
    esac; exit 0 ;;
  exec)
    case "$*" in
      *utgard-leaks*) get leaks ;;
      *utgard-commits*) [ -e "$S/exec_fails" ] && exit 1; get commits ;;
      *'$HOME/Documents'*) echo 0 ;;
      *'id -un'*) echo agent ;;
      *'printf "%s" "$HOME"'*) echo /home/agent ;;
      *'http_code}" "$OPENAI_BASE_URL'*) echo 200 ;;
      *'http_code}" https://example.com'*) case "$*" in *'|| echo 000'*) echo 000000 ;; *) echo 000 ;; esac ;;  # curl prints 000 AND fails
      *'$OPENAI_API_KEY'*) echo door ;;
    esac; exit 0 ;;
  cp) case "$2" in *":/box/work/.git/HEAD") [ -e "$S/has_git" ] && exit 0 || exit 1 ;; *) exit 0 ;; esac ;;
  run) [ -e "$S/no_run" ] && exit 1; : > "$S/exists"; exit 0 ;;
  *) exit 0 ;;
esac
STUB
chmod +x "$TMP/engine"
export STUB_DIR="$TMP/s" YMIR_CONTAINER_ENGINE="$TMP/engine" UTGARD_BOX_KEY=testkey-not-a-real-secret
export UTGARD_KVM_DEV="$TMP/kvm"
export YMIR_UTGARD_BOX_MODEL=stub-model   # the probe names no model, and a bare checkout has no model list
reset() { rm -rf "$STUB_DIR"; mkdir -p "$STUB_DIR"; echo ok > "$STUB_DIR/leaks"; echo true > "$STUB_DIR/running"
          echo 'volume:x ' > "$STUB_DIR/mounts"; : > "$TMP/kvm"; }
calls() { cat "$STUB_DIR/calls" 2>/dev/null; }

# --- the probe proves the three new laws, and fails out loud -------------------
reset; out="$("$BOX" probe 2>&1)"; rc=$?
has '"no ssh agent"' "$out" "the probe states the no-SSH-agent law"
has '"no engine socket"' "$out" "the probe states the no-engine-socket law"
has '"no host mcp"' "$out" "the probe states the no-host-MCP law"
hasnt 'FAIL' "$out" "a clean box passes every law"
[ "$rc" = 0 ] && ok "a clean probe exits 0" || bad "a clean probe exits 0 (got $rc)"

reset; printf 'ssh-agent\nengine-socket\n' > "$STUB_DIR/leaks"; out="$("$BOX" probe 2>&1)"; rc=$?
has '"no ssh agent","SSH_AUTH_SOCK or an agent socket is inside","FAIL"' "$out" "an SSH agent in the box fails the law"
has '"no engine socket","an engine socket is inside","FAIL"' "$out" "an engine socket in the box fails the law"
[ "$rc" != 0 ] && ok "a broken law makes the probe exit non-zero" || bad "a broken law makes the probe exit non-zero"

reset; echo 'volume:x bind:/srv/tools ' > "$STUB_DIR/mounts"; out="$("$BOX" probe 2>&1)"
has '"no host mcp","a host path or the host gateway is inside: bind:/srv/tools","FAIL"' "$out" "a host path bound into the box fails the law"

reset; : > "$STUB_DIR/leaks"; out="$("$BOX" probe 2>&1)"
has '"no ssh agent","the box did not answer","FAIL"' "$out" "no answer is never a pass"

# --- microVM: asked for by name, never silently a container --------------------
reset; rm "$TMP/kvm"; echo 'runc kata-runtime' > "$STUB_DIR/runtimes"
out="$("$BOX" new m1 --isolation microvm --seal none --model m --no-harness 2>&1)"; rc=$?
[ "$rc" = 3 ] && ok "microvm with no KVM is refused (exit 3)" || bad "microvm with no KVM is refused (rc $rc)"
has 'KVM' "$out" "and the refusal names KVM"
hasnt 'run -d' "$(calls)" "and nothing was started"

reset; echo 'runc' > "$STUB_DIR/runtimes"
out="$("$BOX" new m1 --isolation microvm --seal none --model m --no-harness 2>&1)"; rc=$?
[ "$rc" = 3 ] && ok "microvm with no microVM runtime is refused" || bad "microvm with no microVM runtime is refused (rc $rc)"
has 'kata' "$out" "and the refusal names the missing runtime"

# no KVM (a rented host, plan 462 P2): gVisor is the stronger wall it can give, and it is named so
reset; rm "$TMP/kvm"; echo 'runc runsc kata-runtime' > "$STUB_DIR/runtimes"
out="$("$BOX" new g1 --isolation microvm --seal none --model m --no-harness 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "no KVM but runsc registered: the box starts" || bad "no KVM but runsc registered: the box starts (rc $rc)"
has '--runtime runsc' "$(calls)" "and the runtime is gVisor, never kata"
has 'ymir.utgard.isolation=gvisor' "$(calls)" "and the box records gvisor, not microvm"
has 'gVisor' "$out" "and the door says the wall is gVisor"
reset; rm "$TMP/kvm"; echo 'runc runsc kata-runtime' > "$STUB_DIR/runtimes"
out="$(UTGARD_MICROVM_RUNTIME=kata-runtime "$BOX" new k1 --isolation microvm --seal none --model m --no-harness 2>&1)"; rc=$?
[ "$rc" = 3 ] && ok "no KVM: kata asked by name is refused" || bad "no KVM: kata asked by name is refused (rc $rc)"

reset; echo 'runc runsc kata-runtime' > "$STUB_DIR/runtimes"
"$BOX" new m1 --isolation microvm --seal none --model m --no-harness >/dev/null 2>&1
has '--runtime kata-runtime' "$(calls)" "kata is chosen when registered"
has 'ymir.utgard.isolation=microvm' "$(calls)" "and the box records its isolation"

reset
"$BOX" new c1 --seal none --model m --no-harness >/dev/null 2>&1
hasnt '--runtime' "$(calls)" "a container box names no runtime (the default is unchanged)"
has 'ymir.utgard.isolation=container' "$(calls)" "and records that it is a container"
out="$("$BOX" new c2 --isolation vm --model m 2>&1)"; has 'container or microvm' "$out" "an unknown isolation is refused"

# --- rm never destroys commits nobody has pulled home --------------------------
git init -q "$TMP/src"; git -C "$TMP/src" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m seed
seed="$(git -C "$TMP/src" rev-parse HEAD)"; new=1111111111111111111111111111111111111111
box_with() { reset; : > "$STUB_DIR/exists"; : > "$STUB_DIR/has_git"; echo "$TMP/src" > "$STUB_DIR/label_repo"; printf '%s\n' "$@" > "$STUB_DIR/commits"; }

box_with "$seed" "$new"; out="$("$BOX" rm b1 2>&1)"; rc=$?
[ "$rc" = 3 ] && ok "rm refuses a box holding a commit the host does not have" || bad "rm refuses unpulled work (rc $rc: $out)"
has "$new" "$out" "and names the commit"
has '--discard' "$out" "and names the road to destroy it anyway"
hasnt 'rm -f utgard-b1' "$(calls)" "and nothing was removed"

box_with "$seed"; "$BOX" rm b1 >/dev/null 2>&1; has 'rm -f utgard-b1' "$(calls)" "a box with nothing new is removed"
box_with "$new"; "$BOX" rm b1 --discard >/dev/null 2>&1; has 'rm -f utgard-b1' "$(calls)" "--discard removes it on his word"
box_with "$new"; "$BOX" rm b1 --keep-volume >/dev/null 2>&1; has 'rm -f utgard-b1' "$(calls)" "--keep-volume keeps the commits, so it is allowed"
box_with "$new"; : > "$STUB_DIR/exec_fails"; "$BOX" rm b1 >/dev/null 2>&1; rc=$?
[ "$rc" = 3 ] && ok "a box whose commits cannot be read is not removed" || bad "unreadable commits refuse (rc $rc)"
box_with "$new"; echo false > "$STUB_DIR/running"; "$BOX" rm b1 >/dev/null 2>&1; rc=$?
[ "$rc" = 3 ] && ok "a stopped box holding a repository is not removed unread" || bad "stopped box refuses (rc $rc)"
reset; : > "$STUB_DIR/exists"; echo false > "$STUB_DIR/running"; "$BOX" rm b1 >/dev/null 2>&1
has 'rm -f utgard-b1' "$(calls)" "a stopped box with no repository is removed"

printf 'utgard-laws-tests: %s pass, %s fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
