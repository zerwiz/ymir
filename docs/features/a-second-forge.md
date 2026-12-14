# A second forge — pull requests on Forgejo

> **Status: built, not yet proven against a live forge.** Tested against a stub.

## What it is

The house's pull-request doors (open, verdict comment, checks, seal, watch, rework) work on a Forgejo repository as
they do on GitHub. The repository's remote URL chooses the forge. GitHub stays the default.

## What you need

- `tea` on the seat: `bin/engine/prereq-ensure.sh tea`.
- `jq` on the seat: the road uses it for every `--jq` on the second forge.
- The forge named in your home, `$YMIR_HOME/config/forges.yaml`:

```yaml
forges:
  - host: forge.example.invalid
    # optional: token_file: hodd/secrets/forge.env   (a raw token, or FORGEJO_TOKEN=…)
```

- A token. Either name its file as above, or log `tea` in once:
  `tea login add --name <name> --url https://<host> --token <token>`
- For `git push` over https:
  `git config --global credential.https://<host>.helper '!python3 ~/ymir-runtime/bin/forge/forge_road.py credential'`

## The commands

Point the clone at the forge, then use the doors you already use.

```bash
git remote set-url origin https://<host>/<owner>/<repo>.git
python3 ~/ymir-runtime/bin/forge/forge_road.py which        # prints the forge's host
~/ymir-runtime/bin/forge/road/gh auth status                # signs in and says as whom
~/ymir-runtime/bin/forge/road/gh pr list
```

A plain `gh` typed in your own shell still speaks to GitHub only. A smith's `gh` and every house door reach the forge.

## What differs

- A pull request's address ends in `/pulls/<n>`.
- A smith's `tea` takes the verb right after the noun (`tea pr list --repo <owner>/<repo>`) and only reads or opens.
- The seal needs a status check on the head. A forge with no CI runner has none, so the seal waits.
- The judge's account on the forge must be named among the operator's logins (`operator.yaml`, `aliases`).

## CHANGE LOG

- 2026-12-14 — Eindri `forgejo-switch-prep-2`: written with the feature.
