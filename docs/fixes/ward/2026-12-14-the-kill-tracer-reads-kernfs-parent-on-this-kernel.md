# The kill tracer reads the kernfs parent by its new name (2026-12-14)

**What broke.** `browserkill.bt`'s CGKILL probe read `$of->kn->parent->name`. Kernel 7.2 names that field `__parent`
in `struct kernfs_node` (`bpftrace -lv 'struct kernfs_node'`), so bpftrace refused the whole script:
`ERROR: Struct/union of type 'struct kernfs_node' does not contain a field named 'parent'`. The CGKILL and OOMKILL
probes lived only in the repo's copy, so the hand-seated script never carried them; the first install from the repo
(#1156) seated them, and the tracer then failed on every restart.

**Fix.** The probe reads `$of->kn->__parent->name`.

**Proof.** `sudo bpftrace -q bin/ward/browserkill.bt -c /bin/true` loads the whole script with no error on the dev seat
(kernel 7.2.15). Meanwhile the previous seated script was restored, so the machine kept its watch.

**Owner:** ward (`bin/ward/browserkill.bt`).
