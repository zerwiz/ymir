# The watchtower is in the register

**2026-12-11.** The Allfather asked why the watchtower was not running on the heart.

Himinbjörg left Ymir for its own repository on 2026-11-25, and its two pull requests there were merged on
2026-12-11. The row that lets Ymir install it, in `config/app-repos.yaml`, was committed on a worker's branch that
was never pushed, so `bin/apps/apps.sh install himinbjorg` answered *no app 'himinbjorg' in the registry*, and the
hall's Services panel read *down* because no tower stood behind it.

The row is added here, with `contract: 1` (the repository carries `app.yaml` and its own install) and
`install_default: heart`, because the tower watches the services that run on the heart.

**Not in this change:** nothing leaves Ymir's tree. The Ward panel in Hlidskjalf and `bin/ward/house-status.sh`
stay; whether they become a link to the tower is a later change, with its own note.

**Proof:** `bin/apps/apps.sh list` names `himinbjorg`; `bin/apps/apps.sh install himinbjorg` clones the repository,
builds its first release and activates it.
