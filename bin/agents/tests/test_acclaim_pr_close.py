#!/usr/bin/env python3
"""A close names its PR, and the PR is its evidence (2026-12-11).

`ymir_errand close` ran `eindri-acclaim.sh <id> --terminal done --line <note>` and nothing more: a line
with no pull request ended rc 3, a line with one but no --evidence ended rc 5 (unproven), so a close
never recorded `done`. With `--pr <url>` (or `--pr auto`, the PR of the errand's branch) the line carries the
PR and `gh pr view` finding it OPEN or MERGED is the evidence. This runs the real door against a fake `gh`.

  python3 bin/agents/tests/test_acclaim_pr_close.py
"""
import os, re, shutil, subprocess, sys, tempfile
from pathlib import Path

if sys.argv[1:2] in (['-h'], ['--help']):
    print(__doc__)
    raise SystemExit(0)

ROOT = Path(__file__).resolve().parents[3]
DOOR = ROOT / 'bin' / 'agents' / 'eindri-acclaim.sh'
OPEN_PR = 'https://github.com/acme/widget/pull/7'
CLOSED_PR = 'https://github.com/acme/widget/pull/8'
MISSING_PR = 'https://github.com/acme/widget/pull/9'

passed = failed = 0


def check(ok, what, detail=''):
    global passed, failed
    if ok:
        passed += 1
        print(f'  PASS {what}')
    else:
        failed += 1
        print(f'  FAIL {what}\n       {detail}')


def git(repo, *a):
    subprocess.run(['git', '-C', str(repo), '-c', 'user.email=a@example.org', '-c', 'user.name=ada', *a],
                   check=True, capture_output=True)


