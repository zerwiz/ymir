"""The toolbox's /engine door raises the engine from the pin as it stands now (2026-12-06).

A toolbox started under one release must not raise the engine from that release after the pin
flips. `_engine_root()` is resolved at every press: $YMIR_RUNTIME_DIR, the home's runtime.env,
~/ymir-runtime, then the toolbox's own tree.
"""
import importlib.util
import os
import tempfile
import unittest
from pathlib import Path

TOOLBOX = Path(__file__).resolve().parents[1] / "bin" / "voice" / "voice-toolbox.py"


def _load():
    spec = importlib.util.spec_from_file_location("voice_toolbox", TOOLBOX)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _tree(base: Path) -> Path:
    door = base / "bin" / "voice"
    door.mkdir(parents=True)
    (door / "voice-door.sh").write_text("#!/usr/bin/env bash\n")
    return base


class EngineRoot(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.saved = {k: os.environ.get(k) for k in ("YMIR_RUNTIME_DIR", "YMIR_HOME", "HOME")}
        # a fake HOME with no ~/ymir-runtime, and an empty home, so only what each test sets counts
        os.environ["HOME"] = str(self.tmp / "user")
        (self.tmp / "user").mkdir()
        os.environ["YMIR_HOME"] = str(self.tmp / "home")
        (self.tmp / "home" / "config").mkdir(parents=True)
        os.environ.pop("YMIR_RUNTIME_DIR", None)
        self.mod = _load()

    def tearDown(self):
        for k, v in self.saved.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v

    def test_env_names_the_pin(self):
        pin = _tree(self.tmp / "pin")
        os.environ["YMIR_RUNTIME_DIR"] = str(pin)
        self.assertEqual(self.mod._engine_root(), pin.resolve())

    def test_runtime_env_is_read_at_each_press(self):
        conf = self.tmp / "home" / "config" / "runtime.env"
        old, new = _tree(self.tmp / "rel-old"), _tree(self.tmp / "rel-new")
        conf.write_text(f'YMIR_RUNTIME_DIR="{old}"\n')
        self.assertEqual(self.mod._engine_root(), old.resolve())
        conf.write_text(f'YMIR_RUNTIME_DIR="{new}"\n')  # the pin flips; the toolbox is not restarted
        self.assertEqual(self.mod._engine_root(), new.resolve())

    def test_runtime_env_expands_home(self):
        _tree(self.tmp / "user" / "ymir-pin")
        (self.tmp / "home" / "config" / "runtime.env").write_text('YMIR_RUNTIME_DIR="$HOME/ymir-pin"\n')
        self.assertEqual(self.mod._engine_root(), (self.tmp / "user" / "ymir-pin").resolve())

    def test_a_pin_without_the_door_falls_through_to_the_own_tree(self):
        os.environ["YMIR_RUNTIME_DIR"] = str(self.tmp / "nowhere")
        self.assertEqual(self.mod._engine_root(), self.mod.REPO)


if __name__ == "__main__":
    unittest.main()
