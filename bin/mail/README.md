# Gná — the one mail desk (production)

**Gná** carries word and brings it back: she is the secretary who reads the accounts
she is scoped to, judges what a message is, and puts it in a queue with a proposed
action and the evidence for it. **She cannot send** — there is no send path in this
directory, and a test fails if one appears.

Law: plan 116 (`svartalfaheim/<realm>/projects/ymir/plans/`, in the home).
Page: `docs/features/gna-the-one-mail-desk.md`.

## What is here, and what is private

```
bin/mail/gna_store.py     the store: an account is the boundary; a read without one is refused
bin/mail/gna_judge.py     the judge: six classes · six actions · rules only · evidence always
bin/mail/gna_import.py    the importer: the Gmail API OR IMAP, read-only, one account, --dry-run
bin/mail/gna_addresses.py the register behind the door: DNS MX by hand, routing, arrival proofs
bin/mail/addresses.sh     the addresses the house USES, and whether mail can reach them (--check)
bin/mail/gna_desk.py      the desk: 127.0.0.1:8494, token + account scope, GET only
bin/mail/connect.sh       the connect door: one sign-in (google) or three fields (imap), status, revoke;
                          the sign-in listens on YMIR_OAUTH_LOOPBACK_PORT (8767) — 8765 is Kokoro's
bin/mail/gna_connect.py   the verbs behind it: consent URL, loopback catcher, the vault write, the proofs
bin/mail/inbound-test.sh  the acceptance test: send from outside, assert the arrival, or skip
bin/mail/mail-scan.sh     the earlier one-shot read (kept — it proved the door opened)
bin/mail/threads.sh       the join: one row per conversation, and the lane it is in (read-only)
bin/mail/handle.sh        the operator's own marks on a thread: done (with how), read, and their undo
bin/mail/draft-age.sh     the drafts Gmail still holds, with their age in days — and it FAILS while one has
                          aged (read-only; the 07:00 brief asks it before it publishes)
bin/mail/install.sh       seats the desk as a systemd USER unit, restart-always
bin/mail/tests/           proofs, including "no file here can send" (test_gna.py) and the three
                          draft-age cases the brief names (test_draft_age.py)
```

The **store and the scope never live here**: they are the home's
(`$YMIR_HOME/hodd/memory/mail/` — `accounts.yaml`, `retention.yaml`,
`messages.jsonl`). Schema, scope and retention travel with the home — and so does the message
spine, **redacted on commit**: `.gitattributes` marks `hodd/memory/mail/messages.jsonl`
`filter=gna-redact`, and the clean filter is `hodd/bin/mail-redact.py`, which replaces
credential values with `[redacted]` in the committed blob while the working copy keeps the
letter whole (plan 116 §18). The letter travels; the password does not.

> [!IMPORTANT]
> **Git config does not travel with a clone.** A seat that pulls the home has the attribute and,
> without the filter, would commit raw mail. So `bin/vault/home-sync.sh setup` seats
> `filter.gna-redact.clean` (`python3 hodd/bin/mail-redact.py`), `.smudge cat` and
> `.required true`, and `home-sync.sh ship` **refuses** to stage the spine on a seat where they
> are not configured. Run `home-sync.sh setup` once in every home you clone, and
> `home-sync.sh filter-check hodd/memory/mail/messages.jsonl` answers whether this seat redacts.

## Install and run

```sh
bash bin/mail/install.sh                 # unit: gna-desk.service, enabled, /health proven
bash bin/time/nornir-job-gna-mail.sh --check     # is the desk answering?
bash bin/time/nornir-job-gna-mail.sh --dry-run   # read the mailbox, write nothing
bash bin/time/nornir-job-gna-mail.sh             # import, then prove the desk
bash bin/time/nornir-job-gna-mail.sh poll        # the fast look: only what is new (schedule it @every:1)
python3 bin/mail/tests/test_cursor.py            # the cursor: nothing hides behind the mark
python3 bin/mail/gna_import.py --account <address> --backfill-headers   # the RFC headers on old rows
python3 bin/mail/tests/test_gna.py               # the proofs
python3 bin/mail/tests/test_threads.py           # the lanes
python3 bin/mail/tests/test_draft_age.py         # the drafts, and the brief that must not lie
bash bin/mail/draft-age.sh --brief               # is any letter sitting unsent past its limit?
```

The schedule is a Nornir row in the home's `config/cron.yaml`
(`bin/time/nornir-job-gna-mail.sh`), never an absolute path to one machine.

