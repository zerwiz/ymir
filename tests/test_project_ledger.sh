#!/usr/bin/env bash
# test_project_ledger.sh — the fleet's project ledger (projects.sh scan|claim|release|where|copies|disk|page|clean|
# import|digest|held). Fixtures only: a throwaway home, a bare origin, and one copy of every kind — pushed, unpushed,
# dirty, a merged worktree, a claimed worktree, a scratch clone, a confidential project, an unknown company and an
# archive drive. HOME, YMIR_HOME and the roots are fenced into $T; nothing real is read or written.
#   bash tests/test_project_ledger.sh
set -u
ROOT="$(realpath "$(dirname "${BASH_SOURCE[0]}")/..")"
P="$ROOT/bin/records/projects.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/ymir-ledger.XXXXXX")"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" YMIR_HOME="$T/ymirhome" YMIR_SEAT=seat-a COPIES_NO_SHIP=1 USER=tester
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$T/gitconfig"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
printf '[user]\n\tname = Test\n\temail = test@example.invalid\n[init]\n\tdefaultBranch = main\n' >"$GIT_CONFIG_GLOBAL"
mkdir -p "$HOME/CodeP" "$HOME/work" "$YMIR_HOME/hodd/identity" "$YMIR_HOME/hodd/data" "$T/drive"
export COPIES_ROOTS="$HOME/CodeP:5,$HOME/work:4,$HOME/.cache:3,$T/drive:3"
pass=0; fail=0
ok()  { if [ "$2" = 0 ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL: $1"; fi; }
py()  { python3 -c "import yaml,sys;d=yaml.safe_load(open('$YMIR_HOME/hodd/identity/project-copies/seat-a.yaml'));R={r['path']:r for r in d['copies']};$1"; }
real() { realpath "$1"; }
old()  { find "$1" -maxdepth 1 -exec touch -h -d "${2:-40} days ago" {} +; touch -d "${2:-40} days ago" "$1"/.git/index "$1"/.git/HEAD "$1"/.git/logs/HEAD 2>/dev/null; }

# a bare origin with main, and the primary clone of "alpha"
git init -q --bare "$T/origin.git"
git clone -q "$T/origin.git" "$HOME/CodeP/alpha" 2>/dev/null
A="$HOME/CodeP/alpha"
printf 'target/\n' >"$A/.gitignore"; echo one >"$A/a.txt"; git -C "$A" add .gitignore a.txt; git -C "$A" commit -qm first
git -C "$A" push -q origin main; git -C "$A" remote set-head origin main >/dev/null 2>&1
# a merged worktree (its branch is on main), a claimed worktree with unpushed work, a dirty worktree
git -C "$A" branch merged; git -C "$A" worktree add -q "$HOME/work/merged-wt" merged
git -C "$A" worktree add -q -b wip "$HOME/work/claimed-wt"; echo w >"$HOME/work/claimed-wt/w.txt"
git -C "$HOME/work/claimed-wt" add w.txt; git -C "$HOME/work/claimed-wt" commit -qm wip
git -C "$A" worktree add -q -b dirtyb "$HOME/work/dirty-wt"; echo d >"$HOME/work/dirty-wt/d.txt"; echo 'TOKEN=x' >"$HOME/work/dirty-wt/.env"
# build output in the primary (ignored by git)
mkdir -p "$A/target/debug"; head -c 200000 /dev/zero >"$A/target/debug/blob"; touch "$A/Cargo.toml"
# a scratch clone with unpushed commits, under a Cloudroom-style thread folder
mkdir -p "$HOME/work/thr_abc12345"; git clone -q "$T/origin.git" "$HOME/work/thr_abc12345/alpha" 2>/dev/null
echo s >"$HOME/work/thr_abc12345/alpha/s.txt"; git -C "$HOME/work/thr_abc12345/alpha" add s.txt
git -C "$HOME/work/thr_abc12345/alpha" commit -qm scratch; old "$HOME/work/thr_abc12345/alpha"
# a landed worktree made by an OPEN Cloudroom thread (the fake room-cli says it is not archived)
git -C "$A" branch roomb; git -C "$A" worktree add -q "$HOME/work/thr_open1234/proj" roomb
printf '#!/usr/bin/env bash\necho "{\\"thread\\":{\\"id\\":\\"$3\\",\\"archivedAt\\":null}}"\n' >"$T/room-cli"; chmod +x "$T/room-cli"
export COPIES_ROOM_CLI="$T/room-cli"
# a pushed, clean scratch clone, untouched for 40 days
git clone -q "$T/origin.git" "$HOME/work/old-scratch" 2>/dev/null; old "$HOME/work/old-scratch"
# a tool's cache clone of a remote no project names (an AUR-style build clone), pushed, idle and dirty
git init -q --bare "$T/aur.git"; git clone -q "$T/origin.git" "$T/seed" 2>/dev/null; git -C "$T/seed" push -q "$T/aur.git" main
mkdir -p "$HOME/.cache/yay"; git clone -q "$T/aur.git" "$HOME/.cache/yay/pkg" 2>/dev/null; echo b >"$HOME/.cache/yay/pkg/build.log"; old "$HOME/.cache/yay/pkg"
# a confidential project and a repository of no known company
git clone -q "$T/origin.git" "$HOME/CodeP/secretproj" 2>/dev/null
git -C "$HOME/CodeP/secretproj" remote set-url origin https://github.com/acme/secretproj.git; old "$HOME/CodeP/secretproj"
git init -q "$HOME/CodeP/stray"; git -C "$HOME/CodeP/stray" commit -q --allow-empty -m s
# the judge of #1157: a dirty copy of a confidential project, and a dirty copy of a project whose remote is public
echo leak >"$HOME/CodeP/secretproj/notes.txt"
git init -q --bare "$T/pub.git"; git -C "$T/seed" push -q "$T/pub.git" main
git clone -q "$T/pub.git" "$HOME/work/pubcopy" 2>/dev/null
f1="$(git -C "$HOME/work/pubcopy" ls-files | head -n1)"; echo changed >>"$HOME/work/pubcopy/$f1"; echo mine >"$HOME/work/pubcopy/untracked.txt"
old "$HOME/work/pubcopy"; old "$HOME/CodeP/secretproj"
# the judge of #1148 (round 5): only unpushed commits plus a held-back file — no temp-index commit may sweep it in
git clone -q "$T/pub.git" "$HOME/work/pubahead" 2>/dev/null
echo c >"$HOME/work/pubahead/committed-pub.txt"; git -C "$HOME/work/pubahead" add committed-pub.txt
git -C "$HOME/work/pubahead" commit -q -m ahead; echo u >"$HOME/work/pubahead/untracked-pub.txt"; old "$HOME/work/pubahead"
git clone -q "$T/origin.git" "$HOME/work/privahead" 2>/dev/null
echo c >"$HOME/work/privahead/committed-priv.txt"; git -C "$HOME/work/privahead" add committed-priv.txt
git -C "$HOME/work/privahead" commit -q -m ahead; echo 'TOKEN=x' >"$HOME/work/privahead/.env"; old "$HOME/work/privahead"
# the judge of #1148: a copy of a public project whose ONLY work is one untracked file. The rescue may carry nothing,
# so it must push no cleanup branch, ask for no pull request, and mark no rescue — and the copy must stay named.
git init -q --bare "$T/pubonly.git"; git -C "$T/seed" push -q "$T/pubonly.git" main
git clone -q "$T/pubonly.git" "$HOME/work/pubonly" 2>/dev/null
echo held >"$HOME/work/pubonly/untracked.txt"; old "$HOME/work/pubonly" 400
# an idle primary (pushed, clean, 40 days untouched) for the archive drive
git clone -q "$T/origin.git" "$HOME/CodeP/idle" 2>/dev/null; old "$HOME/CodeP/idle"
# a copy already on the drive
git clone -q "$T/origin.git" "$T/drive/seat-a/CodeP/beta" 2>/dev/null

cat >"$YMIR_HOME/hodd/identity/projects.yaml" <<E
projects:
- id: alpha
  name: Alpha
  realm: work
  company: acme-co
  delivery: operator-merges
  repo: $A
  clones: {seat-a: $A}
  git: {host: example.invalid, owner: x, repo: alpha, default_branch: main}
  remote: $T/origin.git
  handling: {visibility: {value: private, source: test}}
- id: pubproj
  name: Pub
  realm: work
  company: acme-co
  delivery: operator-merges
  git: {host: example.invalid, owner: x, repo: pubproj, default_branch: main}
  remote: $T/pub.git
  handling: {visibility: {value: public, source: test}}
- id: secretproj
  name: Secret
  realm: work
  company: acme-co
  secrecy: nda-vault
  git: {host: github.com, owner: acme, repo: secretproj, default_branch: main}
- id: pubonly
  name: PubOnly
  realm: work
  company: acme-co
  delivery: operator-merges
  git: {host: example.invalid, owner: x, repo: pubonly, default_branch: main}
  remote: $T/pubonly.git
  handling: {visibility: {value: public, source: test}}
E
printf 'companies:\n- id: acme-co\n  name: Acme\n' >"$YMIR_HOME/hodd/identity/companies.yaml"
printf 'idle_days: 21\nbuild_idle_days: 0\nrescue_quiet_hours: 0\narchive:\n  seat-a:\n    path: %s\n    min_free_gb: 0\n' "$T/drive" \
  >"$YMIR_HOME/hodd/identity/project-copies.yaml"

out="$(bash "$P" scan 2>&1)"; ok "scan runs ($out)" $?
F="$YMIR_HOME/hodd/identity/project-copies/seat-a.yaml"
[ -f "$F" ]; ok "the ledger is YAML in the identity shelf" $?
py "assert R['$(real "$A")']['kind']=='primary' and R['$(real "$A")']['project']=='alpha' and R['$(real "$A")']['company']=='acme-co'"; ok "primary clone: project and company" $?
py "assert R['$(real "$A")']['build_mb'] is not None and any(b['path']=='target' for b in R['$(real "$A")']['builds'])"; ok "build output measured" $?
py "r=R['$(real "$HOME/work/merged-wt")']; assert r['kind']=='worktree' and r['landed'] and r['state']=='safe-to-delete', r"; ok "merged worktree is safe to delete" $?
py "r=R['$(real "$HOME/work/claimed-wt")']; assert r['state']=='unpushed' and r['unpushed']==1, r"; ok "unpushed worktree counted" $?
py "r=R['$(real "$HOME/work/dirty-wt")']; assert r['state']=='dirty' and r['dirty']==2, r"; ok "dirty worktree counted" $?
py "r=R['$(real "$HOME/work/thr_abc12345/alpha")']; assert r['kind']=='scratch' and r['made_by']=='cloudroom:thr_abc12345' and r['state']=='unpushed', r"; ok "scratch clone: Cloudroom maker, unpushed" $?
py "r=R['$(real "$HOME/work/old-scratch")']; assert r['state']=='safe-to-delete', r"; ok "pushed idle scratch is safe to delete" $?
py "r=R['$(real "$HOME/CodeP/secretproj")']; assert r['confidential'] and r['remote'] is None and r['branch'] is None, r"; ok "confidential: id and path only" $?
py "r=R['$(real "$HOME/CodeP/stray")']; assert r['company']=='unknown' and 'company-unknown' in r['flags'], r"; ok "unknown company flagged, not guessed" $?
py "r=R['$(real "$HOME/CodeP/idle")']; assert r['state']=='idle', r"; ok "idle primary found" $?
py "r=R['$(real "$T/drive/seat-a/CodeP/beta")']; assert r['kind']=='archive' and r['state']=='archived', r"; ok "archive on the drive" $?

# claim and release
bash "$P" claim alpha --path "$HOME/work/claimed-wt" --by eindri:test-1 >/dev/null; ok "claim" $?
py "r=R['$(real "$HOME/work/claimed-wt")']; assert r['claim']['by']=='eindri:test-1' and r['state']=='claimed'"; ok "claimed state recorded" $?
bash "$P" claim alpha --path "$HOME/work/claimed-wt" --by someone-else >/dev/null 2>&1; [ $? = 1 ]; ok "a second holder is refused" $?
bash "$P" held "$HOME/work/claimed-wt" | grep -q "claimed by eindri:test-1"; ok "held names the claim" $?
bash "$P" scan >/dev/null; py "assert R['$(real "$HOME/work/claimed-wt")']['claim']['by']=='eindri:test-1'"; ok "a rescan keeps the claim" $?
bash "$P" release --path "$HOME/work/claimed-wt" >/dev/null 2>&1; [ $? = 1 ]; ok "release refused while unpushed" $?
git -C "$HOME/work/claimed-wt" push -q origin wip
bash "$P" release --path "$HOME/work/claimed-wt" >/dev/null; ok "release once pushed" $?
bash "$P" claim alpha --path "$HOME/work/claimed-wt" --by eindri:test-1 >/dev/null   # held again for the clean test

# views
bash "$P" where alpha | grep -q "claimed-wt"; ok "where lists every copy" $?
bash "$P" copies --company acme-co | grep -q "^acme-co"; ok "copies per company" $?
bash "$P" copies --company acme-co | grep -q "stray"; [ $? = 1 ]; ok "company filter leaves others out" $?
bash "$P" disk | grep -q "by company:"; ok "disk per machine and company" $?
bash "$P" page >/dev/null && grep -q "## unknown" "$YMIR_HOME/hodd/identity/project-copies/LEDGER.md" \
  && ! grep -q "secretproj.git" "$YMIR_HOME/hodd/identity/project-copies/LEDGER.md"; ok "page: per company, nothing confidential" $?
bash "$P" digest >"$T/digest"; [ $? = 3 ] && grep -q "unclaimed cop.* of registered projects" "$T/digest"; ok "digest speaks when work is unpushed" $?
grep -q "/tmp has" "$T/digest"; [ $? = 1 ]; ok "the disk law never judges /tmp" $?

# clean: dry run touches nothing
before="$(find "$HOME" | wc -l)"
bash "$P" clean >"$T/dry" 2>&1; ok "clean dry run" $?
[ "$before" = "$(find "$HOME" | wc -l)" ]; ok "dry run deletes nothing" $?
grep -q "would delete worktree $(real "$HOME/work/merged-wt")" "$T/dry"; ok "dry run names the merged worktree" $?
grep -q "would rescue.*dirty-wt" "$T/dry" && grep -q "held back: .env" "$T/dry"; ok "dry run plans the rescue and holds back .env" $?
grep -q "claimed-wt" "$T/dry"; [ $? = 1 ]; ok "a claimed copy is not in the plan" $?
grep -q "keep .*yay/pkg — unregistered" "$T/dry" && ! grep -q "would rescue.*yay/pkg" "$T/dry"; ok "an unregistered cache clone is never rescued or pushed" $?
python3 - "$ROOT/bin/records/project_copies.py" <<'P'; ok "a fresh landed worktree waits a quiet day" $?
import importlib.util, sys
spec = importlib.util.spec_from_file_location("pc", sys.argv[1]); pc = importlib.util.module_from_spec(spec); spec.loader.exec_module(pc)
pol = dict(pc.DEFAULT_POLICY, rescue_quiet_hours=24)
r = {"kind": "worktree", "landed": True, "last_touch": pc.iso(pc.now()), "company": "x", "project": "p"}
pc.judge(r, pol); assert r["state"] == "active", r
r["last_touch"] = "2020-01-01T00:00:00Z"; pc.judge(r, pol); assert r["state"] == "safe-to-delete", r
P
grep -q "keep .*thr_open1234/proj — its Cloudroom thread thr_open1234 is open" "$T/dry"; ok "an open Cloudroom thread's worktree is kept" $?
grep -q "keep .*secretproj — confidential (RULES/15)" "$T/dry" && ! grep -q "would rescue.*secretproj" "$T/dry"; ok "a confidential project's work is never rescued (judge of #1157)" $?
grep -q "would rescue.*pubcopy.*untracked.txt (untracked; the remote is not known private)" "$T/dry"; ok "a public remote gets no untracked file (judge of #1157)" $?
grep -q "keep .*pubonly — nothing to carry: untracked.txt (untracked; the remote is not known private) stays on disk" "$T/dry" \
  && ! grep -q "would rescue.*pubonly" "$T/dry"; ok "a rescue that would carry nothing is planned as nothing (judge of #1148)" $?
grep -q "keep .*secretproj — confidential" "$T/dry" && ! grep -q "would archive.*secretproj" "$T/dry"; ok "confidential is never archived to an unapproved drive" $?

# clean --apply (a fake gh records the PR it was asked for)
printf '#!/usr/bin/env bash\necho "$@" >>"%s/gh.log"; echo https://example.invalid/pr/1\n' "$T" >"$T/gh"; chmod +x "$T/gh"
export COPIES_GH="$T/gh"
bash "$P" clean --apply >"$T/apply" 2>&1; ok "clean --apply" $?
[ ! -d "$HOME/work/merged-wt" ]; ok "merged worktree removed" $?
[ ! -d "$HOME/work/old-scratch" ]; ok "pushed idle scratch removed" $?
[ -d "$HOME/work/claimed-wt" ]; ok "claimed worktree kept" $?
[ -d "$HOME/work/thr_open1234/proj" ]; ok "open thread's worktree kept on --apply" $?
git --git-dir="$T/origin.git" rev-parse -q --verify "refs/heads/cleanup/$(date -u +%F)-seat-a" >/dev/null \
  || git --git-dir="$T/origin.git" for-each-ref 'refs/heads/cleanup/*' | grep -q cleanup; ok "rescued work pushed to a cleanup branch" $?
git --git-dir="$T/origin.git" for-each-ref --format='%(refname)' 'refs/heads/cleanup/*' | while read -r ref; do
  git --git-dir="$T/origin.git" ls-tree -r --name-only "$ref"; done | grep -qx ".env"; [ $? = 1 ]; ok "no .env pushed" $?
[ -f "$HOME/work/dirty-wt/.env" ]; ok ".env left on disk" $?
[ "$(git -C "$HOME/work/dirty-wt" branch --show-current)" = dirtyb ] && [ -f "$HOME/work/dirty-wt/d.txt" ] \
  && GIT_OPTIONAL_LOCKS=0 git -C "$HOME/work/dirty-wt" status --porcelain | grep -q "d.txt"; ok "the rescued copy is untouched: same branch, same uncommitted files" $?
py "r=R['$(real "$HOME/work/dirty-wt")']; assert r['rescued']['branch'].startswith('cleanup/') and r['rescued']['sha']"; ok "the rescue is recorded" $?
git --git-dir="$T/origin.git" for-each-ref --format='%(refname)' 'refs/heads/cleanup/*' | grep -q -- "-seat-a"; ok "a private remote's rescue branch names the machine" $?
pref="refs/heads/$(py "print(R['$(real "$HOME/work/pubcopy")']['rescued']['branch'])")"
case "$pref" in refs/heads/cleanup/*seat-a*) false ;; refs/heads/cleanup/2*) true ;; *) false ;; esac; ok "a public remote's rescue branch names no machine ($pref)" $?
! git --git-dir="$T/pub.git" log -1 --format=%B "$pref" | grep -q "seat-a"; ok "a public remote's rescue commit names no machine" $?
git --git-dir="$T/pub.git" ls-tree -r --name-only "$pref" | grep -qx "untracked.txt"; [ $? = 1 ]; ok "no untracked file pushed to a public remote" $?
git --git-dir="$T/pub.git" diff --quiet main "$pref" -- "$f1"; [ $? = 1 ]; ok "the tracked change still reaches the public remote" $?
[ -f "$HOME/work/pubcopy/untracked.txt" ] && [ -f "$HOME/CodeP/secretproj/notes.txt" ]; ok "held-back and confidential work stays on disk" $?
pubtree="$(git --git-dir="$T/pub.git" for-each-ref --format='%(refname)' 'refs/heads/cleanup/*' | while read -r ref; do git --git-dir="$T/pub.git" ls-tree -r --name-only "$ref"; done)"
printf '%s\n' "$pubtree" | grep -qx committed-pub.txt && ! printf '%s\n' "$pubtree" | grep -qx untracked-pub.txt
ok "public: the unpushed commit is rescued, the untracked file is not swept in (judge of #1148)" $?
privtree="$(git --git-dir="$T/origin.git" for-each-ref --format='%(refname)' 'refs/heads/cleanup/*' | while read -r ref; do git --git-dir="$T/origin.git" ls-tree -r --name-only "$ref"; done)"
printf '%s\n' "$privtree" | grep -qx committed-priv.txt && ! printf '%s\n' "$privtree" | grep -qx .env
ok "private: the unpushed commit is rescued beside a held-back .env, and .env is not pushed (judge of #1148)" $?
bash "$P" clean >"$T/again"; grep -q "keep .*dirty-wt — its work was rescued" "$T/again"; ok "a rescued copy is not rescued twice" $?
git --git-dir="$T/pubonly.git" for-each-ref 'refs/heads/cleanup/*' | grep -q .; [ $? = 1 ] \
  && [ -z "$(git --git-dir="$T/pubonly.git" for-each-ref --format='%(refname)' refs/heads/cleanup)" ]; ok "a rescue that carried nothing pushed no cleanup branch (judge of #1148)" $?
py "r=R['$(real "$HOME/work/pubonly")']; assert 'rescued' not in r and r['held_back']['count']==1 and 'untracked.txt' in r['held_back']['files'][0], r"; ok "a rescue that carried nothing marks no rescue and records what it held back (judge of #1148)" $?
grep -q "keep .*pubonly — nothing to carry" "$T/again"; ok "the next clean's plan still names the copy whose work is only on disk (judge of #1148)" $?
bash "$P" digest >"$T/digest2"; [ $? = 3 ] && grep -q "pubonly" "$T/digest2"; ok "the digest still names the copy whose work is only on disk (judge of #1148)" $?
[ ! -d "$A/target" ]; ok "idle build output cleared" $?
[ ! -d "$HOME/CodeP/idle" ] && [ -d "$T/drive/seat-a/CodeP/idle/.git" ]; ok "idle primary archived to the drive, verified" $?
[ -d "$HOME/CodeP/secretproj" ]; ok "confidential project not moved" $?
[ -f "$HOME/.cache/yay/pkg/build.log" ]; ok "the cache clone is untouched" $?
git --git-dir="$T/aur.git" for-each-ref 'refs/heads/cleanup/*' | grep -q .; [ $? = 1 ]; ok "nothing was pushed to a foreign remote" $?
py "assert any(h['event']=='archived' for h in d['history']) and any(h['event']=='deleted' for h in d['history'])"; ok "history records the acts" $?
py "r=R['$(real "$T/drive/seat-a/CodeP/idle")']; assert r['kind']=='archive'"; ok "archive path recorded" $?

# import a clean-up manifest and a rescue log
mkdir -p "$T/m"
printf 'moved_at\tname\tsize\tlast_commit\tbranch\tremote\tpushed\tdirty_files\tpr\tmerged\twent_to\tverified\n2026-12-13T10:00:00Z\tgamma\t1.5G\t2026-11-01\tmain\tgit@github.com:acme/secretproj.git\tno(2 unpushed)\t0\thttps://github.com/acme/secretproj/pull/7\tyes\t%s/m/gamma\trsync-c\n2026-12-13T10:01:00Z\tPlain Folder\t10M\tno-git\t-\tnone\tno-git\t-\t-\t-\t%s/m/Plain Folder\trsync-c\n2026-12-13T10:02:00Z\tsecdel\t2G\t2026-11-01\tmain\tgit@github.com:acme/secretproj.git\tno(1 unpushed)\t0\thttps://github.com/acme/secretproj/pull/8\tyes\tmerged into github.com/acme/secretproj\t-\n' "$T" "$T" >"$T/m/MANIFEST.tsv"
printf 'when\taction\tpath\tsize\trepo\tbranch\treason\n2026-12-13T09:00Z\tremoved\t/x/wt\t2G\tacme/secretproj\tfeat/secret-name\tmerged\n2026-12-13T09:05Z\tmoved\t/x/work/foo\t1G\tz/foo\tmain\tidle\n\t-> /d/rescue/foo\n' >"$T/m/log.tsv"
bash "$P" import "$T/m/MANIFEST.tsv" "$T/m/log.tsv" >/dev/null; ok "import manifests" $?
py "r=R['$T/m/gamma']; assert r['kind']=='archive' and r['unpushed']==2 and r['project']=='secretproj' and r['remote'] is None"; ok "manifest row: archive, unpushed, confidential kept by id" $?
py "r=R['$T/m/gamma']; assert 'pr' not in r and 'merged' not in r, r"; ok "a confidential archive row keeps no pull request (judge item 6)" $?
py "e=[h for h in d['history'] if h.get('event')=='deleted' and h.get('path')=='~/CodeP/secdel']; assert e and not ({'pr','merged','why'} & set(e[0])), e"; ok "a confidential deletion event keeps no pr, no merged, no why (judge item 6)" $?
py "assert '/d/rescue/foo/tree' in R"; ok "moved tree recorded" $?
py "r=R['$T/m/Plain Folder']; assert r['no_git'] and r['last_commit'] is None and 'pr' not in r"; ok "a non-git folder from the manifest is recorded as such" $?
py "assert not any(h.get('branch')=='feat/secret-name' for h in d['history'])"; ok "confidential history carries no branch" $?
bash "$P" import "$T/m/MANIFEST.tsv" >/dev/null; py "assert sum(1 for p in R if p.endswith('/gamma'))==1"; ok "import is idempotent" $?
# the final shapes: a row deleted because GitHub holds it, a row from another machine, a log with the destination inline
printf 'moved_at\tname\tsize\tlast_commit\tbranch\tremote\tpushed\tdirty_files\tpr\tmerged\twent_to\tverified\n2026-12-13T11:00:00Z\tdelta\t1M\t2026-11-01\tmain\thttps://github.com/acme/secretproj.git\tyes\t0\t-\t-\tdeleted (fully on GitHub)\t-\n2026-12-13T11:01:00Z\tseat-b:eps\t2M\t2026-11-01\tmain\tnone\tno-remote\t0\t-\t-\t%s/m/_seat-b/eps\trsync-c\n' "$T" >"$T/m/M2.tsv"
printf 'when\taction\tpath\tsize\trepo\tbranch\treason\n2026-12-13T12:00Z\tmoved\tseat-b:~/work/x\t1M\t-\t-\tscratch -> %s/m/seat-b-work_x (rsync -c verified)\n' "$T" >"$T/m/log-b.tsv"
bash "$P" import "$T/m/M2.tsv" >/dev/null; ok "import the final manifest" $?
py "assert not any(p.endswith('/delta') for p in R) and any(h.get('event')=='deleted' and h.get('path')=='~/CodeP/delta' for h in d['history'])"; ok "a row deleted for GitHub is history, not a copy" $?
py "r=R['$T/m/_seat-b/eps']; assert r['archived_from']=='seat-b:~/CodeP/eps'"; ok "a row from another machine keeps its origin" $?
bash "$P" import "$T/m/log-b.tsv" --machine seat-b --archive-on seat-a >/dev/null; ok "import a log for another machine" $?
py "assert '$T/m/seat-b-work_x' in R"; ok "its moved copy is filed on the drive's machine" $?
python3 -c "import yaml;d=yaml.safe_load(open('$YMIR_HOME/hodd/identity/project-copies/seat-b.yaml'));assert any(h.get('dest')=='$T/m/seat-b-work_x' for h in d['history'])"; ok "its event is in the other machine's history" $?

# reap honours the ledger
git -C "$A" worktree add -q "$HOME/work/held-merged" merged 2>/dev/null || git -C "$A" worktree add -q -b merged2 "$HOME/work/held-merged" main
bash "$P" claim alpha --path "$HOME/work/held-merged" --by person:t >/dev/null
bash "$P" reap alpha | grep -q "keep  $(real "$HOME/work/held-merged") — claimed by person:t"; ok "reap keeps a ledger claim" $?

# the schema covers the ledger
python3 - "$ROOT/config/projects.schema.json" "$F" <<'E'; ok "the ledger validates against the schema" $?
import json, sys, yaml
try:
    import jsonschema
except ImportError:
    sys.exit(0)
s = json.load(open(sys.argv[1]))
doc = yaml.safe_load(open(sys.argv[2]))
jsonschema.validate(doc, {"$ref": "#/$defs/copies_ledger", "$defs": s["$defs"]})
E

# ── the judge's rework items (PR 1148, round 2) ─────────────────────────────────────────────────
# item 5: `ionice` is Linux-only, so both places that lower the scan's priority must guard it.
python3 - "$ROOT/bin/records/project_copies.py" <<'P'; ok "REMOTE_CMD guards ionice and prefers the seat's build-nice.sh" $?
import importlib.util, re, sys
spec = importlib.util.spec_from_file_location("pc", sys.argv[1]); pc = importlib.util.module_from_spec(spec); spec.loader.exec_module(pc)
c = pc.REMOTE_CMD
assert "build-nice.sh" in c, c
assert c.count("ionice") == 2, c                                   # the guard, and the one call it guards
assert re.search(r"command -v ionice[^;]*; then exec nice -n 19 ionice -c3", c), c
assert "else exec nice -n 19" in c, c                              # a road that needs no ionice at all
P
# a PATH with bash/grep/nice and NO ionice is the macOS seat: the remote scan must still answer
mkdir -p "$T/nopath" "$T/seat/ymir/bin/records"
for t in bash sh grep nice cat; do ln -sf "$(command -v "$t")" "$T/nopath/$t"; done
cat >"$T/seat/ymir/bin/records/projects.sh" <<'E'
#!/usr/bin/env bash
# project_copies   (the fleet scan looks for this word in the seat's door)
printf '%s' '{"seat": "no-ionice"}'
E
chmod +x "$T/seat/ymir/bin/records/projects.sh"
cmd="$(python3 - "$ROOT/bin/records/project_copies.py" <<'P'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("pc", sys.argv[1]); pc = importlib.util.module_from_spec(spec); spec.loader.exec_module(pc)
print(pc.remote_cmd(False))
P
)"
out="$(env -i HOME="$T/seat" PATH="$T/nopath" "$(command -v bash)" -lc "$cmd" 2>/dev/null)"
[ "$out" = '{"seat": "no-ionice"}' ]; ok "the remote scan still answers on a seat with no ionice" $?
# the judge of #1148 (round 3): REMOTE_CMD.format() raised on the shell braces, so scan --fleet crashed
# before any seat. Drive scan_remote() itself through a stub ssh that runs the command on the stub seat.
cat >"$T/stub-ssh" <<E
#!/usr/bin/env bash
exec env -i HOME="$T/seat" PATH="$T/nopath" "$(command -v bash)" -c "\${@: -1}"
E
chmod +x "$T/stub-ssh"
COPIES_SSH="$T/stub-ssh" python3 - "$ROOT/bin/records/project_copies.py" <<'P'; ok "scan_remote() itself reaches a seat (no format() crash on the shell braces)" $?
import importlib.util, sys
spec = importlib.util.spec_from_file_location("pc", sys.argv[1]); pc = importlib.util.module_from_spec(spec); spec.loader.exec_module(pc)
for sizes in (False, True):
    doc, why = pc.scan_remote("seatx", "somehost", sizes)
    assert why == "ok" and doc == {"seat": "no-ionice"}, (sizes, doc, why)
assert "--sizes" in pc.remote_cmd(True) and "{extra}" not in pc.remote_cmd(False)
P
lowfn="$(sed -n '/^low() {/,/^}/p' "$ROOT/bin/time/nornir-job-project-ledger.sh")"
[ -n "$lowfn" ]; ok "the daily round's low() is found" $?
out="$(env -i ROOT="$T/seat" PATH="$T/nopath" "$(command -v bash)" -c "$lowfn; low bash -c 'echo ran-low'" 2>/dev/null)"
[ "$out" = "ran-low" ]; ok "the daily round's low() runs where ionice is absent" $?

# item 1: a copy with a `fork` remote that sorts BEFORE `origin` — the rescue must still go to origin
# (the registered remote), never to the alphabetically first name `git remote` prints.
git init -q --bare "$T/fork.git"
git clone -q "$T/origin.git" "$HOME/work/tworemote" 2>/dev/null
git -C "$HOME/work/tworemote" remote add aaa "$T/fork.git"
echo t >"$HOME/work/tworemote/t.txt"; git -C "$HOME/work/tworemote" add t.txt
git -C "$HOME/work/tworemote" commit -qm two-remote; old "$HOME/work/tworemote"
python3 - "$ROOT/bin/records/project_copies.py" "$HOME/work/tworemote" "$T/origin.git" <<'P'; ok "the rescue's remote is the registered one, not the first listed" $?
import importlib.util, sys
spec = importlib.util.spec_from_file_location("pc", sys.argv[1]); pc = importlib.util.module_from_spec(spec); spec.loader.exec_module(pc)
reg = {"id": "alpha", "remote": sys.argv[3], "git": {"host": "example.invalid", "owner": "x", "repo": "alpha"}}
name, url = pc.push_remote(sys.argv[2], reg)
assert name == "origin" and url.endswith("origin.git"), (name, url)
name, url = pc.push_remote(sys.argv[2], {"id": "other", "git": {"host": "example.invalid", "owner": "y", "repo": "other"}})
assert name == "", (name, url)                                   # no registered match: no push at all
P

# item 3: a COMMITTED .env holding a GitHub token — the rescue must refuse to push it.
git clone -q "$T/origin.git" "$HOME/work/leaky" 2>/dev/null
printf 'TOKEN=%s\n' 'ghp_AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' >"$HOME/work/leaky/.env"
git -C "$HOME/work/leaky" add -f .env; git -C "$HOME/work/leaky" commit -qm leaky; old "$HOME/work/leaky"

# item 2: a repository whose linked worktree lives OUTSIDE it, holding a detached commit nobody pushed
git init -q --bare "$T/two.git"
git clone -q "$T/two.git" "$HOME/work/host2" 2>/dev/null
git -C "$HOME/work/host2" commit -q --allow-empty -m base; git -C "$HOME/work/host2" push -q origin main
git -C "$HOME/work/host2" remote set-head origin main >/dev/null 2>&1
git -C "$HOME/work/host2" worktree add -q --detach "$T/outside-wt" HEAD
echo d >"$T/outside-wt/det.txt"; git -C "$T/outside-wt" add det.txt
git -C "$T/outside-wt" commit -qm detached-work; old "$HOME/work/host2"

bash "$P" scan >/dev/null 2>&1
py "r=R['$(real "$HOME/work/host2")']; assert r['unpushed']>=1 and '$T/outside-wt' in (r.get('worktrees') or []) and r['state']!='safe-to-delete', r"; ok "a linked worktree's detached commit counts as the repository's unpushed work" $?
python3 - "$ROOT/bin/records/project_copies.py" "$HOME/work/host2" "$T/outside-wt" <<'P'; ok "a repository with a linked worktree is never rmtree'd" $?
import importlib.util, os, sys
spec = importlib.util.spec_from_file_location("pc", sys.argv[1]); pc = importlib.util.module_from_spec(spec); spec.loader.exec_module(pc)
out = []
assert pc.remove_copy({"path": sys.argv[2], "kind": "primary"}, out) is False, out
assert "linked worktree" in " ".join(out), out
assert os.path.isdir(sys.argv[2]) and os.path.isfile(os.path.join(sys.argv[3], "det.txt")), out
P

# one clean --apply proves all three end to end: origin gets the branch, the fork gets nothing,
# the committed secret is refused, and the repository holding the outside worktree survives.
bash "$P" clean --apply >"$T/apply2" 2>&1; ok "clean --apply over the new fixtures" $?
git --git-dir="$T/fork.git" for-each-ref --format='%(refname)' refs/heads | grep -q .; [ $? = 1 ]; ok "nothing was pushed to the fork" $?
git --git-dir="$T/origin.git" for-each-ref --format='%(refname)' 'refs/heads/cleanup/*' | while read -r ref; do
  git --git-dir="$T/origin.git" ls-tree -r --name-only "$ref"; done | grep -qx "t.txt"; ok "the rescue landed on the registered remote" $?
grep -q "REFUSED to push committed work" "$T/apply2" && grep -q "secret-shaped name" "$T/apply2"; ok "a committed secret is refused, not pushed" $?
git --git-dir="$T/origin.git" grep -q 'ghp_AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' \
  $(git --git-dir="$T/origin.git" for-each-ref --format='%(refname)' 'refs/heads/cleanup/*') 2>/dev/null
[ $? = 1 ]; ok "no committed token reached the remote" $?
[ -f "$HOME/work/leaky/.env" ] && [ -d "$T/outside-wt" ]; ok "the refused and the kept copies are still on disk" $?
[ "$(git -C "$T/outside-wt" log -1 --format=%s)" = detached-work ]; ok "the outside worktree's detached commit survived the clean" $?

echo "project ledger: $pass passed, $fail failed"
[ "$fail" = 0 ]
