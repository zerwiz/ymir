# Snippets in the House gate — saved prompts, shared per Gimlé place

## What it is

The Snippets room (`#/house/snippets` in Hlidskjalf) keeps the prompts you use again and again — a review
checklist, a morning brief, a release note shape — and shares each one with the team of one Gimlé place, or
keeps it as *mine*.

## Where they live

One Markdown file per snippet, in your home:

```
$YMIR_HOME/hodd/snippets/<place folder>/<slug>.md
```

with a little front matter (`title`, `place`, `tags`, `author`, `updated`) and the prompt below it. A place is
a Gimlé place as the home's project registry names it (`hodd/identity/projects.yaml`, every `place:` of the
form `<workspace>/<project>`), so there is no second list of places. The folder is the place in plain letters
(`whynotproductions/Óðrerir` → `whynotproductions--odrerir`).

Every change is shipped to the home through `bin/vault/home-sync.sh`, so the snippets travel with it. Bilskirnir
(the rooms surface) and Landviði read the same route below to show a place's team its snippets.

## How to use it

- **Save:** choose who it is shared with, give it a title, tags if you like, and the prompt; press *Save the
  snippet for <place>*.
- **Find:** words in *Find a snippet by word*; the place chips narrow the list.
- **Use:** *Copy "<title>"* puts the prompt on the clipboard.
- **Edit:** *Edit "<title>"* fills the form; *Save my edits*. A snippet keeps its place; to share it elsewhere,
  save a new one.
- **Retire:** *Retire "<title>"* writes `retired: true` into its front matter — nothing is deleted (the home
  never loses a tracked file). *Show the retired ones* → *Restore "<title>"* brings it back.

## The JSON routes

```
GET  /api/house/snippets            {places[], snippets[{id, place, title, tags, author, updated, retired, body}]}
POST /api/house/snippets/save       {place, title, body, tags?, id?}
POST /api/house/snippets/retire     {id}
POST /api/house/snippets/restore    {id}
```

## Limits

- A snippet over 32 KB is refused: keep a document in the home instead.
- A place must be in the project registry; add the project there first.

## If it does not work

- *NOT shipped* after a save — the snippet is on this seat; `bin/vault/home-sync.sh status` says what waits.
- A place is missing from the list — its project in `hodd/identity/projects.yaml` has no `place:` of the form
  `<workspace>/<project>`.

## CHANGE LOG

- 2026-12-11 — the worker of errand Bilskirnir track C (plan 259 §15.9, item 6): written with the room.
  Fix note: `docs/fixes/hlidskjalf/2026-12-11-the-house-snippets-room.md`.
