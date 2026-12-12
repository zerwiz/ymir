#!/usr/bin/env bash
# desktop-verify's runtime probe answers on a per-user Electron whose chrome-sandbox is not root-owned 4755.
# It runs the real check_runtime from desktop-verify.sh against a fake Electron that aborts like the sandbox does.
set -u
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
pass=0; fail=0
ok() { printf 'ok - %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'not ok - %s\n' "$1"; fail=$((fail+1)); }
mkdir -p "$t/dist"
printf '#!/usr/bin/env bash\ncase " $* " in *" --no-sandbox "*) echo v43.8.9; exit 0 ;; esac\necho "FATAL: The SUID sandbox helper binary was found, but is not configured correctly" >&2; exit 133\n' > "$t/dist/electron"
chmod +x "$t/dist/electron"
# pull check_runtime out of the script, with stand-ins for what it calls
fn="$(sed -n '/^check_runtime() {/,/^}/p' "$root/bin/desktop/desktop-verify.sh")"
[ -n "$fn" ] || { echo "not ok - check_runtime not found"; exit 1; }
run() {
  bash -c "
    shell_dir() { printf '%s' '$t'; }
    electron_bin() { printf '%s' '$t/dist/electron'; }
    app_pkg() { :; }
    vfail() { printf 'FAIL %s\n' \"\$2\"; }
    vok() { printf 'OK\n'; }
    ROOT='$t'
    $fn
    check_runtime hlidskjalf"
}
[ "$(run)" = OK ] && ok "a sandbox-aborting Electron with no version file answers with the sandbox off" \
  || bad "sandbox-aborting Electron refused: $(run)"
"$t/dist/electron" --version >/dev/null 2>&1 && bad "the stand-in should abort a sandboxed probe" \
  || ok "the stand-in aborts a sandboxed probe, as the heart's Electron does"
printf '#!/usr/bin/env bash\nexit 133\n' > "$t/dist/electron"; echo 43.8.9 > "$t/dist/version"
[ "$(run)" = OK ] && ok "the shipped version file answers without running the binary" || bad "version file ignored: $(run)"
rm -f "$t/dist/version"
case "$(run)" in FAIL*"does not answer --version"*) ok "an Electron that answers nothing is still refused" ;; *) bad "a dead Electron passed: $(run)" ;; esac
printf '%s passed, %s failed\n' "$pass" "$fail"; [ "$fail" = 0 ]
