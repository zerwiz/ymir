# The project ledger — every copy of every project, on every machine

## What it is

Agents make clones, worktrees and scratch copies all the time, and leave build output behind. Without a record,
nobody can say which copies are pushed, merged, in use or safe to delete. The project ledger is that record.

It lives in your home's registry shelf, next to the project registry:

| File | Who writes it | What it holds |
|---|---|---|
| `hodd/identity/project-copies/<machine>.yaml` | `projects.sh scan` on that machine | every copy: path, kind, branch, ahead and behind, unpushed commits, uncommitted files, size with build output, last commit, last touch, who made it, its claim and its state; plus an append-only history |
| `hodd/identity/project-copies.yaml` | you, by hand | the roots to search, the external drive per machine, and the day counts |
| `hodd/identity/project-copies/LEDGER.md` | `projects.sh page` | one page for people, grouped by company |

The shapes are in `config/projects.schema.json` (`$defs.copies_ledger`, `$defs.copies_policy`). `projects.yaml`
stays hand-kept; the ledger is machine-written and kept apart from it.

Each copy has a **kind** (`primary`, `worktree`, `scratch`, `submodule`, `archive`) and a **state**:

| State | Means |
|---|---|
| `claimed` | a worker or a person holds it; nothing sweeps it |
| `unpushed` | it has commits on no remote |
| `dirty` | it has uncommitted files or stashes |
| `safe-to-delete` | a worktree or scratch clone whose work is landed, or pushed and untouched for 21 days |
| `idle` | a primary clone untouched for 21 days: a candidate for the external drive |
| `archived` | it sits on the external drive |
| `active` | everything else |

Every copy carries its project's **company** and realm. A copy whose company is not in the registry is flagged
`company-unknown` for you to place; it is never guessed. A **confidential** project (`secrecy:` on its row) is
recorded by id and path only, with no remote and no branch, and it is never moved to a drive you have not approved
for it.

## What you need

- A home with a project registry (`hodd/identity/projects.yaml`), found through `bin/vault/hoard-lib.sh`.
- `python3` with PyYAML; `rsync` for the archive; `gh` for the rescue's pull requests.
- For the fleet view, the house's ssh roads to the other machines (`hodd/data/fleet.json`). No host is guessed.

## The commands

```bash
projects.sh scan                        # this machine: find every repository under the known roots, record it, ship it
projects.sh scan --fleet                # every machine in the fleet registry, over the ssh roads
projects.sh scan --seat <machine>         # one other machine
projects.sh scan --path ~/CodeP/foo     # record one copy now

projects.sh claim <id|url> --path P --by eindri:<errand>    # a worker made a clone or worktree
projects.sh release --path P                                # done; refused while work is unpushed

projects.sh where <id>                  # every copy of one project, on every machine
projects.sh copies --company <company>     # every copy of one company's projects (--state, --machine)
projects.sh list --company <company>       # the projects panel's view, one company
projects.sh disk                        # per machine: free space, copies, build output, by company, the biggest items
projects.sh page --ship                 # write LEDGER.md and ship it

projects.sh clean                       # the plan, a dry run
projects.sh clean --apply               # do it
projects.sh import <file.tsv|seat:/path/file.tsv> --machine M   # bring a clean-up worker's manifest in
```

The roots searched by default: `~/CodeP`, `~/work`, `~/.cache`, Cloudroom's worktree folders, `/tmp`, the top of
your home, any drive under `/run/media/<you>/`, the archive drive, and every clone path the registry names. Add more
under `roots:` in `project-copies.yaml`.

**Workers.** Every clone or worktree a worker makes is claimed at once and released when its work is pushed:

```bash
~/ymir-runtime/bin/records/projects.sh claim <id|url> --path <dir> --by eindri:<errand>
~/ymir-runtime/bin/records/projects.sh claim <id|url> --path <dir> --by cloudroom:<thread id>
~/ymir-runtime/bin/records/projects.sh release --path <dir>
```

## What clean does

In this order, and only with `--apply`:

