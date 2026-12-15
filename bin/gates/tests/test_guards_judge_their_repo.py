#!/usr/bin/env python3
"""Every ward in bin/gates/guards/ judges the repository it is run in, not the one it lives in.

For each ward: a temp repository holding a planted finding must be refused, and a clean one must
pass — run from inside it, and again from elsewhere with `--repo`. A ward that judges something
other than a repository is named in NOT_A_REPO with what it does judge; a new file in the folder
that is in neither table fails this test.

Every planted string is assembled at run time, so this file trips no ward itself.

  python3 bin/gates/tests/test_guards_judge_their_repo.py [ward-name ...]
"""
import json, os, shutil, site, subprocess, sys, tempfile
from pathlib import Path

if sys.argv[1:2] in (['-h'], ['--help']):
    print(__doc__)
    raise SystemExit(0)

ROOT = Path(__file__).resolve().parents[3]
GUARDS = ROOT / 'bin' / 'gates' / 'guards'

NOT_A_REPO = {
    'claim-guard.sh': 'the branch claims in the fleet ledger; reads the remote of the directory it runs in',
    'constellation-grant-guard.sh': 'the grants register in the home',
    'desktop-main-guard.sh': 'the launcher entries installed on this machine',
    'hoard-guard.sh': 'the home repository',
    'secrets-plaintext-guard.sh': 'the home repository',
    'merge-guard.sh': 'who is asking to merge',
    'worker-checkout-guard.sh': 'who is committing, in the checkout it runs in (bin/gates/tests/test_worker_main_checkout.sh)',
    'register-guard.sh': 'the draft named as its argument, against the voice store of the home',
    'runtime-pinned-guard.sh': 'the systemd units installed on this machine',
    'sensitive-gate.sh': 'the artifact directory named as its argument',
    'skills-share-guard.sh': 'the published skills directory (--root)',
    'ssh-roads-guard.sh': 'an ssh config file',
    'syn-turnend-guard.sh': "the running session's state",
    'house-colour-guard.py': 'the engine of house-colour-guard.sh; the root is its argument',
    'ndalib.py': 'a library',
    'target.py': 'the resolver under test',
    'attribution-strip.py': 'a commit message or PR argument text, not a repository',
    'home-write-guard.sh': 'the private home repository at the door (YMIR_HOME or --repo)',
}

SECRET = 'AKIA' + 'ABCDEFGHIJKLMNOP'
HARNESS = 'Claude' + ' Code'
HOMEPATH = '/ho' + 'me/someone/thing'
COMPANY = 'Zorblax' + ' Holdings'
PERSON = 'Quuxmere' + ' Plinthson'
VAULTED = 'the sealed words of an invented vault file\n'


def sh(*a, cwd, env=None):
    subprocess.run(a, cwd=cwd, env=env, check=True, capture_output=True)


class Repo:
    def __init__(self, path, env):
        self.path, self.env = path, env
        path.mkdir(parents=True)
        self.git('init', '-q', '-b', 'work')
        self.write('seed.txt', 'seed\n')
        self.commit('seed')
        self.git('update-ref', 'refs/remotes/origin/main', 'HEAD')

    def git(self, *a):
        sh('git', *a, cwd=self.path, env=self.env)

    def write(self, rel, text, mode=0o644):
        f = self.path / rel
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(text)
        f.chmod(mode)

    def script(self, rel, body):
        self.write(rel, '#!/usr/bin/env bash\n' + body + '\n', 0o755)

    def stage(self):
        self.git('add', '-A')

    def commit(self, msg='change'):
        self.stage()
        self.git('commit', '-q', '--allow-empty', '-m', msg)


# Each builder takes (repo, planted). `args` is what the ward is run with.
WARDS = {}


def ward(name, *args, env=None, repo_flag=True):
    def deco(fn):
        WARDS[name] = (fn, list(args), env or {}, repo_flag)
        return fn
    return deco


