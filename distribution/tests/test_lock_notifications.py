"""Render real lock-screen notification rows on a nested display without locking the session."""
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest

QML = r'''import QtQuick
import Quickshell
import Hyprstack
import qs.modules.lock
import qs.services

ShellRoot {
    id: root
    settings.watchFiles: false
    Component.onCompleted: { AnimationClock.activate(); Notifs; }
    Component { id: sample; NotifData {} }
    FloatingWindow {
        visible: true
        implicitWidth: 480
        implicitHeight: 420
        Item {
            id: card
            width: 350
            NotifGroup { id: group; modelData: "Fixture" }
        }
    }
    Timer {
        property int step: 0
        interval: 80
        repeat: true
        running: true
        onTriggered: {
            if (step === 0) {
                for (let i = 0; i < 5; ++i) {
                    const n = sample.createObject(root, {
                        appName: "Fixture", summary: i === 1 ? "Hi" : "Very long title ".repeat(20),
                        body: "Тест & <body> 📷\n".repeat(90), expireTimeout: 0
                    });
                    Notifs.list = [...Notifs.list, n];
                }
            }
            if (step === 3) group.expanded = true;
            if (step < 10) card.width = step % 2 ? 214 : 412;
            if (++step === 15) {
                if (group.height > 0 && Notifs.list.filter(n => n.locks.size > 0).length === 5)
                    console.log("NOTIFICATION_ROWS_READY");
                Qt.quit();
            }
        }
    }
}'''


@unittest.skipUnless(os.environ.get("HYPRSTACK_TEST_PREFIX") and os.environ.get("WAYLAND_DISPLAY"),
                     "requires a staged installation and a Wayland display")
class LockNotifications(unittest.TestCase):
    def test_long_lines_relayout_without_polish_loop(self):
        data = Path(os.environ["HYPRSTACK_TEST_PREFIX"]).resolve() / "share/hyprstack"
        with tempfile.TemporaryDirectory() as temp:
            base = Path(temp)
            (base / "runtime").mkdir(mode=0o700)
            for name in ("modules", "components", "services", "utils", "assets"):
                (base / name).symlink_to(data / "shell" / name)
            (base / "shell.qml").write_text(QML)
            env = dict(os.environ, HOME=temp, XDG_RUNTIME_DIR=str(base / "runtime"),
                       XDG_CONFIG_HOME=temp, XDG_CACHE_HOME=temp, XDG_STATE_HOME=temp, XDG_DATA_HOME=temp,
                       QT_QPA_PLATFORM="wayland", AQ_DRM_DEVICES="/dev/null", HYPRSTACK_NESTED="1",
                       HYPRSTACK_LIB_DIR=str(data / "lib"), QML_IMPORT_PATH=str(data / "qml"))
            env.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
            env["WAYLAND_DISPLAY"] = str(Path(os.environ["XDG_RUNTIME_DIR"]) / os.environ["WAYLAND_DISPLAY"])
            config = base / "hyprland.lua"
            config.write_text('hl.monitor({output="",mode="1280x800@60",position="0x0",scale=1})\n')
            with subprocess.Popen(["Hyprland", "-c", str(config)], env=env, stdout=subprocess.DEVNULL,
                                  stderr=subprocess.DEVNULL) as compositor:
                try:
                    deadline = time.monotonic() + 10
                    while time.monotonic() < deadline and compositor.poll() is None:
                        sockets = [p for p in (base / "runtime").glob("wayland-*") if p.is_socket()]
                        if sockets:
                            break
                        time.sleep(.05)
                    else:
                        self.fail("Nested compositor failed to start")
                    env["WAYLAND_DISPLAY"] = str(sockets[0])
                    result = subprocess.run(["dbus-run-session", "--", os.environ.get("HYPRSTACK_TEST_QS", "qs"),
                                             "-p", temp, "--no-color"], env=env, text=True, capture_output=True, timeout=12)
                finally:
                    compositor.terminate()
            output = result.stdout + result.stderr
            self.assertNotIn("polish()", output, output[-1500:])
            self.assertIn("NOTIFICATION_ROWS_READY", output, output[-1500:])
