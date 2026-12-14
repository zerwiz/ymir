#!/usr/bin/env bash
# test_no_door_prints_a_value.sh — P-0105: the secrets door printed a token into an agent's
# transcript. A FAKE value is planted in a throwaway home, every door is called the way an
# agent would call it (a pipe, a tty, a trace), and the value must appear in no output. It
# must still arrive where it belongs: a 0600 file, a child's environment, a variable.
#
# Usage: bash bin/vault/tests/test_no_door_prints_a_value.sh
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VAULT="$(cd "$HERE/.." && pwd)"
ROOT="$(cd "$VAULT/../.." && pwd)"
DOOR="$VAULT/hodd.sh"; SET="$VAULT/hodd-set.sh"; PARSER="$VAULT/envfile.py"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/seat" YMIR_HOME="$T/home"
unset YMIR_HOARD FAKE_TOKEN 2>/dev/null
mkdir -p "$HOME" "$YMIR_HOME/hodd/secrets" "$YMIR_HOME/hodd/tenants/acme"
FAKE="planted-fake-$$-not-a-secret"
printf 'FAKE_TOKEN=%s\nOTHER=plain\n' "$FAKE" > "$YMIR_HOME/hodd/secrets/platform.env"
printf 'FAKE_TOKEN=%s\n' "$FAKE" > "$YMIR_HOME/hodd/tenants/acme/.env"
ENVF="$YMIR_HOME/hodd/secrets/platform.env"

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }   # never prints the output it judged

quiet() {  # <label> <command…> — the value is in neither stream
  local label=$1 out; shift
  out="$("$@" 2>&1 < /dev/null)"
  case "$out" in *"$FAKE"*) bad "$label PRINTED the value" ;; *) ok "$label prints no value" ;; esac
}

echo "test_no_door_prints_a_value"
quiet "hodd.sh emit"                 bash "$DOOR" emit secrets/platform.env
quiet "hodd.sh get"                  bash "$DOOR" get secrets/platform.env FAKE_TOKEN
quiet "hodd.sh load"                 bash "$DOOR" load secrets/platform.env
quiet "hodd.sh tenant"               bash "$DOOR" tenant acme
quiet "hodd.sh names"                bash "$DOOR" names secrets/platform.env
quiet "hodd.sh run (the door itself)" bash "$DOOR" run secrets/platform.env -- true
quiet "bash -x hodd.sh get"          bash -x "$DOOR" get secrets/platform.env FAKE_TOKEN
quiet "hodd-set.sh --get"            bash "$SET" --get FAKE_TOKEN
quiet "hodd-set.sh --list"           bash "$SET" --list
quiet "envfile.py emit"              python3 "$PARSER" emit "$ENVF"
quiet "envfile.py get"               python3 "$PARSER" get "$ENVF" FAKE_TOKEN
quiet "envfile.py set (no --out)"    python3 "$PARSER" set "$ENVF" NEW --value x
quiet "envfile.py del (no --out)"    python3 "$PARSER" del "$ENVF" OTHER

# The named file cannot be the output in disguise.
ln -s /dev/stdout "$T/link"
for place in - /dev/stdout /dev/stderr /dev/fd/1 /proc/self/fd/1 /dev/tty "$T/link"; do
  label="${place#"$T"/}"
  quiet "emit --out $label"          bash "$DOOR" emit secrets/platform.env --out "$place"
  quiet "get --out $label"           bash "$DOOR" get secrets/platform.env FAKE_TOKEN --out "$place"
  quiet "hodd-set --get --out $label" bash "$SET" --get FAKE_TOKEN --out "$place"
done
: > "$T/capture"
bash "$DOOR" get secrets/platform.env FAKE_TOKEN --out "$T/capture" > "$T/capture" 2>&1
grep -qF "$FAKE" "$T/capture" && bad "--out took the command's own redirected output" || ok "--out refuses the command's own output"

if command -v script >/dev/null 2>&1; then
  for verb in "emit secrets/platform.env" "get secrets/platform.env FAKE_TOKEN"; do
    quiet "a tty: hodd.sh ${verb%% *}" script -qec "bash '$DOOR' $verb" /dev/null
  done
fi

# And the value still arrives where it belongs.
bash "$DOOR" get secrets/platform.env FAKE_TOKEN --out "$T/one" >/dev/null 2>&1
[ "$(cat "$T/one" 2>/dev/null)" = "$FAKE" ] && ok "get --out writes the value" || bad "get --out did not write"
[ "$(stat -c %a "$T/one" 2>/dev/null || stat -f %Lp "$T/one")" = 600 ] && ok "the file is mode 600" || bad "the file is not 600"
: > "$T/loose"; chmod 644 "$T/loose"
bash "$DOOR" emit secrets/platform.env --out "$T/loose" --only FAKE_TOKEN >/dev/null 2>&1
[ "$(stat -c %a "$T/loose" 2>/dev/null || stat -f %Lp "$T/loose")" = 600 ] && ok "a looser file is tightened to 600" || bad "a looser file stayed loose"
grep -q "^export FAKE_TOKEN=" "$T/loose" && ! grep -q OTHER "$T/loose" && ok "emit --only writes that entry alone" || bad "emit --only"
bash "$DOOR" run secrets/platform.env -- bash -c '[ "$FAKE_TOKEN" = "$0" ]' "$FAKE" >/dev/null 2>&1 \
  && ok "run puts the value in the child's environment" || bad "run did not reach the child"
