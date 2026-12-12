# A record door answered `keep-alive`, and the caller's next request was reset

## What was wrong

pi on a seat could not connect to the heart's ticket (:8320) and meeting (:8321) doors: `ECONNRESET … probe returned
401`. The well and skills doors, with the same token, connected.

The token ward carries one request and then closes. It asked the door to close too, and relayed the door's answer
head as it came. The well and skills doors (uvicorn) answer `Connection: close`. The ticket and meeting doors (node)
answer `connection: keep-alive`. The caller believed it, sent its next request down the same socket, and the ward read
and dropped it. About 6 seconds later, when the door gave up the idle socket, the caller read a reset.

`probe returned 401` was not the fault. pi's adapter probes an endpoint without headers **only after** a connect has
already failed, to name the kind of server in the error. The probe's 401 is the ward working.

## What changed

`bin/ward/door_ward.py` now rewrites the answer head: the door's `Connection`, `Keep-Alive` and `Proxy-Connection` are
removed and `Connection: close` is written. An answer with a `Content-Length` ends the connection once its body is
sent. The seat's `forward` mode uses the same road, so it is mended too. No token rule changed.

## The missing-tool report of the same day

No record door lacks a tool.

- `sync`, listed by the local gateway on every door and by no door on the heart, is the gateway's own verb: it pushes
  the seat's write journal to the heart. The heart has no journal.
- The skills door's "35 tools" in pi are its 1 tool, `load_skill`, and its 34 skill resources, which pi's adapter
  presents as `read_*` tools.

`.agents/tests/record-doors-tools.test.sh` lists each door's tools and pins the gateway to the door's verbs plus
`sync`.

## Proof

- `python3 bin/ward/tests/test_door_ward.py`: 17 pass. The new case fails on the previous ward.
- pi's adapter against the heart's :8320 and :8321 on 2026-12-12: the second request on a connection failed with
  `other side closed` after 6 s. Through this ward in front of the same doors, three requests in a row answered.
- `bash .agents/tests/record-doors-tools.test.sh`: pass.

## Deploying it

The fault is in the ward that runs on the heart. After the merge, build and flip the release on the heart, then
restart `door-ward.service`. The doors themselves need no restart.
