#!/usr/bin/env bash
# keeper-init.sh — make the communication keeper's home from the template and turn the remade Skirnir on (plan 390).
#   keeper-init.sh            copy the template into $YMIR_HOME/keepers/communication, never over a file that exists
#   keeper-init.sh --off      remove only autonomy.yaml: plan 101's walls stand again; nothing else is touched
set -eu
HERE="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
SRC="$HERE/../keeper"
HOMEROOT="${YMIR_HOME:-}"
if [ -z "$HOMEROOT" ]; then . "$HERE/../../../bin/vault/hoard-lib.sh" >/dev/null 2>&1; ymir_home_root HOMEROOT; fi
DEST="${SKIRNIR_KEEPER_HOME:-$HOMEROOT/keepers/communication}"
if [ "${1-}" = --off ]; then rm -f "$DEST/autonomy.yaml"; echo "keeper off: autonomy.yaml removed"; exit 0; fi
mkdir -p "$DEST/rules" "$DEST/skills" "$DEST/drafts"
for f in charter.md autonomy.yaml rules/who-is-who.md rules/urgent.md rules/noise.md \
         skills/mail-triage.md skills/calendar.md skills/meeting-minutes.md skills/telegram.md; do
  [ -e "$DEST/$f" ] || cp "$SRC/$f" "$DEST/$f"
done
[ -e "$DEST/rules/never-say.yaml" ] || cp "$HERE/../never-say.example.yaml" "$DEST/rules/never-say.yaml"
echo "keeper home ready (the never-say list is the template's: make it yours)"
