"""Check the shell launcher without starting a desktop session."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


class ShellStartupTests(unittest.TestCase):
    def test_shell_allocator_defaults_respect_explicit_settings(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        wrapper = Path(__file__).resolve().parents[2] / "distribution/bin/hyprstack-shell"
        stub = Path(directory.name) / "qs"
        stub.write_text('#!/bin/sh\nprintf "%s|%s" "$MALLOC_CONF" "$HYPRSTACK_DEFAULT_MALLOC_CONF"\n')
        stub.chmod(0o755)
        env = dict(os.environ, PATH=directory.name + os.pathsep + os.environ["PATH"])
        env.pop("MALLOC_CONF", None)
        env.pop("HYPRSTACK_DEFAULT_MALLOC_CONF", None)
        value, marker = subprocess.check_output([wrapper], env=env, text=True).split("|")
        self.assertIn("narenas:", value)
        self.assertEqual(marker, "1")
        for value in ("", "narenas:7"):
            env["MALLOC_CONF"] = value
            self.assertEqual(subprocess.check_output([wrapper], env=env, text=True), value + "|")
