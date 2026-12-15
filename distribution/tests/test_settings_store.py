"""Profile migration and updates shared by Hyprland and the shell."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

STORE = Path(__file__).resolve().parents[2] / "shell/assets/settings_store.py"


class SettingsStoreTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = Path(temporary.name) / "hyprstack"
        self.directory.mkdir()
        self.profile = self.directory / "shell.json"
        self.env = dict(os.environ, XDG_CONFIG_HOME=temporary.name)

    def update(self, *args, check=True):
        return subprocess.run([STORE, *args], env=self.env, check=check, capture_output=True)

    def test_import_only_once_and_preserve_existing_sections(self):
        legacy = self.directory / "tiling.json"
        legacy.write_text('{"gaps":false}')
        (self.directory / "effects.json").write_text('{"blur":true}')
        monitor = self.directory / "monitors" / "TEST-1"
        monitor.mkdir(parents=True)
        (monitor / "shell.json").write_text('{"bar":{"entries":[]}}')
        (monitor / "shell-tokens.json").write_text('{"custom":42}')
        original = {"preferences": {"effects": {"blur": False}}, "unknown": "данные",
                    "keybinds": {"Shell: Open launcher": {"SUPER + D": False}}}
        self.profile.write_text(json.dumps(original))
        self.update()
        data = json.loads(self.profile.read_text())
        self.assertEqual(data["schemaVersion"], 1)
        self.assertEqual(data["preferences"], {"effects": {"blur": False}, "tiling": {"gaps": False}})
        self.assertEqual(data["monitors"]["TEST-1"], {"bar": {"entries": []}})
        self.assertEqual(data["monitorTokens"]["TEST-1"], {"custom": 42})
        self.assertEqual(data["keybinds"], original["keybinds"])
        self.assertEqual(data["unknown"], original["unknown"])
        self.assertEqual(legacy.read_text(), '{"gaps":false}')
        legacy.write_text('{"gaps":true}')
        modified = self.profile.stat().st_mtime_ns
        self.update()
        self.assertEqual(self.profile.stat().st_mtime_ns, modified)
        self.assertEqual(json.loads(self.profile.read_text()), data)

    def test_update_preserves_symlink_permissions_and_sibling_settings(self):
        target = self.directory / "personal.json"
        target.write_text('{"preferences":{"tiling":{"gaps":false}}}')
        target.chmod(0o600)
        self.profile.symlink_to(target.name)
        self.update("tiling", '{"gapsIn":7}')
        self.assertTrue(self.profile.is_symlink())
        self.assertEqual(target.stat().st_mode & 0o777, 0o600)
        self.assertEqual(json.loads(target.read_text())["preferences"]["tiling"], {"gaps": False, "gapsIn": 7})

    def test_corrupt_profile_survives_failed_update(self):
        self.profile.write_text('{"appearance":')
        self.assertNotEqual(self.update("layouts", '{"mode":"scrolling"}', check=False).returncode, 0)
        self.assertEqual(self.profile.read_text(), '{"appearance":')
