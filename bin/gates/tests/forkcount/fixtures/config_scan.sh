#!/usr/bin/env bash
# fixture for forkcount: a minimal git repo with N config files.
set -euo pipefail
root="$1"; n="$2"
mkdir -p "$root/config"
i=1
while [ "$i" -le "$n" ]; do
  printf 'name: config-%s\nvalue: clean\n' "$i" > "$root/config/c$i.yaml"
  i=$((i + 1))
done
git -C "$root" init -q -b main
git -C "$root" -c user.name=t -c user.email=t@example.invalid add -A
git -C "$root" -c user.name=t -c user.email=t@example.invalid commit -qm fixture
