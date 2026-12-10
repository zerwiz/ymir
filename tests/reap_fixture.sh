# reap_fixture.sh — sourced by the reap tests: a throwaway origin and clone with one of every kind of
# worktree and branch. Everything lives under $T; HOME and YMIR_HOME are fenced into it.
T="$(mktemp -d "${TMPDIR:-/tmp}/reap-test.XXXXXX")"
export HOME="$T/userhome" YMIR_HOME="$T/ymirhome" XDG_CONFIG_HOME="$T/userhome/.config" XDG_STATE_HOME="$T/userhome/.state"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$T/gitconfig"
unset YMIR_HOARD YMIR_DATA_DIR YMIR_STATE_DIR BROKK_STATE_OVERRIDE BROKK_MACHINE_STATE_DIR BROKK_HELM_STATE GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
mkdir -p "$HOME" "$YMIR_HOME/hodd/data" "$YMIR_HOME/state"
printf '[user]\n\tname = Test\n\temail = test@example.invalid\n[init]\n\tdefaultBranch = main\n' >"$GIT_CONFIG_GLOBAL"

FAILS=0
ok()   { printf '  ok    %s\n' "$1"; }
bad()  { printf '  FAIL  %s\n' "$1"; FAILS=$((FAILS + 1)); }
check() { local what=$1; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi; }
refuse() { local what=$1; shift; if "$@" >/dev/null 2>&1; then bad "$what"; else ok "$what"; fi; }

commit() {  # <dir> <file> <message>
  printf '%s\n' "$3" >"$1/$2"; git -C "$1" add "$2"; git -C "$1" commit -qm "$3"
}

make_repo() {  # sets R (the clone) and O (the bare origin)
  O="$T/origin.git"; R="$T/proj"
  git init -q --bare "$O"
  git clone -q "$O" "$R" 2>/dev/null
  printf '.yggdrasil/\n' >"$R/.gitignore"; git -C "$R" add .gitignore
  commit "$R" a.txt "first"
  git -C "$R" push -q origin main
  # merged, pushed, with a clean worktree and a remote twin
  git -C "$R" branch merged-pushed; git -C "$R" push -q origin merged-pushed
  git -C "$R" worktree add -q "$R/.yggdrasil/clean" merged-pushed
  # merged, but its worktree is dirty
  git -C "$R" branch merged-dirty
  git -C "$R" worktree add -q "$R/.yggdrasil/dirty" merged-dirty
  printf 'unsaved\n' >"$R/.yggdrasil/dirty/unsaved.txt"
  # unmerged, in a clean worktree
  git -C "$R" worktree add -q -b owed "$R/.yggdrasil/owed" main
  commit "$R/.yggdrasil/owed" owed.txt "owed work"
  # unmerged, pushed, not checked out: a duplicate locally, kept on origin
  git -C "$R" switch -q -c dup; commit "$R" dup.txt "dup work"; git -C "$R" push -q origin dup
  # local-only and unmerged: the only copy
  git -C "$R" switch -q -c only-here main; commit "$R" only.txt "the | only copy"
  # pushed, then a further commit that is only here
  git -C "$R" switch -q -c ahead main; commit "$R" ahead.txt "pushed part"; git -C "$R" push -q origin ahead
  commit "$R" ahead2.txt "unpushed part"
  # local-only but merged
  git -C "$R" switch -q main
  git -C "$R" branch merged-local
  # merged and only on origin
  git -C "$R" push -q origin main:remote-merged
  git -C "$R" fetch -q origin
}

has_branch() { git -C "$R" rev-parse -q --verify "refs/heads/$1"; }
on_origin()  { git -C "$O" rev-parse -q --verify "refs/heads/$1"; }
snapshot()   { git -C "$R" for-each-ref refs/heads; git -C "$O" for-each-ref refs/heads; git -C "$R" worktree list; }
