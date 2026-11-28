#!/usr/bin/env bash
# figures.sh — the roster of figures as one door a window can read (plan 352 step 1).
#
#   figures.sh --json     {"figures":[{figure,name,descriptor,roles,crafts,description,model,harness}],"projects":[{id,name}]}
#   figures.sh            the same, one row per figure (TOON)
#
# Nothing is declared here. Figures and roles come from `.agents/roles.yaml` and the cards in `.agents/agents/`; the
# model and harness from the one roster (`bin/fleet/agents-config.sh roster`), which reads the home; the projects from
# the home's registry (`hodd/identity/projects.yaml`). A door that lists, never a copy to be kept.
#
# Overrides (RULES/07): YMIR_ROLES_YAML, YMIR_FIGURE_CARDS, YMIR_PROJECTS_YAML.
# Exit: 0 ok · 1 the roles table cannot be read · 2 usage.
set -u
HERE="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
case "${1-}" in
  ''|--json) ;;
  -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) printf 'error: unknown argument %s\nhelp: figures.sh [--json]\n' "$1" >&2; exit 2 ;;
esac
# shellcheck source=bin/vault/hoard-lib.sh
. "$ROOT/bin/vault/hoard-lib.sh"
HOARD=""; hoard_root HOARD
ROSTER="$(bash "$ROOT/bin/fleet/agents-config.sh" roster 2>/dev/null || true)"

ROSTER="$ROSTER" \
ROLES="${YMIR_ROLES_YAML:-$ROOT/.agents/roles.yaml}" \
CARDS="${YMIR_FIGURE_CARDS:-$ROOT/.agents/agents}" \
PROJECTS="${YMIR_PROJECTS_YAML:-$HOARD/identity/projects.yaml}" \
python3 - "${1-}" <<'PY'
import glob, json, os, sys
try:
    import yaml
except Exception:
    print('error: python3 has no PyYAML', file=sys.stderr); sys.exit(1)


def load(path):
    try:
        with open(path, encoding='utf-8') as f:
            return yaml.safe_load(f) or {}
    except Exception:
        return None


roles = load(os.environ['ROLES'])
if roles is None:
    print('error: the roles table cannot be read: %s' % os.environ['ROLES'], file=sys.stderr); sys.exit(1)

cards = {}
for path in sorted(glob.glob(os.path.join(os.environ['CARDS'], '*.md'))):
    with open(path, encoding='utf-8') as f:
        text = f.read()
    if not text.startswith('---'):
        continue
    try:
        meta = yaml.safe_load(text.split('---', 2)[1]) or {}
    except Exception:
        continue
    name = str(meta.get('name') or '').strip()
    if name:
        cards[name] = meta

models = {}
for line in os.environ.get('ROSTER', '').splitlines():
    if line.startswith('  "'):
        try:
            cells = json.loads('[%s]' % line.strip())
            models[cells[1]] = (cells[2], cells[3])
        except Exception:
            pass

figures = {}


def figure(key):
    card = cards.get(key, {})
    harness, model = models.get(key, ('', ''))
    return figures.setdefault(key, {
        'figure': key,
        'name': str(card.get('norse_name') or key.capitalize()),
        'descriptor': str(card.get('descriptor') or ''),
        'roles': [], 'crafts': [],
        'description': ' '.join(str(card.get('description') or '').split()),
        'model': model, 'harness': harness,
    })


for role, spec in (roles.get('roles') or {}).items():
    if isinstance(spec, dict) and spec.get('figure'):
        row = figure(str(spec['figure']))
        row['roles'].append(role)
        if spec.get('craft'):
            row['crafts'].append(str(spec['craft']))
for key in cards:
    figure(key)

registry = load(os.environ['PROJECTS']) or {}
projects = [{'id': str(p['id']), 'name': str(p.get('name') or p['id'])}
            for p in (registry.get('projects') or []) if isinstance(p, dict) and p.get('id')]
rows = list(figures.values())
if sys.argv[1] == '--json':
    print(json.dumps({'figures': rows, 'projects': projects}, ensure_ascii=False))
else:
    print('figures[%d]{figure,name,roles,harness,model}:' % len(rows))
    for r in rows:
        print('  ' + ','.join(json.dumps(v, ensure_ascii=False) for v in
                              (r['figure'], r['name'], ' '.join(r['roles']), r['harness'], r['model'])))
PY
