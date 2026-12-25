#!/usr/bin/env bash
# test_apps_preflight.sh — apps.sh preflight names its first refusal and install refuses to
# call a failing app installed. Fenced: temp registry, apps home, knob, AppArmor dir, bwrap
# and Electron stand-ins; no real app is touched and no window is opened.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { printf 'ok   %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL %s\n' "$1"; fail=$((fail+1)); }

mkdir -p "$T/apparmor.d" "$T/pin/releases" "$T/apps/toy/releases/abc" "$T/config"
echo 1 > "$T/knob"
cat > "$T/registry.yaml" <<'EOF'
- id: toy
  name: Toy
  repo: apps/toy
  git: { host: example.invalid, owner: x, repo: toy, remote: origin, default_branch: main, auth: gh }
  home: toy
  kind: electron
  contract: 1

- id: secretive
  name: Secretive
  repo: apps/secretive
  git: { host: example.invalid, owner: x, repo: secretive, remote: origin, default_branch: main, auth: gh }
  home: secretive
  kind: service
  contract: 1
EOF
cat > "$T/bwrap" <<'EOF'
#!/usr/bin/env bash
[ -f "$FAKE_BWRAP_FAIL" ] && { echo "bwrap: setting up uid map: Permission denied" >&2; exit 1; }
exit 0
EOF
chmod +x "$T/bwrap"
EB="$T/apps/toy/releases/abc/node_modules/electron/dist/electron"
mkdir -p "$(dirname "$EB")"
cat > "$EB" <<'EOF'
#!/usr/bin/env bash
case "$HOME" in */ymir-preflight-*) ;; *) echo "not a throwaway profile: HOME=$HOME" >&2; exit 9 ;; esac
[ "${YMIR_APP_PREFLIGHT:-}" = 1 ] || { echo "preflight env missing" >&2; exit 9; }
case "$FAKE_ELECTRON" in
  ok) echo v43.8.9; exit 0 ;;
  gpu) echo "GPU process isn't usable. Goodbye." >&2; exit 1 ;;
  userns) echo "Failed to create a user namespace" >&2; exit 1 ;;
  *) exit 0 ;;
esac
EOF
chmod +x "$EB"
ln -s releases/abc "$T/apps/toy/current"
SVC="$T/apps/secretive/releases/abc"; mkdir -p "$SVC"
cat > "$SVC/install.sh" <<'EOF'
#!/usr/bin/env bash
[ "${1-}" = --check ] || exit 0
[ -f "$YMIR_APP_CONFIG_DIR/.env" ] && grep -Eq '^DNA_CLIENT_TOKEN=.{8,}' "$YMIR_APP_CONFIG_DIR/.env" \
  || { echo "error: DNA_CLIENT_TOKEN is not set in $YMIR_APP_CONFIG_DIR/.env — run ./install.sh" >&2; exit 1; }
printf 'secretive: ready\n'
EOF
chmod +x "$SVC/install.sh"
ln -s releases/abc "$T/apps/secretive/current"

export YMIR_APPS_HOME="$T/apps"
export YMIR_APP_REGISTRY="$T/registry.yaml"
export YMIR_USERNS_KNOB="$T/knob"
export YMIR_APPARMOR_DIR="$T/apparmor.d"
export YMIR_RUNTIME_DIR="$T/pin/current"
export YMIR_BWRAP_BIN="$T/bwrap"
export XDG_CONFIG_HOME="$T/config"
export XDG_DATA_HOME="$T/data"
export XDG_STATE_HOME="$T/state"
export YMIR_DESK_ROLE=dev
export YMIR_DESK_DOOR="$T/no-desk"
export YMIR_UNIT_RENDER_DOOR="$T/no-render"
export FAKE_BWRAP_FAIL="$T/bwrap-fail"

