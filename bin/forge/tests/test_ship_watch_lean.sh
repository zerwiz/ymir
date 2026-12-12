#!/usr/bin/env bash
# ship-watch asks only the repositories that hold an open pull request (plan 409 §5, 2026-12-12).
#
# Measured on the heart: 245 passes a day at about 70 s of CPU each, a fifth of a core all day, because the loop
# asked every one of 106 reviewer-merges repositories for its open pull requests every five minutes. Now one search
# per owner names the repositories with an open pull request, and only those are asked. This proves, against a fenced
# home and a fake gh that writes down every call:
#   1. with the search answering, only the named repositories are asked;
#   2. with the search failing, every repository is asked, as before;
#   3. the registry is read with the C loader where it exists.
set -u
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1"; fail=1; }

h="$t/home"
mkdir -p "$h/hodd/identity" "$h/hodd/data" "$h/config/machines/heimdall" "$h/state" "$t/bin"
cat >"$h/hodd/identity/projects.yaml" <<'YAML'
projects:
- id: a
  delivery: reviewer-merges
  git: { host: github.com, owner: octo, repo: a, remote: origin, default_branch: main, auth: gh }
- id: b
  delivery: reviewer-merges
  git: { host: github.com, owner: octo, repo: b, remote: origin, default_branch: main, auth: gh }
- id: c
  delivery: reviewer-merges
  git: { host: github.com, owner: other, repo: c, remote: origin, default_branch: main, auth: gh }
- id: d
  git: { host: github.com, owner: octo, repo: d, remote: origin, default_branch: main, auth: gh }
YAML
printf '{"heart": "heartbox", "hosts": {"heimdall": {"roles": ["dev"]}, "heartbox": {"roles": ["heart"]}}}\n' >"$h/hodd/data/fleet.json"
printf 'identity: heimdall-warden\nship-watch:\n  enabled: on\n' >"$h/config/machines/heimdall/wardens.yaml"
cat >"$t/bin/gh" <<SH
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$t/calls"
case "\$1 \$2" in
  "api user") printf 'heimdall-warden\n' ;;
  "search prs") [ -e "$t/search-fails" ] && exit 1; [ "\$4" = octo ] && printf 'octo/b\n'; exit 0 ;;
  "pr list") printf '[]\n' ;;
esac
exit 0
SH
chmod +x "$t/bin/gh"
run() { : >"$t/calls"; PATH="$t/bin:$PATH" YMIR_HOME="$h" YMIR_MACHINE=heimdall bash "$ROOT/bin/forge/ship-watch.sh" --dry-run >"$t/out" 2>&1; }

run
asked="$(grep -oE '^pr list -R [^ ]+' "$t/calls" | awk '{print $4}' | sort | tr '\n' ' ')"
[ "$asked" = "octo/b " ] && ok "with the search answering, only octo/b (the one with an open pull request) is asked" \
  || bad "asked: '$asked' ($(head -5 "$t/out"))"
[ "$(grep -c '^search prs' "$t/calls")" = 2 ] && ok "one search per owner (octo, other)" || bad "searches: $(grep '^search' "$t/calls")"

touch "$t/search-fails"; run
asked="$(grep -oE '^pr list -R [^ ]+' "$t/calls" | awk '{print $4}' | sort | tr '\n' ' ')"
[ "$asked" = "octo/a octo/b other/c " ] && ok "with the search failing, every reviewer-merges repository is asked, as before" \
  || bad "asked on a failed search: '$asked'"

grep -q 'CSafeLoader' "$ROOT/bin/forge/ship-watch.sh" && ok "the registry is read with the C loader where it exists" \
  || bad "the registry is read with the pure-Python loader"
exit "$fail"
