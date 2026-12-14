# The installed `ymir` runs the runtime, and workers ask Huginn first

**What was wrong.** `ymir work` answered `unknown door work` on a machine whose runtime has the door: the `ymir` on
PATH is the released npm package, which is older than the pin. Separately, plan 365 (H1) asked that every worker
look things up through Huginn, and the shipped worker core never said so.

**The fix.** An npm-installed `ymir` hands its doors to `~/ymir-runtime` (or `$YMIR_RUNTIME`). `install`, `groa`,
`update` and `--version` stay with the package, a git clone runs itself, and `YMIR_NO_DELEGATE=1` keeps the package.
The worker core names `ymir_research` as the first road for web lookups.

**When it takes effect.** The delegation is in the package, so it reaches a machine with the next npm release.

**Proof.** `tests/test_ymir_delegates_to_pin.sh`; its first case failed before the change.
