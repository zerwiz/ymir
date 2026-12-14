#!/usr/bin/env python3
# card:
#   id: heart-backup
#   does: take nightly snapshots of another machine and prove one restores
#   when: back up the heart; check a backup; restore test
#   run: bin/time/heart-backup.py status
#   effect: write, network
#   test: bin/time/tests/test_heart_backup.sh
#   reason: the home door keeps the private home only; this keeps the machine's work, app data and databases (plan 413)
# end card
"""heart-backup.py — nightly snapshots of the machine that holds the only copy, pulled onto one that stays (plan 413).

  bin/time/heart-backup.py run            take today's snapshot (hard links to the last one), then prune
  bin/time/heart-backup.py status         the newest snapshot and its age; exit 1 when a night was missed
  bin/time/heart-backup.py restore-test   restore the newest into a scratch folder and check every database
  bin/time/heart-backup.py prune          keep `keep_daily` nights, then one a week for `keep_weekly` weeks

Settings: <home>/config/heart-backup.yaml (or $YMIR_HEART_BACKUP_CONFIG). Nothing runs until it says
`enabled: true`. Run it on the machine that KEEPS the copies; it pulls over ssh.

  enabled: true
  source: <ssh name>          # empty: copy from this machine
  root: "~"                   # paths below are relative to this folder on the source
  dest: ~/backups/heart       # storage that is always there, never a removable drive
  keep_daily: 14
  keep_weekly: 8
  paths: [work, apps]
  sqlite: [.someapp/*.db]     # copied with SQLite's own backup, never mid-write; kept under _sqlite/
"""
import datetime, os, shlex, shutil, sqlite3, subprocess, sys, tempfile

STAMP = '%Y-%m-%d'

# Runs on the source. Copies each database with SQLite's backup API into a fresh folder and prints it.
REMOTE_SQLITE = r'''
import glob, os, sqlite3, sys, tempfile
root = os.path.expanduser(sys.argv[1])
out = tempfile.mkdtemp(prefix='ymir-heart-backup-')
for pattern in sys.argv[2:]:
    for f in glob.glob(os.path.join(root, pattern)):
        to = os.path.join(out, os.path.relpath(f, root))
        os.makedirs(os.path.dirname(to), exist_ok=True)
        a = sqlite3.connect('file:%s?mode=ro' % f, uri=True); b = sqlite3.connect(to)
        a.backup(b); b.close(); a.close()
print(out)
'''


def die(msg, code=1):
    print(f'heart-backup: {msg}', file=sys.stderr)
    sys.exit(code)


def settings_dir():
    """The home's settings folder, from the one resolver (bin/vault/hoard-lib.sh), never guessed."""
    lib = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'vault', 'hoard-lib.sh')
    p = subprocess.run(['bash', '-c', '. "$1"; d=""; hoard_settings_dir d; printf %s "$d"', '_', lib],
                       capture_output=True, text=True)
    if p.returncode != 0 or not p.stdout:
        die('no home is seated: set $YMIR_HEART_BACKUP_CONFIG or install the home')
    return p.stdout


def config():
    path = os.environ.get('YMIR_HEART_BACKUP_CONFIG')
    if not path:
        path = os.path.join(settings_dir(), 'heart-backup.yaml')
    if not os.path.isfile(path):
        return {}
    try:
        import yaml
    except ImportError:
        die('PyYAML is missing: bin/engine/prereq-ensure.sh pyyaml')
    with open(path, encoding='utf-8') as fh:
        return yaml.safe_load(fh) or {}


def snapshots(dest):
    out = []
    for name in os.listdir(dest) if os.path.isdir(dest) else []:
        try:
            out.append((datetime.datetime.strptime(name, STAMP).date(), name))
        except ValueError:
            pass
    return sorted(out, reverse=True)


def doomed(days, daily, weekly):
    """Newest first: keep `daily` nights, then the newest of each of the next `weekly` ISO weeks."""
    weeks, gone = [], []
    for day, name in days[daily:]:
        week = day.isocalendar()[:2]
        if week not in weeks and len(weeks) < weekly:
            weeks.append(week)
        else:
            gone.append(name)
    return gone


def prune(cfg, dest):
    for name in doomed(snapshots(dest), int(cfg.get('keep_daily', 14)), int(cfg.get('keep_weekly', 8))):
        shutil.rmtree(os.path.join(dest, name))
        print(f'pruned\t{name}')


def on_source(source, argv):
    return ['ssh', '-o', 'BatchMode=yes', source, ' '.join(shlex.quote(a) for a in argv)] if source else argv


