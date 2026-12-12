# Landviði is in the register

**2026-12-12.** Plan 406 §10.2 item 4: Landviði's repository, `zerwiz/landvidi`, carries the app contract
(`app.yaml`, `install.sh`, `start.sh`, `activate.sh`, `uninstall.sh`) and its first release,
`v0.14.6-beta.5-landvidi.1`. Without a row here, `bin/apps/apps.sh install landvidi` answers *no app 'landvidi' in
the registry*.

The row is added with `contract: 1` and `kind: electron`. Its `install.sh` downloads the release AppImage named in the
app's `RELEASE` file and checks its sha256; nothing is built on a seat. There is no `install_default`: the operator
names the seats (plan 406 §4 step 8), and Gróa's sweep does not install it by itself.

The feature page is `docs/features/landvidi.md`, with its catalogue entry.

**Proof:** `bin/apps/apps.sh list` names `landvidi`; with this registry, Ymir's `apps.py` installed it into a
throwaway apps home from the release (clone, release folder, `install.sh`, `install.sh --check` green, flip).
