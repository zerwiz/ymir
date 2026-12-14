#!/usr/bin/env python3
"""voice_word.py — Rödd is his voice, and only the voice seat can prove a line is hers.

A stamp is text, and any script can type text. So a line counts as the operator's own word through Rödd only when
it carries a signature made with the voice seat's private key, which never leaves that machine. The public keys of
the enrolled voice seats live in the private home (hodd/identity/voice-signers), so every machine can check.

  voice_word.py enroll            on the voice seat, once: make the key, add its public half to the home's signers
  voice_word.py sign "<text>"     print the proof of one line (exit 3: this machine is no voice seat)
  voice_word.py accept <proof> "<text>" [purpose]   0 only for a good, fresh proof not yet used for that purpose

What this guards, and what it does not: a line that merely CLAIMS to be Rödd, from any agent, script or machine,
is refused. A process running as the same user on the voice seat could read the key file; that is a deliberate
forgery, not a claim, and no file permission can stop it.

Env: YMIR_VOICE_KEY (key file) · YMIR_VOICE_SIGNERS (signers file) · YMIR_VOICE_WORD_MAX_AGE (seconds, 600)
"""
# card:
#   id: voice-word
#   does: prove that a line was spoken by the voice seat, so only Rödd's own lines count as the operator's word
#   when: enroll a voice seat; a Rödd line reads as unproven; sign or check a spoken line
#   run: python3 bin/voice/voice_word.py enroll
#   reason: no door signed a line; voice-door and voice-gate run the engine and its socket, not the sender's identity
#   effect: write
#   test: bin/voice/tests/test_voice_word.sh
# end card
from __future__ import annotations

import base64
import hashlib
import os
import re
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
NAMESPACE = "ymir-voice"
# A sender name that claims the voice. An errand named "rodd-something" is not such a claim.
CLAIM = re.compile(r"r(?:ö|Ö)dd|^rodd(?: |$)|\brodd \(the voice|through rodd|by voice", re.IGNORECASE)
# What the drain writes in front of a proven line, and what nobody else may write there.
MARK = "[from the Allfather, by voice through Rödd]"
QUEUE_SENDER = "Rödd (the voice) to the arm holder: "


def flat(text: str) -> str:
    """The same flattening rodd-arm.sh does before it queues a line: the signature is over what is queued."""
    return re.sub(" +", " ", re.sub(r"[\t\r\n]", " ", text or "")).strip(" ")


def claims_voice(sender: str) -> bool:
    return bool(CLAIM.search(sender or ""))


def machine() -> str:
    return socket.gethostname().split(".")[0]


def key_path() -> Path:
    return Path(os.environ.get("YMIR_VOICE_KEY") or os.path.expanduser("~/.config/ymir/voice-word/key"))


def signers_path() -> Path | None:
    given = os.environ.get("YMIR_VOICE_SIGNERS")
    if given:
        return Path(given)
    rc = subprocess.run(["bash", "-c", '. "$1" >/dev/null 2>&1 && ymir_home_root H >/dev/null 2>&1 && printf %s "$H"',
                         "_", str(ROOT / "bin/vault/hoard-lib.sh")], capture_output=True, text=True)
    home = rc.stdout.strip()
    return Path(home) / "hodd/identity/voice-signers" if home else None


def _message(epoch: int, seat: str, text: str) -> bytes:
    return f"{NAMESPACE} v1\n{epoch}\n{seat}\n{flat(text)}\n".encode()


def sign(text: str) -> str:
    """The proof of one line, or '' when this machine holds no voice key."""
    key = key_path()
    if not key.is_file():
        return ""
    epoch, seat = int(time.time()), machine()
    done = subprocess.run(["ssh-keygen", "-q", "-Y", "sign", "-f", str(key), "-n", NAMESPACE],
                          input=_message(epoch, seat, text), capture_output=True, timeout=20)
    if done.returncode != 0:
        return ""
    return f"v1.{epoch}.{seat}.{base64.urlsafe_b64encode(done.stdout).decode()}"