1. **Rescue.** A copy of a **registered** project that nobody claims, untouched for a day, with unpushed commits or
   uncommitted files: its work is committed without touching the copy (a temporary index and `git commit-tree`, so its
   working tree, index and current branch stay as they were), pushed as a `cleanup/` branch, and a pull request is
   asked for. What is carried, and what the branch is called, follows the project's remote:

   | The project's remote | Its branch | What is carried |
   |---|---|---|
   | measured **private** (`private` or `internal`) | `cleanup/<date>-<machine>` | tracked and untracked files |
   | **not known private** (`public`, unmeasured, absent) | `cleanup/<date>` | only changes to files git already tracks; an untracked file stays on disk. The commit, the pull request's title and its body say "a fleet machine", never the machine's name (RULES/04) |
   | **confidential** (`secrecy:`) | none | nothing: it is never committed or pushed, and the plan says so (RULES/15) |

   In every case, files with secret-shaped names or contents and files over 5 MB are held back and left on disk, and
   the files left on disk are recorded on the copy as `held_back`. A copy that **carries nothing** — every file held
   back, every commit already on a remote — is not pushed at all: no cleanup branch, no pull request, and no
   `rescued` mark, so its work stays named in `digest` and in the next `clean` plan until a person moves it. A copy
   whose work was rescued is not rescued again until it changes. Other local branches with unpushed commits are
   pushed under the same `cleanup/` prefix, never onto their own names. Merging follows the project's `delivery:`
   rule; clean never merges. A copy of no registered project (a tool's cache clone, say) is never pushed anywhere: it
   is named and kept.
2. **Delete** what is `safe-to-delete`, checked again just before: a worktree through `git worktree remove` and
   `git branch -d` (never `-D`), a scratch clone by removal. A copy that holds a claimed or unpushed copy inside it,
   the folder you stand in, the runtime, the home, a worktree whose Cloudroom thread is still open, Cloudroom's own
   checkouts, and a scratch clone of no registered project outside `/tmp` are kept. A landed copy waits one quiet
   day (`rescue_quiet_hours`), so a worktree made a minute ago at the tip of main is not taken.
3. **Clear build output** (`target/`, `_build/`, `node_modules/`, only when git ignores them) in copies untouched
   for 7 days.
4. **Archive** primary clones untouched for 21 days, clean and pushed, to the machine's external drive: copied with
   `rsync`, checked file by file with checksums and by HEAD, and only then removed. The archive path is recorded.

## Limits

- `scan` reads only: no fetch, no checkout, and git is told not to refresh an index. Ahead and behind are as of the
  copy's last fetch.
- Sizes are measured with `du` and reused for a week while a copy's HEAD and last touch do not change; `--sizes`
  measures again.
- **The disk law** is 40 GB free (`min_free_gb`). `clean` refuses to archive to a drive that would fall under it;
  deleting is never refused, because it is how a full disk is freed.
- A drive is approved for confidential projects only by `confidential_ok: true` under its machine in
  `project-copies.yaml`.
- A machine whose runtime is older than the ledger answers the fleet scan with "no ledger scan yet"; update its pin.
- Each machine's daily round (`bin/time/nornir-job-project-ledger.sh`) scans, writes a dry-run plan to the state
  shelf, and wakes the helm once when work is unpushed or a disk is under the law. The session head says the same.

## If it does not work

- `the home did not resolve`: set `YMIR_HOME`, or run the installer.
- `is claimed by …`: someone else holds that path. Ask them, or use another path.
- `still holds work`: push it and open the pull request, then release.
- `home: NOT shipped`: run the `home-sync.sh ship` line it prints.
- A copy you expected is missing: add its folder under `roots:` in `project-copies.yaml`, or `projects.sh scan --path`.

## CHANGE LOG

- **2026-12-13** — the project-ledger worker, for the operator: written with the ledger ("a registry that all
  workers use and keep updated").
- **2026-12-14** — the heart's PR loop (judge of #1157): a confidential project's copy is never rescued, and a remote not known private gets no machine name and no untracked file.
- **2026-12-14** — the rework of #1148 (judge of #1148): a rescue that carries nothing pushes no cleanup branch and
  marks no rescue; the files it leaves on disk are recorded as `held_back`, and the copy keeps being named by
  `digest` and the next `clean` plan. The three remote kinds are now stated as a table.
