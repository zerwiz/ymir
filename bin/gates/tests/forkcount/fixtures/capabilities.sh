#!/usr/bin/env bash
# fixture for forkcount: a minimal git repo with N doors.
set -euo pipefail
root="$1"; n="$2"
mkdir -p "$root/.pi" "$root/RULES" "$root/bin/fake"
: > "$root/.pi/keep"; : > "$root/RULES/keep"
i=1
while [ "$i" -le "$n" ]; do
  printf '#!/usr/bin/env bash\n# door number %s — it does one thing.\n' "$i" > "$root/bin/fake/d$i.sh"
  i=$((i + 1))
done
git -C "$root" init -q -b main
git -C "$root" -c user.name=t -c user.email=t@example.invalid add -A
git -C "$root" -c user.name=t -c user.email=t@example.invalid commit -qm fixture