def check(proof: str, text: str) -> bool:
    """Was this exact line signed by an enrolled voice seat? Says nothing about age or reuse."""
    parts = (proof or "").strip().split(".")
    if len(parts) < 4 or parts[0] != "v1" or not parts[1].isdigit():
        return False
    epoch, seat, blob = int(parts[1]), ".".join(parts[2:-1]), parts[-1]
    signers = signers_path()
    if not signers or not signers.is_file():
        return False
    try:
        signature = base64.urlsafe_b64decode(blob.encode())
        with tempfile.NamedTemporaryFile(suffix=".sig") as fh:
            fh.write(signature)
            fh.flush()
            done = subprocess.run(["ssh-keygen", "-Y", "verify", "-f", str(signers), "-I", f"rodd@{seat}",
                                   "-n", NAMESPACE, "-s", fh.name],
                                  input=_message(epoch, seat, text), capture_output=True, timeout=20)
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return False
    return done.returncode == 0


def accept(proof: str, text: str, purpose: str = "queue") -> bool:
    """check(), and fresh, and not used before for this purpose: a proof read off a queue cannot be replayed."""
    if not check(proof, text):
        return False
    age = time.time() - int(proof.split(".")[1])
    if age > int(os.environ.get("YMIR_VOICE_WORD_MAX_AGE", "600")) or age < -120:
        return False
    used = Path(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")) / "ymir/voice-word/used"
    used.mkdir(parents=True, exist_ok=True)
    try:
        (used / f"{purpose}-{hashlib.sha256(proof.encode()).hexdigest()[:40]}").touch(exist_ok=False)
    except FileExistsError:
        return False
    return True


def _proof_file(state: str, text: str) -> Path:
    return Path(state) / "rodd/words" / hashlib.sha256(flat(text).encode()).hexdigest()


def keep(state: str, text: str, proof: str) -> None:
    """File the proof beside the queue, so whoever drains it later can check the line for itself."""
    path = _proof_file(state, text)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(proof + "\n", encoding="utf-8")


def proven(state: str, text: str) -> bool:
    """A queued line is his word only when its filed proof verifies. The line's own claims count for nothing."""
    try:
        proof = _proof_file(state, text).read_text(encoding="utf-8").strip()
    except OSError:
        return False
    return check(proof, text)


def enroll() -> int:
    key = key_path()
    if not key.is_file():
        key.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", f"rodd@{machine()}", "-f", str(key)],
                       check=True, timeout=30)
    public = " ".join(Path(f"{key}.pub").read_text(encoding="utf-8").split()[:2])
    signers = signers_path()
    if not signers:
        print("voice-word: no home could be resolved, so no seat was enrolled", file=sys.stderr)
        return 1
    line = f'rodd@{machine()} namespaces="{NAMESPACE}" {public}'
    have = signers.read_text(encoding="utf-8").splitlines() if signers.is_file() else []
    if line in have:
        print(f"voice-word: {machine()} is already an enrolled voice seat")
        return 0
    signers.parent.mkdir(parents=True, exist_ok=True)
    with open(signers, "a", encoding="utf-8") as fh:
        fh.write(line + "\n")
    print(f"voice-word: {machine()} enrolled as a voice seat in {signers}")
    if not os.environ.get("YMIR_VOICE_SIGNERS"):  # the home carries it to the other machines
        shipped = subprocess.run(["bash", str(ROOT / "bin/vault/home-sync.sh"), "ship",
                                  f"voice: {machine()} enrolled as a voice seat", "hodd/identity/voice-signers"],
                                 capture_output=True, text=True, timeout=120)
        if shipped.returncode != 0:
            print("voice-word: the home did not take it — ship hodd/identity/voice-signers by hand", file=sys.stderr)
    return 0


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0 if argv else 2
    verb, rest = argv[0], argv[1:]
    if verb == "enroll" and not rest:
        return enroll()
    if verb == "sign" and len(rest) == 1:
        proof = sign(rest[0])
        print(proof)
        return 0 if proof else 3
    if verb == "accept" and len(rest) in (2, 3):
        return 0 if accept(*rest) else 1
    if verb == "keep" and len(rest) == 3:
        keep(*rest)
        return 0
    if verb == "claims" and len(rest) == 1:
        return 0 if claims_voice(rest[0]) else 1
    print("usage: voice_word.py enroll | sign <text> | accept <proof> <text> [purpose]", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