preflight() {
  python3 "$ROOT/bin/apps/apps.py" preflight toy --json 2>/dev/null | python3 -c '
import json,sys
r=json.load(sys.stdin)[0]
print(r.get("state","") + "|" + r.get("refusal","") + "|" + r.get("detail",""))'
}
want() { # <label> <expected prefix> <actual>
  case "$3" in "$2"*) ok "$1";; *) bad "$1: got $3, wanted $2*";; esac
}

# 1. runtime download: the Electron binary is absent
mv "$EB" "$EB.off"
out="$(preflight)"; want "missing Electron binary is refused as runtime download" "refused|runtime download|" "$out"
mv "$EB.off" "$EB"

# 2. fake blocked userns: profile absent -> AppArmor refusal with the one-time command
out="$(preflight)"; want "blocked userns without the profile is refused as AppArmor" "refused|AppArmor|" "$out"
printf '%s' "$out" | grep -q "sudo cp .*apparmor-ymir-apps .*apparmor_parser -r" \
  && ok "the AppArmor refusal names the one-time sudo command" || bad "the AppArmor refusal did not name the command: $out"

# 2b. a headless seat (no desk/window) is not asked for the window's userns profile
touch "$FAKE_BWRAP_FAIL"
out="$(export YMIR_DESK_ROLE=heart FAKE_ELECTRON=ok; preflight)"
want "a headless seat skips the window AppArmor/userns profile" "ok||" "$out"
out="$(export YMIR_DESK_ROLE=heart; python3 "$ROOT/bin/apps/apps.py" apparmor --check --json 2>/dev/null | python3 -c 'import json,sys; r=json.load(sys.stdin)[0]; print(r["state"]+"|"+r["refusal"])')"
want "a headless seat reads the AppArmor profile as a clean skip" "skip|" "$out"
rm -f "$FAKE_BWRAP_FAIL"

# 3. seat the rendered profile covering apps, pin and bwrap -> ok
python3 "$ROOT/bin/apps/apps.py" apparmor >/dev/null 2>&1
cp "$T/config/ymir/apparmor-ymir-apps" "$T/apparmor.d/ymir-apps"
out="$(FAKE_ELECTRON=ok preflight)"; want "a complete profile and a live probe pass" "ok||" "$out"

# 3b. an app that starts through the house Electron (no bundled node_modules/electron) passes:
#     the pin's own runtime at YMIR_RUNTIME_DIR/node_modules/electron, covered by the profile's pin link
HOUSE="$T/pin/current"
mkdir -p "$HOUSE/node_modules/electron/dist"
cp "$EB" "$HOUSE/node_modules/electron/dist/electron"
chmod +x "$HOUSE/node_modules/electron/dist/electron"
mv "$EB" "$EB.off"
out="$(export YMIR_RUNTIME_DIR="$HOUSE" FAKE_ELECTRON=ok; preflight)"
want "an app with no bundled Electron starts through the house Electron" "ok||" "$out"
mv "$EB.off" "$EB"
rm -rf "$HOUSE"

# 4. profile present but bwrap refused in a throwaway profile -> userns
touch "$FAKE_BWRAP_FAIL"
out="$(FAKE_ELECTRON=ok preflight)"; want "a refused bwrap is refused as userns" "refused|userns|" "$out"
rm -f "$FAKE_BWRAP_FAIL"

# 5. GPU refusal, then userns refusal from the electron probe
out="$(FAKE_ELECTRON=gpu preflight)"; want "a GPU failure is refused as GPU flags" "refused|GPU flags|" "$out"
out="$(FAKE_ELECTRON=userns preflight)"; want "a sandbox failure is refused as userns" "refused|userns|" "$out"

# 6. install refuses to say installed when preflight fails (no Electron runtime in the new release)
REPO="$T/upstream"
mkdir -p "$REPO"
git -C "$REPO" init -q -b main
printf 'name: toy\nkind: electron\nunits: []\n' > "$REPO/app.yaml"
printf '#!/usr/bin/env bash\n[ "${1-}" = --check ] && exit 0\nexit 0\n' > "$REPO/install.sh"
git -C "$REPO" add -A
GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t \
  git -C "$REPO" commit -q -m one