tmp = Path(tempfile.mkdtemp(prefix='acclaim-pr-'))
try:
    state, repo, tools = tmp / 'state', tmp / 'repo', tmp / 'tools'
    for d in (state, repo, tools):
        d.mkdir()
    git(repo, 'init', '-q', '-b', 'main')
    git(repo, 'commit', '-q', '--allow-empty', '-m', 'base')
    git(repo, 'checkout', '-q', '-b', 'eindri/has-pr')
    git(repo, 'commit', '-q', '--allow-empty', '-m', 'work')
    git(repo, 'checkout', '-q', '-b', 'eindri/no-pr')
    git(repo, 'checkout', '-q', 'eindri/has-pr')

    gh = tools / 'gh'
    gh.write_text(f'''#!/usr/bin/env bash
case "$1 $2" in
  "pr view")
    case "$3" in
      {OPEN_PR}) echo "OPEN {OPEN_PR}" ;;
      {CLOSED_PR}) echo "CLOSED {CLOSED_PR}" ;;
      *) echo "no pull request found" >&2; exit 1 ;;
    esac ;;
  "pr list") [ "$4" = eindri/has-pr ] && echo "{OPEN_PR}" ;;
  "pr checks") exit 0 ;;
esac
exit 0
''')
    gh.chmod(0o755)
    allow = tmp / 'idclean'
    allow.write_text('#!/usr/bin/env bash\necho "pr-identity-guard: OK"\n')
    allow.chmod(0o755)

    env = {k: v for k, v in os.environ.items() if not k.startswith(('GIT_', 'BROKK_', 'YMIR_', 'VEIL_'))}
    env.update(BROKK_STATE_OVERRIDE=str(state), YMIR_AUTO_REVIEW='off', YMIR_NO_INJECT='1', YMIR_REPLY_AUTO='0',
               YMIR_ACCLAIM_WELL=str(tmp / 'no-well'), VEIL_TELL_DOOR=str(tmp / 'none'), VEIL_PANE_DOOR=str(tmp / 'none'),
               VEIL_REPLY_DOOR=str(tmp / 'none'), VEIL_PR_IDENTITY_DOOR=str(allow), PATH=f'{tools}:{env["PATH"]}')

    def errand(name, branch='eindri/has-pr'):
        (state / f'{name}.meta').write_text(f'mode=direct-PR\nworktree={repo}\n')
        git(repo, 'checkout', '-q', branch)

    def close(name, *args, branch='eindri/has-pr'):
        errand(name, branch)
        p = subprocess.run(['bash', str(DOOR), name, '--terminal', 'done', *args], cwd=repo, env=env,
                           capture_output=True, text=True, timeout=120, stdin=subprocess.DEVNULL)
        status = (state / f'{name}.status')
        last = status.read_text().strip().splitlines()[-1] if status.exists() else ''
        shelf = state / 'eindri-reports' / f'{name}.md'
        return p, last, shelf.read_text() if shelf.exists() else ''

    print('test_acclaim_pr_close')

    p, last, _ = close('old-way', '--line', 'fixed the door')
    check(p.returncode == 3, 'the old close (a note, no PR) is refused, rc 3', f'rc={p.returncode} {p.stderr[-200:]}')

    p, last, shelf = close('with-pr', '--line', 'fixed the door', '--pr', OPEN_PR)
    check(p.returncode == 0 and last.startswith('done: ') and OPEN_PR in last, 'a close with --pr records done, with the PR in the line',
          f'rc={p.returncode} last={last!r} {p.stderr[-200:]}')
    check('## Evidence' in shelf and f'OPEN {OPEN_PR}' in shelf, 'the shelf files the PR as the evidence, with its state', shelf[:400])
    check('## Record' in shelf, 'the record is written beside it')
    wake = (state / '.wake-queue').read_text() if (state / '.wake-queue').exists() else ''
    check('eindri with-pr ' in wake and 'UNPROVEN' not in wake.split('eindri with-pr ', 1)[-1].split('\n')[0],
          'the wake says reported, not UNPROVEN', wake[-300:])

    # plan 410 A2: a refused push the branch never recovered from opens the report's first line
    (state / 'landing' / 'refused').mkdir(parents=True, exist_ok=True)
    (state / 'landing' / 'refused' / 'refused-one.json').write_text(
        '{"errand": "refused-one", "branch": "eindri/has-pr", "repo": "%s", "why": "pre-push: branch-guard refused", "ts": 1}\n' % repo)
    p, last, shelf = close('refused-one', '--line', 'fixed the door', '--pr', OPEN_PR)
    first = shelf.split('\n', 1)[0]
    check('PUSH REFUSED: eindri/has-pr' in first and 'fixed the door' in first,
          'a refused push opens the report\'s first line, with the branch', f'first={first!r} {p.stderr[-200:]}')
    p, last, shelf = close('not-refused', '--line', 'fixed the door', '--pr', OPEN_PR)
    check('PUSH REFUSED' not in shelf, 'an errand with no refusal is not marked', shelf[:200])

    p, last, shelf = close('auto', '--line', 'fixed the door', '--pr', 'auto')
    check(p.returncode == 0 and last.startswith('done: ') and OPEN_PR in last, '--pr auto finds the PR of the errand\'s branch',
          f'rc={p.returncode} last={last!r} {p.stderr[-200:]}')

    # The line already names the pull request: --pr auto must take that url as the PR, not clear it.
    # Cleared, the act had no evidence and ended unproven (rc 5) though a real PR sat in the line.
    p, last, shelf = close('auto-inline', '--line', f'fixed the door — {OPEN_PR}', '--pr', 'auto')
    check(p.returncode == 0 and last.startswith('done: ') and OPEN_PR in last, '--pr auto keeps a PR url already in the line',
          f'rc={p.returncode} last={last!r} {p.stderr[-200:]}')
    check(f'OPEN {OPEN_PR}' in shelf, 'the inline PR is weighed as the evidence', shelf[:400])

    p, last, shelf = close('no-words', '--pr', OPEN_PR)
    check(p.returncode == 0 and last.startswith('done: closed no-words') and (state / 'eindri-reports' / 'no-words.md').exists(),
          'a close with a PR and no words still files a durable record', f'rc={p.returncode} last={last!r}')

    p, last, shelf = close('closed-pr', '--line', 'fixed the door', '--pr', CLOSED_PR)
    check(p.returncode == 5 and last.startswith('unproven: '), 'a PR that is closed and unmerged proves nothing: unproven, rc 5',
          f'rc={p.returncode} last={last!r}')

    p, last, shelf = close('ghost-pr', '--line', 'fixed the door', '--pr', MISSING_PR)
    check(p.returncode == 5 and last.startswith('unproven: '), 'a PR gh cannot find proves nothing: unproven, rc 5',
          f'rc={p.returncode} last={last!r}')

    p, last, shelf = close('no-branch-pr', '--line', 'fixed the door', '--pr', 'auto', branch='eindri/no-pr')
    check(p.returncode == 3, '--pr auto on a branch with no PR still refuses, rc 3', f'rc={p.returncode} {p.stderr[-200:]}')

    p, last, shelf = close('bad-url', '--line', 'x', '--pr', 'not-a-url')
    check(p.returncode == 2, 'a --pr that is no pull request url is a usage error, rc 2', f'rc={p.returncode}')

    errand('gave-up')
    p = subprocess.run(['bash', str(DOOR), 'gave-up', '--terminal', 'failed', '--line', 'could not reproduce'], cwd=repo, env=env,
                       capture_output=True, text=True, timeout=120, stdin=subprocess.DEVNULL)
    check(p.returncode == 0 and (state / 'gave-up.status').read_text().strip().startswith('failed: '),
          'a failed close needs no PR and records failed', f'rc={p.returncode} {p.stderr[-200:]}')

    # every closer hands the PR over: the pi door, the mcp door, the opencode plugin, the codex tool
    git(repo, 'checkout', '-q', 'main')
    git_show = subprocess.run(['git', '-C', str(ROOT), 'show', ':.pi/extensions/eindri.ts'], capture_output=True, text=True)
    closers = {
        '.pi/extensions/eindri.ts': git_show.stdout,
        'bin/mcp/ymir-mcp.py': (ROOT / 'bin/mcp/ymir-mcp.py').read_text(),
        '.agents/harness/opencode/plugins/ymir-tools.ts': (ROOT / '.agents/harness/opencode/plugins/ymir-tools.ts').read_text(),
        '.agents/harness/codex/tools.mjs': (ROOT / '.agents/harness/codex/tools.mjs').read_text(),
    }
    for path, text in closers.items():
        check(bool(re.search(r'eindri-acclaim\.sh', text)) and '"--pr"' in text and '"auto"' in text,
              f'{path} closes through eindri-acclaim.sh with --pr', 'no --pr / auto in the closer')
finally:
    shutil.rmtree(tmp, ignore_errors=True)

print(f'test_acclaim_pr_close: {passed} passed, {failed} failed')
sys.exit(1 if failed else 0)