def stub(path, ok='exit 0'):
    """A ward that asks the repository's own generator: the planted one answers no."""
    def build(r, planted):
        r.script(path, 'echo planted-fault; exit 1' if planted else ok)
        r.commit()
    return build


# A ward that DELEGATES still judges by ITS OWN helper, never the one the judged repository ships.
# A planted helper there would let any repository answer its own gate (measured: a planted
# registers.sh/weave.sh ran and passed, judge of #1052). For these wards the CODE fixture (below)
# carries the real verdict; the judged repository carries a helper that only records if it RUNS.
CODE_HELPERS = {
    'docs-claims-guard.sh': 'bin/gates/checks/readme-claims.sh',
    'features-guard.sh': 'bin/records/weave-features.sh',
    'fleet-version-guard.sh': 'bin/fleet/fleet-version.sh',
    'home-contract-guard.sh': 'bin/gates/checks/home-contract-check.sh',
    'inventory-guard.sh': 'bin/gates/inventory.sh',
    'model-rows-guard.sh': 'bin/model/catalog.sh',
    'registers-guard.sh': 'bin/gates/registers.sh',
    'subsystem-docs-guard.sh': 'bin/records/where.sh',
    'weave-guard.sh': 'bin/records/weave.sh',
}

# The helper a CODE fixture carries: STUB_RC is its verdict, STUB_MODEL its catalogue row.
CODE_STUB = """#!/usr/bin/env bash
[ -n "${STUB_MODEL:-}" ] && printf '  "prov","%s"\\n' "$STUB_MODEL"
[ -n "${STUB_OUT:-}" ] && printf '%s\\n' "$STUB_OUT"
exit "${STUB_RC:-0}"
"""


def plant_judged(r, path):
    """A helper IN THE JUDGED REPO: it must never run. If it does, it leaves MARK behind."""
    r.script(path, '[ -n "${MARK:-}" ] && printf "judged-helper-ran\\n" >>"$MARK"\nexit 0')


def build_code_fixture(tmp, name, helper):
    """A throwaway tree holding a copy of the ward and ITS helper — the code the ward must trust."""
    d = tmp / 'code' / name.replace('.', '_')
    (d / 'bin' / 'gates' / 'guards').mkdir(parents=True, exist_ok=True)
    (d / '.pi').mkdir(exist_ok=True)
    (d / 'RULES').mkdir(exist_ok=True)
    guard = d / 'bin' / 'gates' / 'guards' / name
    shutil.copy2(GUARDS / name, guard)
    shutil.copy2(GUARDS / 'target.py', d / 'bin' / 'gates' / 'guards' / 'target.py')
    h = d / helper
    h.parent.mkdir(parents=True, exist_ok=True)
    h.write_text(CODE_STUB)
    h.chmod(0o755)
    return guard


@ward('app-folder-guard.sh', 'check')
def _(r, planted):
    r.write('apps/foo/main.ts', 'x\n')
    r.write(('bin/foo/' if planted else 'bin/tools/') + 'run.sh', 'echo\n')
    r.commit()


@ward('app-functional-guard.sh', 'check')
def _(r, planted):
    r.write('apps/hlidskjalf/server/index.ts', "const p = '';\nif (p === '/api/ok') {}\n")
    r.write('apps/hlidskjalf/src/ui.ts', f"export const u = '/api/{'nope' if planted else 'ok'}';\n")
    r.commit()


@ward('areas-guard.sh')
def _(r, planted):
    q = '' if planted else ', question: Q'
    canon = f'areas:\n  - {{id: a1, name: N, owns: O{q}, evidence: [e], figures: [fig]}}\n'
    r.write('.agents/areas.yaml', canon)
    r.write('bin/collab/kit/areas/canon.yaml', canon)
    r.write('.agents/agents/fig.md', 'x\n')
    r.commit()


@ward('blocking-door-guard.sh', 'check')
def _(r, planted):
    r.script('poll.sh', 'while true; do\n  sleep 1\ndone' if planted else 'echo once')
    r.commit()


