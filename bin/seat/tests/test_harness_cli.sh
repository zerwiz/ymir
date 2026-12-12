#!/usr/bin/env bash
# test_harness_cli.sh — bin/seat/harness-cli.sh against scratch descriptors and stand-in harness binaries:
# versions are read, the road is read from where the binary lives, an update runs that road's command, and
# an unknown harness is refused. No real harness is touched.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CLI="$ROOT/bin/seat/harness-cli.sh"
PASS=0; FAIL=0
ok(){ PASS=$((PASS+1)); printf 'ok   %s\n' "$1"; }
bad(){ FAIL=$((FAIL+1)); printf 'FAIL %s — %s\n' "$1" "${2-}"; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME" "$TMP/bin" "$TMP/desc"
export YMIR_HARNESS_DESCRIPTORS="$TMP/desc"
# a harness with its own updater: the version lives in a file the updater bumps
printf '1.0.0' > "$TMP/fakeh.version"
cat > "$TMP/bin/fakeh" <<SH
#!/usr/bin/env bash
case "\$1" in
  --version) printf 'fakeh %s\n' "\$(cat '$TMP/fakeh.version')" ;;
  update) printf '1.1.0' > '$TMP/fakeh.version'; echo "updated" ; echo "\$PWD" > '$TMP/fakeh.cwd' ;;
esac
SH
chmod +x "$TMP/bin/fakeh"
cat > "$TMP/desc/fakeh.yaml" <<'Y'
name: fakeh
binary: fakeh
cli:
  label: "Fake Harness"
  version: "fakeh --version"
  self_update: "fakeh update"
Y
cat > "$TMP/desc/nocli.yaml" <<'Y'
name: nocli
binary: nocli
Y
cat > "$TMP/desc/gone.yaml" <<'Y'
name: gone
binary: gone-harness-not-installed
cli:
  label: "Gone"
  version: "gone --version"
  self_update: "gone update"
Y
export PATH="$TMP/bin:$PATH"

out="$(bash "$CLI" versions --json)"
python3 - "$out" <<'PY' && ok "versions --json names each harness with a cli: block, its road and version" || bad "versions --json" "$out"
import json, sys
d = json.loads(sys.argv[1])
h = {x["name"]: x for x in d["harnesses"]}
assert set(h) == {"fakeh", "gone"}, h.keys()
assert h["fakeh"]["road"] == "self" and h["fakeh"]["version"] == "1.0.0" and h["fakeh"]["update"] == "fakeh update"
assert h["gone"]["road"] == "absent" and h["gone"]["version"] == ""
PY

if bash "$CLI" update fakeh >/dev/null 2>&1 && [ "$(cat "$TMP/fakeh.version")" = 1.1.0 ]; then
  ok "update runs the harness's own updater"
else
  bad "update fakeh did not run its updater"
fi
[ "$(cat "$TMP/fakeh.cwd" 2>/dev/null)" = "$HOME" ] && ok "the update runs from HOME, never from a checkout" || bad "update ran from $(cat "$TMP/fakeh.cwd" 2>/dev/null)"
got="$(bash "$CLI" versions)"; printf "%s\n" "$got" | grep -q '"fakeh","self","1.1.0"' && ok "the new version reads back" || bad "the new version did not read back" "$got"
bash "$CLI" update gone >/dev/null 2>&1 && bad "an absent harness was 'updated'" || ok "an absent harness is refused (its install is the operator's)"
bash "$CLI" update nocli >/dev/null 2>&1 && bad "a harness with no cli: block was 'updated'" || ok "a harness with no cli: block is refused"
bash "$CLI" bogus >/dev/null 2>&1; [ $? = 2 ] && ok "an unknown verb is a usage error" || bad "an unknown verb did not exit 2"

# the real descriptors: every one of the five named harnesses carries a cli: block
for h in pi claude codex opencode hermes; do
  python3 -c "import yaml,sys; c=yaml.safe_load(open('$ROOT/.agents/harnesses/$h.yaml')).get('cli') or {}; sys.exit(0 if c.get('version') and c.get('self_update') else 1)" \
    && ok "$h's descriptor says how its version is read and how it updates itself" || bad "$h's descriptor has no cli: block"
done
printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"; [ "$FAIL" -eq 0 ]
