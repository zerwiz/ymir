#!/usr/bin/env python3
"""permissions.py — the one reader of <home>/config/permissions.yaml (plan 394). It writes nothing.

    permissions.sh path
    permissions.sh check
    permissions.sh get <dotted.key>
    permissions.sh effective [--project ID]
    permissions.sh explain <agent> [--on ROLE] [--project ID]
    permissions.sh gate spawn [--project ID] [--work plan|build|review|research]
    permissions.sh gate send < message.eml

Exit: 0 answered · 1 the file is invalid or cannot be judged (nothing is answered from it) · 2 usage ·
3 there is no permissions file, or the key is not set: the caller keeps its own setting.
A gate answers 0 allowed (also with no file) or 1 refused, with the reason on stderr; a file it cannot judge refuses.
Env: YMIR_PERMISSIONS names the file; else <home>/config/permissions.yaml.
"""
import email
import email.policy
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCHEMA = ROOT / "config/permissions.schema.json"
# What a door reads today. A section outside this table is declared, not enforced, and is said to be so.
READ_BY = {"review": {"harness", "model", "effort"},
           "merge": {"default_stage", "stages", "projects", "stage", "rule"},
           "tools": {"default", "projects", "mode"},
           "autonomy": {"stop"},
           "outbound": {"default", "never_say"}}
SPAWN = "bin/agents/eindri-start.sh and einherjar-spawn.sh"
SEND = "systems/snotra/services/letters/mail-send.sh"
READER = {"review": "bin/agents/eindri-review-spawn.sh", "merge": "bin/forge/judge-merge.sh",
          "tools": SPAWN, "autonomy": "bin/agents/eindri-start.sh (autonomy.stop only)", "outbound": SEND}
DEFAULT_STAGES = {"dev": "keeper", "stable": "click", "archived": "never"}
RULE_WORDS = {"keeper": "the reviewing machine merges on green gates and the judge's approval",
              "click": "the judge approves and the user merges",
              "never": "nothing merges"}


class Invalid(Exception):
    pass


def home() -> Path:
    r = subprocess.run(["bash", "-c", '. "$1" && ymir_home_root H && printf %s "$H"', "_",
                        str(ROOT / "bin/vault/hoard-lib.sh")], capture_output=True, text=True, timeout=30)
    if not r.stdout.strip():
        raise Invalid("the home could not be resolved (bin/vault/hoard-lib.sh)")
    return Path(r.stdout.strip())


def path() -> Path:
    named = os.environ.get("YMIR_PERMISSIONS")
    return Path(named) if named else home() / "config/permissions.yaml"


def load(file: Path | None = None) -> dict | None:
    """The validated file, None when there is none. Anything unreadable or unjudged raises Invalid."""
    file = file or path()
    if not file.exists() and not file.is_symlink():
        return None
    try:
        import jsonschema
        import yaml
    except ImportError as exc:
        raise Invalid(f"{file} cannot be judged: python module {exc.name} is not installed") from exc

    class Unique(yaml.SafeLoader):
        pass

    def mapping(loader, node, deep=False):
        keys = [loader.construct_object(k, deep=deep) for k, _ in node.value]
        twice = sorted({str(k) for k in keys if keys.count(k) > 1})
        if twice:  # a repeated key silently replaces the earlier one: a permission nobody can see
            raise Invalid(f"{file}: line {node.start_mark.line + 1}: the key {', '.join(twice)} is set twice")
        return yaml.SafeLoader.construct_mapping(loader, node, deep)

    Unique.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, mapping)
    try:
        doc = yaml.load(file.read_text(encoding="utf-8"), Loader=Unique)
    except (OSError, UnicodeDecodeError, yaml.YAMLError, TypeError) as exc:
        raise Invalid(f"{file} cannot be read: {' '.join(str(exc).split())}") from exc
    validator = jsonschema.Draft202012Validator(json.loads(SCHEMA.read_text(encoding="utf-8")))
    errors = sorted(validator.iter_errors(doc), key=lambda e: [str(p) for p in e.absolute_path])
    if errors:
        raise Invalid("\n".join(f"{file}: {'.'.join(str(p) for p in e.absolute_path) or '(top)'}: {e.message}"
                                for e in errors))
    return doc