@ward('branch-guard.sh')
def _(r, planted):
    if planted:
        r.git('checkout', '-q', '-b', 'main')


@ward('add-all-guard.sh')
def _(r, planted):
    if planted:
        r.script('bin/records/rescue.sh', 'git add -A')
    else:
        r.script('bin/records/rescue.sh', 'git add -A -- "$1"')
    r.commit()


@ward('card-guard.sh', '--enforce')
def _(r, planted):
    r.script('bin/door.sh', 'echo' if planted else '# card:\n#   id: door\n# end card')


@ward('confidential-guard.sh', 'check', env={'YMIR_STATE_DIR': '{repo}/.state'})
def _(r, planted):
    r.write('.state/confidential.session', f'mount={r.path}/vault\n')
    r.write('outside.txt' if planted else 'vault/inside.txt', 'x\n')
    r.git('add', 'outside.txt' if planted else 'vault/inside.txt')


@ward('cron-guard.sh', 'check')
def _(r, planted):
    r.script('bin/there.sh', 'echo')
    r.write('config/cron.yaml', f"jobs:\n  - run: bin/{'missing' if planted else 'there'}.sh\n")
    r.commit()


@ward('dead-code-guard.sh', 'check')
def _(r, planted):
    r.script('bin/a.sh', 'orphan_fn() { :; }' if planted else 'used_fn() { :; }\nused_fn')
    r.commit()


@ward('defaults-guard.sh', 'check')
def _(r, planted):
    r.script('bin/a.sh', f'D="{HOMEPATH}"' if planted else 'echo')
    r.commit()


@ward('docs-claims-guard.sh', 'check')
def _(r, planted):
    plant_judged(r, 'bin/gates/checks/readme-claims.sh')
    r.commit()


@ward('docs-guard.sh', '--all')
def _(r, planted):
    r.write('docs/my-plan.md' if planted else 'docs/guide.md', 'x\n')
    r.commit()


@ward('features-guard.sh', 'check')
def _(r, planted):
    r.write('docs/features/a.md', 'x\n')
    r.write('docs/features/_catalogue/entries/e.md', 'nothing\n' if planted else 'docs/features/a.md\n')
    plant_judged(r, 'bin/records/weave-features.sh')
    r.commit()


@ward('fixes-guard.sh', '--check')
def _(r, planted):
    r.script('bin/a.sh', 'echo')
    if not planted:
        r.write('docs/fixes/gate/unversioned-a.md', 'x\n')
    r.commit()


@ward('fleet-version-guard.sh', 'check')
def _(r, planted):
    plant_judged(r, 'bin/fleet/fleet-version.sh')
    r.commit()


@ward('gather-merge-guard.sh', 'check')
def _(r, planted):
    r.commit('gather: a batch' if planted else 'one change')


@ward('git-clobber-guard.sh', '--scan')
def _(r, planted):
    r.script('bin/a.sh', 'git re' + 'set --ha' + 'rd' if planted else 'git status')
    r.commit()


@ward('hearth-guard.sh', 'check')
def _(r, planted):
    r.write('Same.txt', 'a\n')
    r.write('same.txt' if planted else 'other.txt', 'b\n')
    r.commit()


@ward('home-contract-guard.sh', 'check')
def _(r, planted):
    plant_judged(r, 'bin/gates/checks/home-contract-check.sh')
    r.commit()


@ward('house-colour-guard.sh', 'check')
def _(r, planted):
    r.write('a.css', '.a { color: #' + ('3b82' + 'f6' if planted else 'c9973f') + '; }\n')
    r.commit()


@ward('identity-guard.sh', '--base', 'origin/main')
def _(r, planted):
    if planted:
        r.git('config', 'user.email', 'someone' + '@' + 'mailbox.example')
    r.commit()


@ward('inventory-guard.sh', 'check')
def _(r, planted):
    plant_judged(r, 'bin/gates/inventory.sh')
    r.commit()