bash "$DOOR" run secrets/platform.env --only OTHER -- bash -c '[ -z "${FAKE_TOKEN:-}" ] && [ "$OTHER" = plain ]' >/dev/null 2>&1 \
  && ok "run --only hands on the named entry alone" || bad "run --only"

out="$(bash -c '. "$1/hodd-lib.sh"; set -x; hodd_read v FAKE_TOKEN; hodd_text t; hodd_load secrets/platform.env FAKE_TOKEN
  set +x; [ "$v" = "$2" ] && [ "$FAKE_TOKEN" = "$2" ] && case "$t" in *"$2"*) echo ARRIVED ;; esac' _ "$VAULT" "$FAKE" 2>&1)"
case "$out" in *ARRIVED*) ok "hodd-lib.sh fills variables" ;; *) bad "hodd-lib.sh did not fill the variables" ;; esac
# the trace of the test's own comparisons is off; only the lib ran under set -x
case "$out" in *"$FAKE"*) bad "hodd-lib.sh wrote the value into a trace" ;; *) ok "hodd-lib.sh keeps a trace clean" ;; esac
bash -c 'set -euo pipefail; . "$1/hodd-lib.sh"
  hodd_load secrets/platform.env {FAKE,NONE}_TOKEN; [ "$FAKE_TOKEN" = "$2" ] && [ -z "${OTHER:-}" ]
  if hodd_read x NOPE 2>/dev/null; then exit 1; fi; [ -z "$x" ]' _ "$VAULT" "$FAKE" >/dev/null 2>&1 \
  && ok "hodd-lib.sh holds under set -e; a missing key is empty and returns 1" || bad "hodd-lib.sh under set -e"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import hodd_read
sys.exit(0 if hodd_read.read_key("FAKE_TOKEN") == sys.argv[2] else 1)' "$VAULT" "$FAKE" \
  && ok "hodd_read.py reads the value" || bad "hodd_read.py did not read"

# A caller that wraps the door (door_ward.py) reads through it too.
out="$(YMIR_HOARD="$YMIR_HOME/hodd" python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import door_ward
r = door_ward.vault("get", "secrets/platform.env", "FAKE_TOKEN")
print("ARRIVED" if r.stdout.strip() == sys.argv[2] else "MISSING")' "$ROOT/bin/ward" "$FAKE" 2>&1)"
[ "$out" = ARRIVED ] && ok "door_ward.py reads the value without a printing door" || bad "door_ward.py did not read"

# The voice head names its key in the vault; it must still arrive (it read '' once).
python3 -c 'import importlib.util, sys
s = importlib.util.spec_from_file_location("rodd_head", sys.argv[1]); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)
sys.exit(0 if m._vault_key("FAKE_TOKEN") == sys.argv[2] else 1)' "$ROOT/bin/voice/rodd-head.py" "$FAKE" >/dev/null 2>&1 \
  && ok "rodd-head.py reads its vault-named key" || bad "rodd-head.py did not read its key"

# No caller may go back to reading a value off the door's stdout, however it names the door.
# First the scan itself: planted callers, each naming the door another way.
P="$T/planted"; mkdir -p "$P"; git -C "$P" init -q
printf 'door = root / "bin" / "vault" / "hodd.sh"\nrun(["bash", str(door), "get", ref, key])\n' > "$P/a.py"
printf 'for door in (root / "hodd.sh",):\n    run(["bash", str(door),\n         "emit", ref])\n' > "$P/b.py"
printf 'HODD="$ROOT/bin/vault/hodd.sh"\nv="$(bash "$HODD" get "$f" KEY)"\n' > "$P/c.sh"
printf 'v="$(bash "$vault" emit secrets/platform.env)"  # hodd\n' > "$P/d.sh"
printf 'v="$(bash "$ROOT/bin/vault/hodd.sh" emit "$ref")"\n' > "$P/e.sh"
printf 'run(["bash", str(root / "hodd.sh"), "emit", f])\n' > "$P/f.py"
printf 'HODD="$ROOT/bin/vault/hodd.sh"\nbash "$HODD" emit "$f" --out "$t"\nsay("hodd-set.sh --get is empty")\n' > "$P/clean.sh"
git -C "$P" add -A
found="$(python3 "$HERE/door_callers.py" "$P" | cut -d: -f1 | tr '\n' ' ')"
[ "$found" = "a.py b.py c.sh d.sh e.sh f.py " ] && ok "the scan sees a door named any way" || bad "the scan saw only: $found"

hits="$(python3 "$HERE/door_callers.py" "$ROOT")" || hits="the scan did not run"
[ -z "$hits" ] && ok "no caller reads the door's stdout" || { bad "callers still read the door's stdout:"; printf '%s\n' "$hits" | cut -c1-140; }

printf 'result: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
