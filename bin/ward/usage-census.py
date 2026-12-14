#!/usr/bin/env python3
"""usage-census.py — the engine of bin/ward/usage-census.sh (plan 416). Read that file's header."""
import datetime, os, re, subprocess, sys

# A file that only LISTS scripts is not a road that uses them, and neither is history or a test.
NOT_A_CALLER = re.compile(
    r'(^|/)INDEX\.md$|^docs/fixes/|^docs/contract-history/|(^|/)CHANGELOG|(^|/)tests?/|(^|/)test_[^/]*$|\.test\.[a-z]+$')
DOOR = re.compile(r'^bin/.*\.(sh|py)$')
TOKEN = re.compile(rb'[A-Za-z0-9_][A-Za-z0-9_.\-]*')
IMPORTED = re.compile(rb'^[ \t]*(?:from[ \t]+[.\w]+[ \t]+)?import[ \t]+([\w, .]+)', re.M)
# A loader reads these folders whole (bin/gates/checks.d, the seat backends): the folder is the road, not the name.
LOADED_WHOLE = re.compile(r'(\.d|/backends)/[^/]+$')


def git(root, *a):
    return subprocess.run(['git', '-C', root, *a], capture_output=True, text=True, check=True).stdout


def doors(root, files):
    return [f for f in files if DOOR.match(f) and not NOT_A_CALLER.search(f) and not LOADED_WHOLE.search(f)]


def unused(root, candidates, files):
    """The candidates no tracked road names. A .py module is also named by its bare stem (an import)."""
    names = {}
    for d in candidates:
        base = os.path.basename(d)
        names.setdefault(base.encode(), set()).add(d)
        if base.endswith('.py') and '_' in base:
            names.setdefault(base[:-3].encode(), set()).add(d)
    left = set(candidates)
    for f in files:
        if NOT_A_CALLER.search(f):
            continue
        try:
            with open(os.path.join(root, f), 'rb') as fh:
                data = fh.read(2_000_000)
        except OSError:
            continue
        if f.endswith('.py'):
            for line in IMPORTED.findall(data):
                for mod in re.split(rb'[,. ]+', line):
                    for d in names.get(mod + b'.py', ()):
                        if d != f:
                            left.discard(d)
        for tok in set(TOKEN.findall(data)):
            for t in (tok, tok.rstrip(b'.'), tok.split(b'.')[0]):
                for d in names.get(t, ()):
                    if d != f:
                        left.discard(d)
    return sorted(left)


def failed_units(root):
    """Ymir's registered units that stand failed on THIS machine. None when there is no systemd to ask."""
    reg = subprocess.run(['bash', os.path.join(root, 'bin/engine/units.sh'), 'list', '--names'],
                         capture_output=True, text=True)
    owed = set(reg.stdout.split())
    try:
        p = subprocess.run(['systemctl', '--user', 'list-units', '--state=failed', '--no-legend', '--plain'],
                           capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if p.returncode != 0:
        return None
    return sorted(u for u in (l.split()[0] for l in p.stdout.splitlines() if l.strip()) if u in owed)


ROW = re.compile(r'^\| (\w+) \| `([^`]+)` \| (.*?) \| (\d{4}-\d\d-\d\d) \| (.*?) \|$')


def previous(path):
    out = {}
    try:
        for line in open(path, encoding='utf-8'):
            m = ROW.match(line.rstrip('\n'))
            if m:
                out[(m[1], m[2])] = (m[4], m[5])
    except OSError:
        pass
    return out


def page(rows, old, today, host):
    out = ['# Usage census — what is built and not used (plan 416)', '',
           f'Written by `bin/ward/usage-census.sh` on {host}, {today}. Give every row a verdict in the last column:',
           '`wire` (put it on a road), `merge` (fold it into the used one) or `retire` (move it, never delete).',
           'A verdict is kept across runs.', '',
           'Not measured here: MCP tools and skills no session calls, plans that claim progress, ports nobody reaches.',
           '', '| kind | name | measured | idle since | verdict |', '|---|---|---|---|---|']
    for kind, name, why in rows:
        since, verdict = old.get((kind, name), (today, 'owed'))
        out.append(f'| {kind} | `{name}` | {why} | {since} | {verdict} |')
    return '\n'.join(out) + '\n'


def main(argv):
    if not argv or argv[0] in ('-h', "--help"):
        print(__doc__)
        return 0
    mode, root, out, base = argv[0], argv[1], argv[2], argv[3]
    files = git(root, 'ls-files', '-z').split('\0')[:-1]
    if mode == 'new':
        mb = subprocess.run(['git', '-C', root, 'merge-base', base, 'HEAD'], capture_output=True, text=True)
        if mb.returncode != 0:
            print(f'new-door[1]{{result}}:\n  "no base ref {base} — nothing to judge"')
            return 0
        added = git(root, 'diff', '--name-only', '--no-renames', '--diff-filter=A', '-z',
                    mb.stdout.strip()).split('\0')[:-1]
        bad = unused(root, doors(root, added), files)
        for d in bad:
            print(f'new-door: {d} is new and nothing calls it — name its caller (a door, a unit, a cron row, '
                  'a skill or a doc that says to run it)')
        print(f'new-door[1]{{new,uncalled}}:\n  "{len(doors(root, added))}","{len(bad)}"')
        return 1 if bad else 0
    rows = [('door', d, 'nothing names it') for d in unused(root, doors(root, files), files)]
    units = failed_units(root)
    rows += [('unit', u, 'failed on this machine') for u in units or ()]
    today = datetime.date.today().isoformat()
    old = previous(out) if out else {}
    text = page(rows, old, today, os.uname().nodename.split('.')[0])
    if mode == 'census':
        print(text, end='')
        return 0
    os.makedirs(os.path.dirname(out), exist_ok=True)
    open(out, 'w', encoding='utf-8').write(text)
    for kind, name, _ in rows:
        if (kind, name) not in old:
            print(f'NEW\t{kind}\t{name}')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