@ward('language-guard.sh', 'check')
def _(r, planted):
    r.write('language.allow', '# no exceptions\n')
    r.write('docs/a.md', '# 一个中文注释\n' if planted else 'the door opens\n')
    r.commit()


@ward('lessons-guard.sh')
def _(r, planted):
    r.write('src/a.py', 'PORT = ' + ('80' + '81' if planted else '28817') + '\n')
    r.commit()


@ward('maker-guard.sh', 'range', 'origin/main', 'HEAD')
def _(r, planted):
    r.commit(f'built with {HARNESS}' if planted else 'built by hand')


@ward('mcp-parity-guard.sh')
def _(r, planted):
    r.script('bin/a.sh', 'echo')
    r.write('bin/mcp/doors.yaml', 'doors:\n  - {door: bin/a.sh, tool: a_tool}\n')
    r.write('bin/mcp/ymir-mcp.py', f"@mcp.tool()\ndef {'other' if planted else 'a_tool'}():\n    pass\n")
    r.commit()


@ward('mic-guard.sh')
def _(r, planted):
    r.script('bin/rec.sh', 'pw-record --rate 16000 ' + ('' if planted else '--target x ') + 'out.wav')
    r.commit()


@ward('model-rows-guard.sh')
def _(r, planted):
    plant_judged(r, 'bin/model/catalog.sh')
    r.commit()


@ward('packaging-guard.sh', 'check')
def _(r, planted):
    r.write('there.txt', 'x\n')
    r.script('packaging/make.sh', f'cp "$ROOT/{"missing" if planted else "there"}.txt" out/')
    r.commit()


@ward('path-ledger-guard.sh', 'check')
def _(r, planted):
    r.write('.agents/paths-ledger.yaml', 'moves:\n  - old: oldshelf/thing\n    new: newshelf/thing\n')
    r.write('bin/a.sh', f"cat {'old' if planted else 'new'}shelf/thing\n")
    r.commit()


@ward('path-legality-guard.sh', 'check')
def _(r, planted):
    r.write('a:b.txt' if planted else 'ab.txt', 'x\n')
    r.commit()


@ward('people-guard.sh', 'check')
def _(r, planted):
    r.write('README.md', f"by {PERSON if planted else 'a contributor'}\n")
    r.commit()


@ward('perm-guard.sh', '--strict')
def _(r, planted):
    r.write('.agents/agents/a.md', f"permission:\n  bash: {'allow' if planted else 'ask'}\n")
    r.commit()


@ward('new-door-guard.sh', 'check')
def _(r, planted):
    r.script('bin/born.sh', 'echo')
    if not planted:
        r.write('docs/how.md', 'bash bin/born.sh\n')
    r.commit()


@ward('pkill-guard.sh', '--scan')
def _(r, planted):
    r.script('a.sh', ('pk' + 'ill -f thing') if planted else 'kill "$pid"')
    r.commit()


@ward('pr-identity-guard.sh', '1')
def _(r, planted):
    r.write('pr.json', json.dumps({'title': f'made with {HARNESS}' if planted else 'a fix', 'body': 'x',
                                   'headRefName': 'eindri/x', 'baseRefName': 'main', 'commits': [1],
                                   'author': {'login': 'dev'}, 'headRefOid': 'abcdef1234'}))


@ward('pr-ship-guard.sh', 'check', env={'YMIR_SMITH_IDENTITIES': 'smithbot'})
def _(r, planted):
    r.write('prs.json', json.dumps([{'number': 1, 'author': {'login': 'smithbot' if planted else 'dev'},
                                     'headRefName': 'b', 'url': 'u'}]))


@ward('private-guard.sh', 'check', 'note.md', repo_flag=False)
def _(r, planted):
    r.write('note.md', f"see {HOMEPATH if planted else 'the guide'}\n")


@ward('private-guard.py', 'check', 'note.md', repo_flag=False)
def _(r, planted):
    r.write('note.md', f"see {HOMEPATH if planted else 'the guide'}\n")


