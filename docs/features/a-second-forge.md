# The pull request road on a second forge

## What it is

A repository may live on Forgejo instead of GitHub. The house's pull request doors work there too: open, read,
comment a verdict, read the checks, merge, review watch, the judge's merge and rework. The doors are unchanged in
use. Each repository is served by the forge that holds it. GitHub stays the default.

## Turning it on

1. Copy `.agents/config/forges.yaml.example` to `$YMIR_HOME/config/forges.yaml` and name the host and your login.
2. Put the token in the file that `token_file` names, inside the home's secrets shelf.
3. Move a repository: point the clone's `origin` at the forge, and add `owner/name` under `repos:`.
4. Let git use the same token, so no token is written into a clone:

```
git config --global credential.https://git.example.invalid.helper '!python3 <install>/bin/forge/forge.py credential'
```

`tea`, the forge's own command line, is installed by the installer and by `eir-doctor`. It holds no login, and the
doors do not need it.

## How a forge is chosen

| What the call carries | The forge |
|---|---|
| a full URL, or `-R host/owner/repo` | that host |
| run inside a clone of that repository | the clone's `origin` |
| `-R owner/repo` from somewhere else | the row whose `repos:` or `owners:` names it |
| anything else | GitHub |

A broken `forges.yaml` stops the call. It never falls back to GitHub.

## What differs on Forgejo

| Matter | On Forgejo |
|---|---|
| mergeable | the forge answers yes or no; "no" reads as conflicting, also while it is still computing |
| checks | the commit statuses of the head; a repository with no statuses has no checks, and a door refuses it |
| draft | a title starting `WIP:` |
| issues | not answered; issue watch and issue comments stay GitHub only |
| the local CI runner | clones from GitHub only |
| the morning reports, plan states and project status | still read GitHub only |

A smith's refusals are judged before the forge is chosen. A smith cannot merge or close on either forge.

## CHANGE LOG

- **2026-12-14**, kvasir (errand forgejo-switch-prep): the page was written. Source: the errand brief.
