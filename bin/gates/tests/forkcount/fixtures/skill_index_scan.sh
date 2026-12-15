#!/usr/bin/env bash
# fixture for forkcount: N skill docs citing skill paths.
set -euo pipefail
root="$1"; n="$2"
mkdir -p "$root/.agents/skills/galdr-ymirsystem/assets" "$root/.agents/agents"
printf '  "alpha","docs","ok"\n' > "$root/.agents/skills/README.md"
mkdir -p "$root/.agents/skills/alpha"; : > "$root/.agents/skills/alpha/SKILL.md"
i=1
while [ "$i" -le "$n" ]; do
  printf 'Line %s cites .agents/skills/alpha and .agents/skills/alpha/SKILL.md\n' "$i" >> "$root/.agents/skills/galdr-ymirsystem/assets/a.md"
  i=$((i + 1))
done
: > "$root/.agents/agents/brokk.md"