rm -rf "$T/apps/toy"
export YMIR_APP_TOY_REPO="$REPO"
inst="$(python3 "$ROOT/bin/apps/apps.py" install toy --json 2>/dev/null)"
printf '%s' "$inst" | python3 -c '
import json,sys
r=json.load(sys.stdin)[0]
assert r["state"]=="red" and "preflight refused" in r["detail"], r
assert "runtime download" in r["detail"], r
print("ok")
' >/dev/null 2>&1 && ok "install refuses to flip when preflight fails" || bad "install did not refuse: $inst"
[ ! -e "$T/apps/toy/current" ] && ok "a refused install leaves no current link" || bad "a refused install still flipped current"

# 7. a service whose --check needs a secret from its real config carries that config into the throwaway profile
preflight_named() {
  python3 "$ROOT/bin/apps/apps.py" preflight "$1" --json 2>/dev/null | python3 -c '
import json,sys
r=json.load(sys.stdin)[0]
print(r.get("state","") + "|" + r.get("refusal","") + "|" + r.get("detail",""))'
}
out="$(preflight_named secretive)"
want "a service check missing its real config secret is refused" "refused|" "$out"
mkdir -p "$T/config/secretive"
printf 'DNA_CLIENT_TOKEN=test-token-not-a-secret-123456\n' > "$T/config/secretive/.env"
chmod 600 "$T/config/secretive/.env"
out="$(preflight_named secretive)"
want "the throwaway profile carries the app's real config secret" "ok||" "$out"

# 8. a room's walls are checked before it is given work: bwrap refused -> unwalled + Needs-you verdict filed
touch "$FAKE_BWRAP_FAIL"
out="$(python3 "$ROOT/bin/apps/apps.py" walls --json 2>/dev/null | python3 -c 'import json,sys; r=json.load(sys.stdin)[0]; print(r["state"]+"|"+r["refusal"]+"|"+str(r["needs_you"]))')"
want "a room that cannot be walled is unwalled and needs you" "unwalled|userns|True" "$out"
grep -q '"state": "unwalled"' "$T/state/ymir/room-walls.json" \
  && ok "the unwalled verdict is filed for the Needs-you page" || bad "room-walls.json missing the unwalled verdict"
python3 "$ROOT/bin/apps/apps.py" walls >/dev/null 2>&1; [ $? = 1 ] \
  && ok "walls exits 1 when a room cannot be walled" || bad "walls did not exit 1"
mv "$T/apparmor.d/ymir-apps" "$T/ymir-apps.off"
out="$(python3 "$ROOT/bin/apps/apps.py" walls --json 2>/dev/null | python3 -c 'import json,sys; r=json.load(sys.stdin)[0]; print(r["state"]+"|"+r["refusal"]+"|"+r.get("command","")[:20])')"
want "an unwalled room with no profile names AppArmor and the command" "unwalled|AppArmor|bin/apps/apps.sh app" "$out"
mv "$T/ymir-apps.off" "$T/apparmor.d/ymir-apps"
rm -f "$FAKE_BWRAP_FAIL"
out="$(python3 "$ROOT/bin/apps/apps.py" walls --json 2>/dev/null | python3 -c 'import json,sys; r=json.load(sys.stdin)[0]; print(r["state"]+"|"+r["refusal"]+"|"+str(r["needs_you"]))')"
want "a wallable room reports walled" "walled||False" "$out"
YMIR_BWRAP_BIN="$T/none" python3 "$ROOT/bin/apps/apps.py" walls --json 2>/dev/null | grep -q '"unwalled"' \
  && ok "a missing bwrap is unwalled" || bad "a missing bwrap was not unwalled"

printf '%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
