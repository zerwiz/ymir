# Engine: Gróa lets a unit that ended cleanly stay down

**2026-12-05.**

## Why

On the heart, every runtime move was rolled back. `business-hall`, `business-telegram` and `business-web` are built to
end cleanly and stay down while the home holds no `config/business.yaml`. After the restart they were
`inactive/dead` with `Result=success`. The settle check accepted `inactive/dead` only for a oneshot, so it read the three
as failures and moved the pin back (fault `state/groa/faults/2026-12-05-runtime-rolled-back.md`).

## What changed

`bin/engine/runtime-deploy.sh` accepts a `simple` or `exec` service in `inactive/dead` when systemd says
`Result=success`: the service ended on its own, with exit 0. The table says *ok (ended cleanly, stays down)*. A
service that crashed is still `Result=exit-code`, `signal` or `core-dump`, and it still fails and rolls back.

## Tests

`bin/engine/tests/test_runtime_deploy_stable.sh`, case 4: a service that ended cleanly settles (exit 0) and the table
says so. A service that crashed to `inactive/dead` is still rolled back (exit 4). 13 of 13 pass.
