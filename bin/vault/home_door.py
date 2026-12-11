#!/usr/bin/env python3
# card:
#   id: home-door
#   does: the heart's door to the private home, and the seat's client for it (journal, backup, migration)
#   when: write the home through the heart; how deep is the journal; is the home backup fresh
#   run: python3 bin/vault/home_door.py status
#   effect: write, network
#   test: tests/core/test_homedoor.py
# end card
"""home_door.py — run `python3 bin/vault/home_door.py --help`. The code is ymir/homedoor/."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from ymir.homedoor.cli import main  # noqa: E402

if __name__ == "__main__":
    args = sys.argv[1:]
    # `help` is the same as the flag; argparse prints the verbs and exits before anything runs
    sys.exit(main(["--help"] if args[:1] == ["help"] else args))