def lifecycle(project: str) -> str:
    """The stage the project registry records for the project, or ""."""
    try:
        import yaml
        doc = yaml.load((home() / "hodd/identity/projects.yaml").read_text(encoding="utf-8"),
                        Loader=getattr(yaml, "CSafeLoader", yaml.SafeLoader)) or {}
        for row in doc.get("projects") or []:
            if row.get("id") == project:
                value = ((row.get("handling") or {}).get("lifecycle") or {}).get("value")
                return value if value in DEFAULT_STAGES else ""
    except (Invalid, ImportError, OSError, ValueError, AttributeError, TypeError):
        pass
    except Exception as exc:  # a registry that does not parse names no stage; the safe default follows
        if type(exc).__module__.split(".")[0] != "yaml":
            raise
    return ""


def merge_for(doc: dict, project: str) -> tuple[str, str, str, str]:
    """(stage, where the stage comes from, rule, where the rule comes from)."""
    merge = doc.get("merge") or {}
    own = (merge.get("projects") or {}).get(project) or {}
    if own.get("stage"):
        stage, stage_from = own["stage"], f"merge.projects.{project}.stage"
    elif project and lifecycle(project):
        stage, stage_from = lifecycle(project), "the project registry's lifecycle"
    elif merge.get("default_stage"):
        stage, stage_from = merge["default_stage"], "merge.default_stage"
    else:
        # No stage set keeps today's road (keeper), the same as no file at all: the fleet's standing rule is that the
        # heart merges. A stricter fallback waits for the operator's answer to plan 394 §6 question 1.
        stage, stage_from = "dev", "today's road (no stage is set)"
    if own.get("rule"):
        return stage, stage_from, own["rule"], f"merge.projects.{project}.rule"
    if (merge.get("stages") or {}).get(stage):
        return stage, stage_from, merge["stages"][stage], f"merge.stages.{stage}"
    return stage, stage_from, DEFAULT_STAGES[stage], "the shipped default"


def effective(doc: dict, project: str = "", agent: str = "") -> list[tuple[str, str, str]]:
    """[(setting, value, where it comes from)] with the safe default named where the file says nothing."""
    rows = []
    tools = doc.get("tools") or {}
    own = (tools.get("projects") or {}).get(project) or {}
    if own.get("mode"):
        rows.append(("tools.mode", own["mode"], f"tools.projects.{project}.mode"))
    elif tools.get("default"):
        rows.append(("tools.mode", tools["default"], "tools.default"))
    else:
        rows.append(("tools.mode", "ask", "the safe default"))
    stage, stage_from, rule, rule_from = merge_for(doc, project)
    rows += [("merge.stage", stage, stage_from), ("merge.rule", rule, rule_from)]
    autonomy = doc.get("autonomy") or {}
    if autonomy.get("stop"):
        rows.append(("autonomy", "ask", "autonomy.stop"))
    elif agent and (autonomy.get("agents") or {}).get(agent):
        rows.append(("autonomy", autonomy["agents"][agent], f"autonomy.agents.{agent}"))
    elif autonomy.get("default"):
        rows.append(("autonomy", autonomy["default"], "autonomy.default"))
    else:
        rows.append(("autonomy", "ask", "the safe default"))
    outbound = doc.get("outbound") or {}
    rows.append(("outbound", outbound.get("default", "ask"),
                 "outbound.default" if "default" in outbound else "the safe default"))
    if agent and agent in (outbound.get("senders") or {}):
        rows.append(("outbound.to", ", ".join(outbound["senders"][agent]) or "nobody", f"outbound.senders.{agent}"))
    for key, value in (doc.get("review") or {}).items():
        rows.append((f"review.{key}", value, f"review.{key}"))
    return rows


def unread(doc: dict) -> list[str]:
    out = []
    for section, value in doc.items():
        if section == "version":
            continue
        if section not in READ_BY:
            out.append(section)
        else:
            out += [f"{section}.{k}" for k in value if k not in READ_BY[section]]
    return out


def enforced(setting: str) -> str:
    section, _, key = setting.partition(".")
    return READER[section] if key in READ_BY.get(section, ()) else "nothing yet: declared, not enforced"


def gate_spawn(doc: dict, project: str, work: str) -> str:
    """Why no worker may be seated, or "". autonomy.stop stops every spawn; a read-only project takes no build."""
    if (doc.get("autonomy") or {}).get("stop"):
        return "autonomy.stop is set: no new worker is seated until you clear it"
    tools = doc.get("tools") or {}
    mode = ((tools.get("projects") or {}).get(project) or {}).get("mode") or tools.get("default")
    if mode == "read-only" and work not in ("plan", "review", "research"):
        where = f"tools.projects.{project}.mode" if ((tools.get("projects") or {}).get(project) or {}).get("mode") \
            else "tools.default"
        return f"{where} is read-only: only plan, review or research work may be sent (--work)"
    return ""


