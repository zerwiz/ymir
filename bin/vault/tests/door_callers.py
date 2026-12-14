#!/usr/bin/env python3
"""door_callers.py — every caller that still reads a value off the secrets door's stdout.

    door_callers.py <repo>     one `file:line: text` for each, nothing when there is none

A call is `emit` / `get` / `--get` handed to the door, however the door is named: by its
file name, through a variable (`str(door), "emit"`, `"$HODD" get`), or over a secrets
path. A call that names `--out` is the new way and passes.
"""
import re
import subprocess
import sys
from pathlib import Path

SKIP = (":!docs", ":!*.md", ":!*test*", ":!bin/vault/hodd.sh", ":!bin/vault/hodd-set.sh",
        ":!bin/vault/hodd-lib.sh", ":!bin/vault/hodd_read.py")
DOOR = r"hodd(?:-set)?\.sh"
VERB = r"""["']?(?:emit|get|--get)\b["']?"""
# names given the door: `X=…/hodd.sh`, `X = … "hodd.sh"`, `for door in (… "hodd.sh",):`
NAMED = re.compile(r"""(?:\bfor\s+(\w+)\s+in\b|\b(\w+)\s*(?::[^=]*)?=(?!=))[^\n]*""" + DOOR)


def patterns(text):
    found = [re.compile(DOOR + r"""["')]*\s*,\s*["'](?:emit|get|--get)["']"""),  # an argv list
             re.compile(r"""hodd\.sh["']? +(?:emit|get)\b"""),                  # a shell line
             re.compile(r"""hodd-set\.sh["']? +--get +["']?[A-Z_$]"""),
             re.compile(r"""(?<![\w-])""" + VERB + r"""[\s,]+["']?(?:\S*/)?(?:secrets|tenants)/""")]
    for groups in NAMED.findall(text):
        name = re.escape(groups[0] or groups[1])
        found.append(re.compile(
            r"""(?:\$\{?%s\b[^}\s"']*\}?["']?|\b(?:str|fspath)\(\s*%s\s*\)|\[\s*%s\s*,)[\s,]*%s""" % (name, name, name, VERB)))
    return found


def main(root):
    listed = subprocess.run(["git", "-C", root, "grep", "-lE", r"hodd|secrets/|tenants/", "--", *SKIP],
                            capture_output=True, text=True, check=False).stdout.split("\n")
    for rel in filter(None, listed):
        text = (Path(root) / rel).read_text(encoding="utf-8", errors="replace")
        lines = text.split("\n")
        # over the whole text, so a call whose arguments wrap onto the next line is still one call
        for number in sorted({text.count("\n", 0, m.start()) for p in patterns(text) for m in p.finditer(text)}):
            line = lines[number]
            # the call and the two lines that may carry the rest of its arguments
            if not line.lstrip().startswith(("#", "//", "*")) and "--out" not in "\n".join(lines[number:number + 3]):
                print(f"{rel}:{number + 1}: {line.strip()}")


if __name__ == "__main__":
    main(sys.argv[1])
