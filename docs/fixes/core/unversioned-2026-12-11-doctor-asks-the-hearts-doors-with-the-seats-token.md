## core · unversioned · 2026-12-11 — doctor asks the heart's doors with the seat's token

### Why

The council's ruling of 2026-12-11 (entries 01-011, 02-005, 02-006): `ymir doctor` showed `HTTP 401` on
the four record doors and the a2a directory. The doors were healthy. Since plan 194 they ask for the
seat's bearer token, and doctor sent none.

### What changed

`ymir/doctor.py` does what the MCP gateway does: for a request to the heart's tailnet address it reads
this seat's token with `bin/ward/door-token.sh emit` and sends it. The token goes to no other host, does
not follow a redirect and is never printed. With no token, the row stays `FAIL` and says why.

### Proof

`uv run --frozen pytest tests/core/test_doctor_doors.py`. `bin/ymir doctor` on each machine: the
outputs are in the pull request.