def run(cfg, dest):
    source, root = cfg.get('source') or '', cfg.get('root') or '~'
    paths = cfg.get('paths') or die('no `paths:` in the settings')
    today = datetime.date.today().strftime(STAMP)
    final, partial = os.path.join(dest, today), os.path.join(dest, today + '.partial')
    os.makedirs(partial, mode=0o700, exist_ok=True)
    os.chmod(dest, 0o700)  # secrets travel in these folders: the owner reads them and nobody else
    before = [n for _, n in snapshots(dest) if n != today]
    # rsync reads a remote relative path from the remote home, so `~` is simply dropped there
    if source:
        src_root, prefix = root[2:] if root.startswith('~/') else ('' if root == '~' else root), f'{source}:'
    else:
        src_root, prefix = os.path.expanduser(root), ''

    for rel in (p.strip('/') for p in paths):
        to = os.path.join(partial, rel)
        os.makedirs(to, exist_ok=True)
        cmd = ['rsync', '-a', '--delete']
        if before:
            cmd.append('--link-dest=' + os.path.join(dest, before[0], rel))
        p = subprocess.run(cmd + [prefix + os.path.join(src_root, rel) + '/', to + '/'], capture_output=True, text=True)
        # 24: files vanished while a live machine was read — the snapshot stands
        if p.returncode not in (0, 24):
            die(f'MISSED: rsync of {rel} failed ({p.returncode}): {p.stderr.strip()[:300]}')

    patterns = cfg.get('sqlite') or []
    if patterns:
        p = subprocess.run(on_source(source, ['python3', '-', root, *patterns]), input=REMOTE_SQLITE,
                           capture_output=True, text=True)
        if p.returncode != 0:
            die(f'MISSED: the databases did not copy: {p.stderr.strip()[-300:]}')
        made = p.stdout.strip().splitlines()[-1]
        got = subprocess.run(['rsync', '-a', prefix + made + '/', os.path.join(partial, '_sqlite') + '/'],
                             capture_output=True)
        # the scratch copy this run made on the source, and only that one
        if os.path.basename(made).startswith('ymir-heart-backup-'):
            subprocess.run(on_source(source, ['rm', '-rf', '--', made]), capture_output=True)
        if got.returncode != 0:
            die('MISSED: the database copies did not arrive')
    if os.path.isdir(final):
        shutil.rmtree(final)
    os.rename(partial, final)
    os.utime(final)
    print(f'snapshot\t{final}')
    prune(cfg, dest)


def status(dest):
    days = snapshots(dest)
    if not days:
        die(f'MISSED: no snapshot in {dest}')
    print(f'newest\t{days[0][1]}\t{len(days)} kept')
    age = (datetime.date.today() - days[0][0]).days
    if age > 1:
        die(f'MISSED: the newest snapshot is {age} days old')


def restore_test(dest):
    days = snapshots(dest)
    if not days:
        die('no snapshot to restore')
    with tempfile.TemporaryDirectory(prefix='heart-restore-') as scratch:
        to = os.path.join(scratch, 'r')
        shutil.copytree(os.path.join(dest, days[0][1]), to, symlinks=True)
        files = bad = dbs = 0
        for base, _, names in os.walk(to):
            files += len(names)
            if os.path.relpath(base, to).split(os.sep)[0] != '_sqlite':
                continue
            for n in names:
                dbs += 1
                try:
                    con = sqlite3.connect(os.path.join(base, n))
                    ok = con.execute('PRAGMA integrity_check').fetchone()[0] == 'ok'
                    con.close()
                except sqlite3.DatabaseError:
                    ok = False
                if not ok:
                    bad += 1
                    print(f'CORRUPT\t{n}')
        print(f'restore-test\t{days[0][1]}\t{files} files\t{dbs} databases\t{bad} corrupt')
        if bad or not files:
            die('the newest snapshot does not restore')


def main(argv):
    if not argv or argv[0] in ('-h', '--help'):
        print(__doc__)
        return 0
    verb = argv[0]
    if verb not in ('run', 'status', 'restore-test', 'prune'):
        die(f'unknown command {verb}', 2)
    cfg = config()
    if cfg.get('enabled') is not True:
        print('heart-backup: off (no `enabled: true` in config/heart-backup.yaml)')
        return 0
    if not cfg.get('dest'):
        die('no `dest:` in the settings', 2)
    dest = os.path.expanduser(cfg['dest'])
    {'run': lambda: run(cfg, dest), 'status': lambda: status(dest), 'restore-test': lambda: restore_test(dest),
     'prune': lambda: prune(cfg, dest)}[verb]()
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