A run that reads from the mark also looks 14 days behind it and fetches only what the store does not hold, so a row
that was lost comes back (Gmail and IMAP). The mark moves only after the rows are written.

## The four columns

The desk's columns are what it PROPOSES; the thread lanes below are what the
conversation actually is. They answer different questions and neither replaces the other.

| Column | Meaning | Human act |
|---|---|---|
| **Needs you** | judged, an action proposed, nothing sent | approve · change · dismiss |
| **Unsure** | low confidence, or a sender the book does not know | assign · teach · dismiss |
| **Waiting** | outbound, no answer yet | nudge · close |
| **Done** | a notice recorded, or bulk mail that asked nobody anything | read only |

Every row carries `evidence`: the rule **and the word** that fired.

## The lanes — did we answer this, and what is it waiting on

`bin/mail/threads.sh` is the join the store never did (plan 305 §2.1): one row per
conversation — direction of the last message, when, whether one of ours went out after
their last one, how many days an answer is owed, and the lane.

```sh
bash bin/mail/threads.sh                  # every conversation, worst first
bash bin/mail/threads.sh --lane needs-you  # the only lane owed an answer
bash bin/mail/threads.sh --json           # one JSON line, for a dispatcher
bash bin/mail/handle.sh done <thread> answered by phone   # close it, saying how (append-only; undo with `undo`)
bash bin/mail/handle.sh read <thread>     # the house's read mark (Gmail is not touched: the grant is read-only)
```

**needs-you** (inbound tail that owes an answer — the only lane that speaks) ·
**answered** (we wrote last, quieter than `--nudge-days`, three days by default) ·
**waiting-on-them** (we wrote last and it has gone quiet — where a nudge comes from) ·
**closed** (his `handled_at`, a tail that owes nothing by the judge's own verdict, evidence, or a
finished exchange). It **reads the store and writes nothing** — no `handled_at`, no state
file, not the ledger — and `bin/mail/tests/test_threads.py` proves the store is
byte-identical afterwards.

### Closed by evidence — the four kinds, and the marked fifth

A reply is not the only way a conversation ends. The the mutual NDA was signed on 16 October,
confirmed on the 19th, and the lane still read open, because it accepted nothing but a
letter. So `threads.sh` also reads the home's `hodd/memory/mail/evidence.yaml` (or a file
named with `--evidence FILE`) and closes a thread on

- **document** — a signed or delivered artefact; the row names the path in the home;
- **meeting** — a meeting that happened; the row names the recap or the note;
- **filing** — a notice that needed nothing but reading; the row names the register or the reason.

The closed line names it: `document:svartalfaheim/example/NDA/…pdf`, with the message id
beside it. A `kind: reply` row is refused, because replies are computed from the letters.

The fifth kind is quieter and is always **marked**: `answered-elsewhere`. We wrote to that
same person inside `--window DAYS` (14 by default) but about something else, so the subject
is still open in substance. The row closes, it says exactly that, and it is **never counted
as a reply**.

**A row is checked before it may close anything.** It must cite what closed the conversation
and it must narrow to a subject, a thread or a message id. A row matching a sender's
**domain** is refused outright, and a document or meeting row that narrows to the sender
alone is refused too — that is the mistake that folded the *unsigned* development agreement
(`Development_Agreement`, chased four times) into the signed NDA and hid it.
Every refusal is named on stderr and counted in `--json`, because a refused row and an
absent row must never look the same.

## The laws, in code

- **No send capability.** No SMTP, no draft creation, no Gmail send endpoint.
  `tests/test_gna.py::NoSendCapability` scans every file here.
- **An account is the boundary.** `require_account()` refuses a blank account and an
  account not declared in the scope file; `get_message()` refuses a message from
  another account's scope. The desk answers 400, not an empty list.
- **Absence is a failure.** `/health` reports counts, the last ingest and the
  declared scope; `nornir-job-gna-mail.sh` writes a FAIL line to
  `state/gna-mail.log` and a Rune when the desk or the mailbox cannot be read.
- **The spine is append-only.** A re-judgment appends a new line for the same `id`;
  readers take the latest. Retention is reported, never silently truncated.
- **Rules first; no model at P0.** A message the rules cannot judge lands in
  **Unsure** with low confidence instead of being guessed at.

## Can anyone mail us? Ask the register, never a document