@ward('public-data-guard.sh')
def _(r, planted):
    r.write('a.txt', (SECRET if planted else 'nothing') + '\n')
    r.commit()


@ward('public-guard.sh', '--all')
def _(r, planted):
    r.write('a.txt', (SECRET if planted else 'nothing') + '\n')
    r.commit()


@ward('public-guard.py', '--tree')
def _(r, planted):
    r.write('a.txt', (SECRET if planted else 'nothing') + '\n')
    r.commit()


@ward('nda-guard.sh', 'check')
def _(r, planted):
    r.write('a.txt', f"for {COMPANY if planted else 'a client'}\n")
    r.commit()


@ward('nda-guard.py', 'tree')
def _(r, planted):
    r.write('a.txt', f"for {COMPANY if planted else 'a client'}\n")
    r.commit()


@ward('registers-guard.sh')
def _(r, planted):
    plant_judged(r, 'bin/gates/registers.sh')
    r.commit()


@ward('rules-compliance-guard.sh', 'check')
def _(r, planted):
    r.write('guide.md', '# A guide\n' + ('' if planted else '\n## CHANGE LOG\n'))
    r.commit()


@ward('rules-number-guard.sh', 'check')
def _(r, planted):
    r.write('RULES/01-a.md', 'x\n')
    r.write(f"RULES/{'01' if planted else '02'}-b.md", 'x\n')
    r.write('bin/keep', 'x\n')
    r.commit()


@ward('runtime-guard.sh', 'check')
def _(r, planted):
    r.write('left.log' if planted else 'left.md', 'x\n')


@ward('script-hardening-guard.sh', '--scan')
def _(r, planted):
    r.write('config/hardened-folders', 'bin/\n')
    r.script('bin/a.sh', 'set -e\nfalse' if planted else 'set -u\ntrue')
    r.commit()


@ward('secret-guard.sh', '--all')
def _(r, planted):
    r.write('a.txt', (SECRET if planted else 'nothing') + '\n')
    r.commit()


@ward('subsystem-docs-guard.sh', 'check')
def _(r, planted):
    r.write('.agents/assets/agents/subsystem-docs.md', 'map\n')
    r.write('AGENTS.md', 'x\n')
    plant_judged(r, 'bin/records/where.sh')
    r.commit()


@ward('unit-writer-guard.sh', 'check')
def _(r, planted):
    r.script('bin/a.sh', 'echo x >"$HOME/.config/systemd/user/x.service"' if planted else 'echo')
    r.commit()


@ward('vault-guard.sh', '--all', env={'YMIR_VAULT_GUARD_SRC': '{vault}'})
def _(r, planted):
    r.write('a.txt', VAULTED if planted else 'public words\n')
    r.commit()


@ward('weave-guard.sh', 'check')
def _(r, planted):
    plant_judged(r, 'bin/records/weave.sh')
    r.commit()


@ward('retired-path-guard.sh')
def _(r, planted):
    r.write('new.sh', ('cat hodd/' + 'life/x\n') if planted else 'echo\n')
    r.stage()


@ward('hypr-door-guard.sh', 'check')
def _(r, planted):
    r.script('bin/a.sh', ('hypr' + 'ctl dispatch workspace 1') if planted else 'echo')
    r.commit()


