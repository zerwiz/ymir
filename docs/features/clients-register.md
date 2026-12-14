# The clients register — the companies a house serves

**What it is.** `hodd/identity/clients.yaml` in your home names the companies your house **serves**.
`companies.yaml` names the houses you **are**. A client is never a house and never a member of one.

## Use it

```sh
bin/identity/clients.sh list          # one row per client
bin/identity/clients.sh show <id>     # one client's whole entry
bin/identity/clients.sh validate      # is the register's shape right
bin/identity/clients.sh check         # does every house, person, realm, place and project it names exist
```

## Fill it

The installer seeds an empty register from `registry/clients.yaml.example` and never edits one it finds.
Each entry carries `id`, `name`, `state` (`lead`, `prospect`, `active`, `paused` or `ended`) and `served_by`
(a house id from `companies.yaml`); `owner`, `realm`, `place` and `projects` are optional.

A place that belongs to a client says so with `client_of: <house-id>` in its `place.yaml`.

## CHANGE LOG

- **2026-12-14** — written with the `list` and `show` verbs (plan 128).