`bin/mail/addresses.sh` is the door plan 116 §15.3.1 asks for: the addresses the house
*uses*, each measured for MX, routing, and a proven arrival.

```sh
bash bin/mail/addresses.sh            # TOON: address · domain · mx · route · arrived · state
bash bin/mail/addresses.sh --check    # nonzero when an address cannot receive
bash bin/mail/addresses.sh --aliases  # re-measure the Workspace aliases (read-only sendAs)
bash bin/mail/inbound-test.sh         # send from outside, wait, assert — or skip with the reason
```

Three facts per address, and none of them is an assumption:

- **mx** — measured over DNS with the resolver's own query (no `dig` dependency, Rule 07:
  `$GNA_DNS_SERVER`, else `/etc/resolv.conf`). A domain with no MX is `absent`; a Null MX
  (RFC 7505) is a deliberate refusal, not a mailbox.
- **route** — *declared* in the home's `accounts.yaml` under `house:` (routing lives in a
  dashboard, not in DNS), so the register can say "explicit" or "catch-all" honestly.
- **arrived** — *measured*: a proof line in `state/mail/inbound-arrivals.jsonl`, written
  only by `inbound-test.sh` when a message actually landed with its `To:` intact. Until one
  does, a routed address is **unproven** — `deliverable` is something a machine measured.

`--check` exits `1` when an address is undeliverable, `2` when the register cannot be read,
`3` when everything is reachable but nothing is proven, and `0` only when it is all proven.
Measured 2026-10-24: the house's own mail domain publishes **no MX at all**, so the desk's
address, the notices' and `reply+*`/`bounce+*` there cannot receive; a second, older domain
publishes Google MX, and its Workspace aliases do not exist yet — the register says
`alias-missing`, naming the console step, rather than showing an empty inbox.

## The desk's honesty line

`bin/mail/gna_desk.py --honesty` prints, per address, `deliverable · forwarded · unreadable`;
`GET /addresses` returns the same as JSON; `GET /queue` carries it beside the four columns,
with an `inbox_state` per account (`arrivable` · `declared-only` · `cannot-arrive`) and a
`notice` that says why. **An empty queue can never again be mistaken for "no mail" when
nothing could arrive**: the desk renders the reason.

## Reading a mailbox that is not Gmail

An account row names its transport, so a store the house runs itself needs no rewrite:

```yaml
  - id: team@example.org
    transport: imap
    imap:                       # these are NAMES of vault keys, never values
      host_key: GNA_IMAP_HOST
      port_key: GNA_IMAP_PORT   # optional — 993 (IMAPS) when absent
      tls_key:  GNA_IMAP_TLS    # optional — ssl (default) · starttls · none (loopback only)
      user_key: GNA_IMAP_USER
      password_key: GNA_IMAP_PASSWORD
      mailbox: INBOX            # optional
```

The reader opens the mailbox with `EXAMINE` (`readonly=True`) and never issues STORE, COPY,
EXPUNGE, APPEND or DELETE — a test asserts it against a real fixture IMAP server. A row that
declares `transport: imap` with no `imap:` block is **refused** ("no IMAP account is
declared"), a key named but absent from the vault is refused by name, and plaintext TLS off
loopback is refused outright.

## The message's own name — the RFC headers (2026-11-16, plan 305 §7.1 phase 7)

Every row now carries `message_id`, `in_reply_to` and `references` beside Gmail's `thread_key`:
the three headers an ordinary Internet message uses to say *this is me* and *this answers that*.
`Message-ID` is the message's own name, `In-Reply-To` names the one it answers, and `References`
is the chain of the whole conversation.

**They cost nothing.** The importer already reads each message with `format=full`, which carries
every header, so no body is ever fetched for a header's sake. A mailbox read over IMAP has no
`threadId` to lean on, so its `thread_key` is derived from the same chain — the **root** of
`References`, which is the first message of the conversation — instead of a subject line.

Rows written before the fields existed are filled in by one door:

```sh
python3 bin/mail/gna_import.py --account <address> --backfill-headers --dry-run   # count only
python3 bin/mail/gna_import.py --account <address> --backfill-headers             # fill them in
```

It reads Gmail's **metadata** for each row (never a body), appends a new version of that row (the
store is append-only, so the row that lacked the headers stays in the history), and stamps
`headers_at`. A row is complete when it carries the message's name and that stamp — an absent
`In-Reply-To` is a fact about the first message of a thread, not a hole — so a second run finds
nothing, asks nothing and writes nothing. A message deleted from the mailbox since it was imported
is named in `gone` and keeps what it had.

