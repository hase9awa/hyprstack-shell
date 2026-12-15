#!/usr/bin/env python3
"""Exercise the Keyboard settings page in a nested session.

Run with HYPRSTACK_TEST_PREFIX pointing at a staged installation.
Requires Hyprland 0.57 and an existing Wayland session.
Covers the shortcut the settings app owns: it has to show up once, in its
own section, without the read-only hint the unknown binds carry; the
Command and Name fields have to land on the right keys of shell.json; and
an edit has to reach the compositor without a pause the user can feel.
"""
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import time


HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[1] / "shell"
KEYBOARD_PAGE = 9


def main():
    if "--private-bus" not in sys.argv:
        subprocess.run(["dbus-run-session", "--", sys.executable, __file__, "--private-bus"], check=True)
        return
    prefix = Path(os.environ["HYPRSTACK_TEST_PREFIX"])
    qs = os.environ.get("HYPRSTACK_TEST_QS", "qs")
    parent = dict(os.environ)
    base = Path(tempfile.mkdtemp(prefix="hsk-"))
    print("Artifacts:", base, flush=True)
    runtime, home = base / "r", base / "home"
    runtime.mkdir(mode=0o700)
    home.mkdir()
    config = base / "config"
    prefs = config / "hyprstack"
    prefs.mkdir(parents=True)
    shutil.copytree(SOURCE / "assets/hyprland/config", config / "hypr")
    user_config = prefix / "share/hyprstack/defaults/hyprstack/hypr-user.lua"
    (prefs / "hypr-user.lua").write_text(
        'hl.monitor({output="",mode="1280x800@60",position="0x0",scale=1})\n'
        'hl.config({input={follow_mouse=0},cursor={no_warps=true}})\n'
        'dofile(' + json.dumps(str(user_config)) + ')\n')
    # The custom shortcut the page has to present as its own, editable row.
    (prefs / "shell.json").write_text(json.dumps({"keyboard": {"shortcuts": [
        {"command": "kitty", "description": "Test bind", "keys": ["SUPER + F6", "SUPER + Q"]}]}}))
    shell = base / "shell"
    shell.mkdir()
    for name in ["services", "components", "modules", "assets", "utils"]:
        (shell / name).symlink_to(SOURCE / name)
    (shell / "shell.qml").symlink_to(HERE / "keybinds_shell.qml")
    entry = base / "hyprland.lua"
    entry.write_text('local on=hl.on; hl.on=function(name,callback) '
        'if name~="hyprland.start" then return on(name,callback) end end\n'
        'dofile(' + json.dumps(str(config / "hypr/hyprland.lua")) + ')\nhl.on=on\n')
    display = Path(parent["WAYLAND_DISPLAY"])
    if not display.is_absolute():
        display = Path(parent["XDG_RUNTIME_DIR"]) / display
    env = dict(parent, HOME=str(home), XDG_RUNTIME_DIR=str(runtime),
               XDG_CONFIG_HOME=str(config), XDG_DATA_HOME=str(base / "data"),
               XDG_CACHE_HOME=str(base / "cache"), XDG_STATE_HOME=str(base / "state"),
               HYPRSTACK_TITLEBAR_PLUGIN=str(prefix / "share/hyprstack/native/hyprstack-bars.so"),
               HYPRSTACK_DATA_DIR=str(prefix / "share/hyprstack"),
               HYPRSTACK_LIB_DIR=str(prefix / "share/hyprstack/lib"),
               QML_IMPORT_PATH=str(prefix / "share/hyprstack/qml"),
               QML2_IMPORT_PATH=str(prefix / "share/hyprstack/qml"),
               WAYLAND_DISPLAY=str(display), AQ_DRM_DEVICES="/dev/null", HYPRSTACK_NESTED="1",
               QT_QPA_PLATFORM="wayland", DBUS_SYSTEM_BUS_ADDRESS=parent["DBUS_SESSION_BUS_ADDRESS"])
    env.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
    children = []

    def launch(command, name):
        with (base / (name + ".log")).open("w") as log:
            process = subprocess.Popen(command, env=env, stdout=log, stderr=log, start_new_session=True)
        children.append(process)
        return process

    def run(command):
        return subprocess.check_output(command, env=env, text=True, timeout=10).strip()

    def wait(check, label, timeout=20):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            result = check()
            if result:
                return result
            time.sleep(.05)
        raise AssertionError("Timed out: " + label)

    def ctl(*args):
        return run(["hyprctl", *args])

    def ipc(method, *args):
        return run([qs, "ipc", "-p", str(shell), "call", "--", "keybindsTest", method, *args])

    def status():
        try:
            return json.loads(ipc("status"))
        except (subprocess.CalledProcessError, json.JSONDecodeError):
            return {}

    def binds():
        try:
            return json.loads(ctl("-j", "binds"))
        except (subprocess.CalledProcessError, json.JSONDecodeError):
            return []

    def has_bind(description):
        return any(b.get("description") == description for b in binds())

    def stored():
        path = prefs / "shell.json"
        try:
            return json.loads(path.read_text())
        except (OSError, json.JSONDecodeError):
            return {}

    def shortcut(index=0):
        return (stored().get("keyboard", {}).get("shortcuts") or [None] * (index + 1))[index] or {}

    def live_rows(state):
        return [r for r in state.get("rows", []) if r["name"].startswith("keyboardShortcut_live_")]

    try:
        launch(["Hyprland", "-c", str(entry)], "compositor")
        sock = wait(lambda: next((runtime / "hypr").glob("*/.socket.sock"), None), "compositor")
        env["HYPRLAND_INSTANCE_SIGNATURE"] = sock.parent.name
        env["WAYLAND_DISPLAY"] = str(wait(lambda: next((p for p in runtime.glob("wayland-*") if p.is_socket()), None), "display"))
        subprocess.run(["dbus-update-activation-environment", *[k for k in env
            if k.startswith("XDG_") or k in ["HOME", "WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE",
                                             "DBUS_SYSTEM_BUS_ADDRESS"]]], env=env, check=True)
        launch([qs, "--path", str(shell), "--no-duplicate", "--no-color"], "shell")
        wait(lambda: has_bind("Test bind"), "the stored shortcut reaches the compositor")
        print("PASS: shell.json shortcut is bound by the Lua config", flush=True)

        ipc("open")
        ipc("goto", str(KEYBOARD_PAGE))

        def page_ready():
            state = status()
            if state.get("visible") and state.get("page") == KEYBOARD_PAGE and state.get("custom"):
                return state
            return None

        state = wait(page_ready, "keyboard page open")
        assert 0 < state["layoutsHeight"] < 150, state["layoutsHeight"]
        print("PASS: keyboard page opens with a compact layouts box", flush=True)

        # The default binds mix keyboard, mouse button and wheel
        # combinations of one action; all of them belong on its row.
        rows = {row["name"]: row for row in state["rows"]}
        for name in ("keyboardShortcut_kbPrevWs", "keyboardShortcut_kbNextWs",
                     "keyboardShortcut_kbMoveWindow"):
            row = rows.get(name)
            text = " ".join(row["texts"]).lower() if row else ""
            assert row and any(word in text for word in ("mouse", "wheel", "мыш", "колес")), row
        print("PASS: mouse buttons and the wheel show on their rows", flush=True)

        # The launcher is a modifier row with a fixed suffix: pressing Super
        # first must not end the recording before the real key arrives.
        ipc("recordLauncher")

        def launcher_override():
            for item in stored().get("keyboard", {}).get("binds", []) or []:
                if item.get("id") == "kbLauncher":
                    return item
            return None

        override = wait(launcher_override, "the launcher override is stored")
        assert "SUPER + F7" in (override.get("keys") or []), override
        print("PASS: a suffix row records a full key combination", flush=True)

        # The layout menu and its ~100 items are built on the first press,
        # not while the page opens.
        assert not state["menuBuilt"], state
        assert not state["menuItems"], state
        ipc("click", "keyboardAddLayout")
        menu = wait(lambda: (lambda s: s if s["menuExpanded"] and s["menuItems"] > 0 else None)(status()),
                    "the layout menu opens")
        assert menu["menuBuilt"], menu
        print(f"PASS: the layout menu builds on first press with {menu['menuItems']} items", flush=True)

        # The catalogue still drives the top list.
        assert any(not r["name"].startswith("keyboardShortcut_live_") for r in state["rows"]), state["rows"]
        # ...while the shortcut this app owns is not repeated there with the
        # "change it in your Hyprland configuration" hint.
        duplicates = [r for r in live_rows(state)
                      if any("Test bind" in text or "F6" in text for text in r["texts"])]
        assert not duplicates, duplicates
        print("PASS: the stored shortcut is not duplicated in the shortcut list", flush=True)

        custom = state["custom"]
        assert len(custom) == 1, custom
        assert "Test bind" in custom[0]["texts"], custom[0]["texts"]
        assert any("F6" in text for text in custom[0]["texts"]), custom[0]["texts"]
        print("PASS: the stored shortcut shows in its own section", flush=True)

        # SUPER + Q is also Close window: both rows have to say so.
        assert custom[0]["conflicts"], custom[0]
        close = next((r for r in state["rows"] if r["name"] == "keyboardShortcut_kbCloseWindow"), None)
        assert close and close["conflicts"], close
        print("PASS: a shared combination is marked on both rows", flush=True)

        # The two fields are what they say they are.
        assert state["command"] == "kitty", state["command"]
        assert state["name"] == "Test bind", state["name"]
        print("PASS: Command and Name show the stored values", flush=True)

        ipc("setField", "keyboardCommand_0", "true")
        wait(lambda: shortcut()["command"] == "true", "command stored in shell.json")
        assert shortcut()["description"] == "Test bind", shortcut()
        print("PASS: Command edits the command", flush=True)

        started = time.monotonic()
        ipc("setField", "keyboardName_0", "Renamed bind")
        wait(lambda: shortcut().get("description") == "Renamed bind", "name stored in shell.json")
        wait(lambda: has_bind("Renamed bind"), "the rename reaches the compositor")
        elapsed = time.monotonic() - started
        print(f"PASS: an edit reaches the compositor in {elapsed:.2f}s", flush=True)
        assert elapsed < 1.0, elapsed

        state = status()
        duplicates = [r for r in live_rows(state)
                      if any("Renamed bind" in text or "F6" in text for text in r["texts"])]
        assert not duplicates, duplicates
        assert state["custom"] and "Renamed bind" in state["custom"][0]["texts"], state["custom"]
        print("PASS: the renamed shortcut is still shown once", flush=True)

        ipc("click", "keyboardRestoreDefaults")
        wait(lambda: not shortcut(0), "Restore defaults clears the shortcuts")
        wait(lambda: not status().get("custom"), "the custom section empties out")
        print("PASS: Restore defaults clears the custom shortcuts", flush=True)

        log = (base / "shell.log").read_text()
        errors = [line for line in log.splitlines()
                  if "ReferenceError" in line or "TypeError" in line or "is not defined" in line]
        assert not errors, "\n".join(errors)
        print("PASS: no QML errors on the keyboard page", flush=True)
    finally:
        for child in children:
            try:
                os.killpg(child.pid, signal.SIGTERM)
            except (ProcessLookupError, PermissionError):
                pass
        for child in children:
            try:
                child.wait(timeout=5)
            except subprocess.TimeoutExpired:
                os.killpg(child.pid, signal.SIGKILL)


if __name__ == "__main__":
    main()