def gate_send(doc: dict, raw: bytes) -> str:
    """Why this letter may not leave, or "". Names the never_say entry by number, never its text."""
    outbound = doc.get("outbound") or {}
    if outbound.get("default") == "never":
        return "outbound.default is never: nothing is sent"
    phrases = outbound.get("never_say") or []
    if not phrases:
        return ""
    message = email.message_from_bytes(raw, policy=email.policy.default)
    words = [str(message.get(h, "")) for h in ("Subject", "To", "Cc", "Bcc")]
    for part in message.walk():
        words.append(part.get_filename() or "")
        if part.get_content_maintype() == "text":
            try:
                words.append(part.get_content())
            except (LookupError, ValueError):
                words.append((part.get_payload(decode=True) or b"").decode("utf-8", "replace"))
    flat = " ".join(" ".join(words).split()).casefold()
    hit = [str(i + 1) for i, phrase in enumerate(phrases) if " ".join(phrase.split()).casefold() in flat]
    return f"the letter carries outbound.never_say entry {', '.join(hit)}" if hit else ""


def table(name: str, head: str, rows: list[tuple]) -> None:
    print(f"{name}[{len(rows)}]{{{head}}}:")
    for row in rows:
        print("  " + ",".join('"' + str(v).replace('"', "'") + '"' for v in row))


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__)
        return 0 if argv else 2
    verb, rest, opts = argv[0], [], {}
    i = 1
    while i < len(argv):
        if argv[i] in ("--project", "--on", "--work") and i + 1 < len(argv):
            opts[argv[i][2:]] = argv[i + 1]
            i += 2
            continue
        if argv[i].startswith("-"):
            print(f"permissions: unknown argument {argv[i]}", file=sys.stderr)
            return 2
        rest.append(argv[i])
        i += 1
    need = {"path": 0, "check": 0, "effective": 0, "get": 1, "explain": 1, "gate": 1}
    if verb not in need or len(rest) != need[verb]:
        print("permissions: path | check | get <key> | effective [--project ID] | "
              "explain <agent> [--on ROLE] [--project ID] | gate spawn|send", file=sys.stderr)
        return 2
    try:
        file = path()
        if verb == "path":
            print(file)
            return 0
        doc = load(file)
        if verb == "gate":
            if rest[0] not in ("spawn", "send"):
                print("permissions: gate spawn | send", file=sys.stderr)
                return 2
            if doc is None:
                return 0
            why = gate_spawn(doc, opts.get("project", ""), opts.get("work", "")) if rest[0] == "spawn" \
                else gate_send(doc, sys.stdin.buffer.read())
            if why:
                print(f"permissions: REFUSED — {why} ({file})", file=sys.stderr)
                return 1
            return 0
        if doc is None:
            print(f"permissions: no file at {file} — every door keeps its own setting "
                  "(start from config/permissions.yaml.example)", file=sys.stderr)
            return 3
        if verb == "check":
            names = unread(doc)
            print(f"permissions: OK {file} version={doc['version']} sections={len(doc) - 1}")
            if names:
                print(f"permissions: declared but read by no door yet: {', '.join(names)}")
            return 0
        if verb == "get":
            node = doc
            for key in rest[0].split("."):
                if not isinstance(node, dict) or key not in node:
                    return 3
                node = node[key]
            print(node if isinstance(node, str) else json.dumps(node))
            return 0
        project = opts.get("project", "")
        agent = rest[0] if verb == "explain" else ""
        rows = effective(doc, project, agent)
        if verb == "effective":
            table("permissions", "setting,value,from,read_by", [(*r, enforced(r[0])) for r in rows])
            return 0
        role = opts.get("on", "")
        print(f"{agent}{f' on {role}' if role else ''}{f' in {project}' if project else ''}, by {file}:")
        reviews = (doc.get("review") or {}).get("role")
        if role and reviews:
            print(f"- reviews are for the role {reviews} (review.role); {role} "
                  f"{'is' if role == reviews else 'is not'} that role. No door enforces this yet.")
        for setting, value, source in rows:
            meaning = f" — {RULE_WORDS[value]}" if setting == "merge.rule" else ""
            print(f"- {setting} = {value}{meaning} (from {source}; read by {enforced(setting)})")
        return 0
    except Invalid as exc:
        print(f"permissions: REFUSED — {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