**Why it matters.** Every join the desk made before this rested on a derived key, and a subject
line is the one thing a reply is free to change. `bin/mail/tests/test_headers.py` proves both
halves: two rows in one conversation joined **by the header** while their subjects disagree (and,
joined by subject, they would be strangers), and a reply drafted through the letters door whose
`In-Reply-To` and `References` name the very message the store says it answers.

## Not built yet (plan 116, in order)

Drafts and approvals (P1) on the same gate · a second account with its own grant
(P2) · the agent door `mail_search · mail_thread · mail_draft` (P3) · rules that
earn their place (P4). None of them may add a send path.

## The send path she is owed goes through the gate, not around it

Plan 116 P1 (drafts and approvals) is still owed, and this line is the debt written down before anyone pays it
(today it was only a hope, which is how a hole opens): **when Gná's draft and send verbs land they must call
`systems/snotra/services/approve/snotra-approve.sh gate mail <draft-id>` before any send, exactly as `mail-send.sh send` does.**
No SMTP, no `users/me/drafts/send`, no socket of her own — the gate is the only socket in the house (plan 124 §7).

The two wards that keep this honest are already standing: `tests/test_gna.py::NoSendCapability` fails if a send
pattern appears in any file here, and
`bin/time/snotra/tests/test_outbound_gate.py::GnaOwed` fails if a send in `bin/` does not name the gate. <!-- allow-superseded-path: this line records where the door WAS, or names the real tests/ directory that never moved -->

## The connect door

`bin/mail/connect.sh` is the door a PERSON uses (plan 221): `google` takes one sign-in and writes the grant to
the vault by key, `google --check` is the boot check that says `grant dead` rather than showing a quiet inbox,
`imap` is the three-field guest road proved by a real LOGIN and a real EXAMINE, `status` is the honesty line
(`readable · sendable · deliverable`), and `revoke` is a verb. Each verb carries `--self-test`. It cannot send, and a
proof says so: `NoSendCapability` forbids the send *paths* (`messages/send`, `smtplib`, `users/me/drafts`) in every
file, and allows the *vocabulary* (`gmail.send`, `mail-send.sh`) in `gna_connect.py` only, because a door that mints a
grant must name the authority it asks for and say where sending really happens. The reason and the second proof that
enforces it are in `docs/fixes/mail/2026-11-08-the-connect-door.md`.

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-11-16** — `bin/mail/threads.sh` added to the map (plan 305 phase 1), with the lane section above; `tests/` now holds **50** proofs (37 + 13 in `test_threads.py`), correcting the count in the 2026-11-08 append.
- **2026-11-16 (second)** — the RFC headers: `message_id` · `in_reply_to` · `references` on every row, the IMAP thread key taken from the message's own chain, and `--backfill-headers` for the rows already written. `tests/` now holds **74** proofs (62 + 12 in `test_headers.py`).
- **2026-11-17** — `threads.sh` closes by **evidence**, not only by a letter: a document, a meeting or a filing read from the home's `hodd/memory/mail/evidence.yaml` (or `--evidence FILE`), and the marked fifth — `answered-elsewhere` inside `--window DAYS`, never counted as a reply. A sender's domain is refused as evidence. `test_threads.py` now holds **23** proofs (13 + 10 evidence proofs); the fix note is `docs/fixes/mail/2026-11-17-the-evidence-that-is-not-a-letter.md`.
- **2026-11-20** — the map's privacy line was wrong and is corrected above: the message spine is **not** git-ignored, it **travels** with the home and is redacted on commit by the `gna-redact` clean filter (`hodd/bin/mail-redact.py`, plan 116 §18). The filter is now seated by `bin/vault/home-sync.sh setup` — and by `bin/vault/home-sync-clock.sh`, which the hourly timer runs on every seat — and `home-sync.sh ship` refuses the spine where it is not configured, so a fresh clone can no longer commit raw mail with a password in it. `bin/vault/tests/test_home_redaction_filter.sh` proves all of it against a real repo.
- **2026-12-14** — kvasir's worker, errand `mail-live-inbox`, PR #1179, from the errand's brief and the review of that PR: added the `poll` verb and `test_cursor.py` to the run block and the overlap behind the mark under it, because the importer changed. Folded the two dated sections (2026-10-24 send path, 2026-11-08 connect door) into the body and dropped their stale proof counts.