def build_world(tmp):
    """A fake home, a fake vault and a fake gh: no ward reads anything of the operator's."""
    home = tmp / 'home'
    for rel, text in {
        'hodd/identity/companies.yaml': f'companies:\n  - {{id: zorblax, name: "{COMPANY}"}}\n',
        'hodd/identity/collaborators.yaml': f'people:\n  - name: {PERSON}\n',
        'config/agents.yaml': '  worker: {harness: pi, model: "prov/m2"}\n',
    }.items():
        (home / rel).parent.mkdir(parents=True, exist_ok=True)
        (home / rel).write_text(text)
    vault = tmp / 'vault'
    vault.mkdir()
    (vault / 'sealed.txt').write_text(VAULTED)
    tools = tmp / 'tools'
    tools.mkdir()
    (tools / 'gh').write_text('#!/usr/bin/env bash\ncase "$1 $2" in\n  "repo view") echo o/r ;;\n'
                              '  "pr list") cat prs.json ;;\n  "pr view") cat pr.json ;;\nesac\n')
    (tools / 'gh').chmod(0o755)
    env = {k: v for k, v in os.environ.items()
           if not k.startswith(('GIT_', 'YMIR_', 'BROKK_', 'GH_', 'GITHUB_'))}
    env.update(YMIR_HOME=str(home), HOME=str(tmp / 'user'), PATH=f'{tools}:{env["PATH"]}',
               PYTHONUSERBASE=site.getuserbase(), GIT_AUTHOR_NAME='dev', GIT_COMMITTER_NAME='dev')
    (tmp / 'user').mkdir()
    (tmp / 'user' / '.gitconfig').write_text('[user]\n\temail = 1+dev@users.noreply.github.com\n')
    return env, vault


def run(name, args, env, cwd, door=None):
    exe = ['python3'] if name.endswith('.py') else ['bash']
    return subprocess.run(exe + [str(door or (GUARDS / name)), *args], cwd=cwd, env=env, capture_output=True,
                          text=True, errors='replace', timeout=120, stdin=subprocess.DEVNULL)


def main(only):
    failures = []
    present = {p.name for p in GUARDS.iterdir() if p.suffix in ('.sh', '.py')}
    for name in sorted(present - set(WARDS) - set(NOT_A_REPO)):
        failures.append(f'{name}: no planted/clean case here and no reason in NOT_A_REPO')
    tmp = Path(tempfile.mkdtemp(prefix='guards-judge-')).resolve()
    try:
        env, vault = build_world(tmp)
        outside = tmp / 'outside'
        outside.mkdir()
        fixtures = {}
        for dname, helper in CODE_HELPERS.items():
            if only and dname not in only:
                continue
            fixtures[dname] = build_code_fixture(tmp, dname, helper)
        for n, (name, (build, args, extra, repo_flag)) in enumerate(WARDS.items()):
            if only and name not in only:
                continue
            for planted in (True, False):
                label = 'planted' if planted else 'clean'
                # a numbered folder: some wards skip any path that carries their own file name
                repo = Repo(tmp / f'repo{n}-{label}', env)
                build(repo, planted)
                e = dict(env, **{k: v.format(repo=repo.path, vault=vault) for k, v in extra.items()})
                ways = [('run inside it', args, repo.path)]
                # --repo from elsewhere (private-guard judges the files it is named, so it has no such flag)
                if repo_flag:
                    ways.append(('--repo from elsewhere', ['--repo', str(repo.path), *args], outside))
                for widx, (way, a, cwd) in enumerate(ways):
                    door = fixtures.get(name)
                    mark = None
                    if door:
                        mark = tmp / f'mark-{n}-{label}-{widx}'
                        e = dict(e, MARK=str(mark), STUB_RC='1' if planted else '0')
                        if name == 'model-rows-guard.sh':
                            # the catalogue row decides the model verdict; the helper itself passes
                            e['STUB_RC'], e['STUB_MODEL'] = '0', ('m1' if planted else 'm2')
                    p = run(name, a, e, cwd, door=door)
                    good = p.returncode == 1 if planted else p.returncode == 0
                    note = ''
                    if good and mark is not None and mark.exists():
                        good, note = False, " — the JUDGED repo's own helper ran"
                    if good:
                        print(f'ok   {name}: {label}, {way}')
                    else:
                        tail = ' | '.join((p.stdout + p.stderr).strip().splitlines()[-4:])[:400]
                        failures.append(f'{name}: {label}, {way}: exit {p.returncode}{note} — {tail}')
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    for f in failures:
        print(f'FAIL {f}')
    print(f'guards-judge-their-repo: {len(WARDS)} ward(s), {len(failures)} failure(s)')
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
