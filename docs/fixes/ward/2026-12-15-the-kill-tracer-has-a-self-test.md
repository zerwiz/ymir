# The kill tracer has a kernel self-test (2026-12-15)

**What broke (plan 444, P-0085).** A kernel field rename (`kernfs_node.parent` to `__parent`) made `bpftrace`
refuse `browserkill.bt`, and the seated unit failed only after install.

### What changed

- `bin/ward/browserkill-install.sh`: `--self-test [probe]` loads the probe with `bpftrace -q <probe> -c /bin/true`
  and fails on a bpftrace error. The install runs it before touching `/etc`, and `--check` runs it on the seated
  probe, so a kernel rename turns the install/check red instead of seating a unit that cannot start.

Test: `bin/ward/tests/test_browserkill_install.sh`.
