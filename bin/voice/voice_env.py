"""This machine's own ~/.config/ymir/voice.env, read the way voice-door.sh reads it: the environment wins."""
import os


def load_machine_env() -> None:
    config = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    try:
        with open(os.path.join(config, "ymir", "voice.env"), encoding="utf-8") as f:
            lines = f.read().splitlines()
    except OSError:
        return
    for line in lines:
        key, sep, value = line.strip().partition("=")
        if sep and key.startswith("YMIR_VOICE_") and not os.environ.get(key):
            os.environ[key] = value.strip().strip("\"'")
