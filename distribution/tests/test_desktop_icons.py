#!/usr/bin/env python3
"""Exercise desktop icons on a disposable Wayland display and private D-Bus.

Uses the same HYPRSTACK_TEST_PREFIX, _QS and _POINTER as test_filedialog.py.
HYPRSTACK_TEST_KEYBOARD may point at a built wayland_test_keyboard helper
(wayland-client, xkbcommon and the scanner-generated header for
virtual-keyboard.xml); the keyboard checks are skipped without it.
No pointer events reach the user's session.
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


def main():
    if "--private-bus" not in sys.argv:
        subprocess.run(["dbus-run-session", "--", sys.executable, __file__, "--private-bus"], check=True)
        return
    prefix = Path(os.environ["HYPRSTACK_TEST_PREFIX"])
    pointer = os.environ["HYPRSTACK_TEST_POINTER"]
    keyboard = os.environ.get("HYPRSTACK_TEST_KEYBOARD", "")
    qs = os.environ["HYPRSTACK_TEST_QS"]
    parent = dict(os.environ)
    base = Path(tempfile.mkdtemp(prefix="hs-icons-"))
    print("Artifacts:", base, flush=True)
    runtime, home = base / "r", base / "home"
    runtime.mkdir(mode=0o700)
    desktop = home / "Desktop"
    desktop.mkdir(parents=True)
    for name in ["alpha.txt", "beta.txt", "gamma.txt"]:
        (desktop / name).write_text("test contents")
    (desktop / "Project").mkdir()
    # A fake installed application that records the file it was opened with.
    apps = base / "data" / "applications"
    apps.mkdir(parents=True)
    marker = base / "launched.txt"
    launcher = base / "marker.sh"
    launcher.write_text(f'#!/bin/sh\nprintf %s "$1" > {marker}\n')
    launcher.chmod(0o755)
    (apps / "marker.desktop").write_text(
        "[Desktop Entry]\nType=Application\nName=Marker App\nExec=" + str(launcher) + "\n")
    config = base / "config"
    prefs = config / "hyprstack"
    prefs.mkdir(parents=True)
    shutil.copytree(SOURCE / "assets/hyprland/config", config / "hypr")
    (prefs / "hypr-user.lua").write_text(
        'dofile(' + json.dumps(str(SOURCE / "assets/hyprland/layouts.lua")) + ')\n'
        'hl.monitor({output="",mode="1280x800@60",position="0x0",scale=1})\n'
        'hl.config({input={follow_mouse=0,resolve_binds_by_sym=true},cursor={no_warps=true}})\n')
    profile = prefs / "shell.json"
    def write_profile(preferences):
        profile.write_text(json.dumps({"schemaVersion": 1, "preferences": preferences}))
    def set_layout(mode):
        time.sleep(.8)  # Let the shell's debounced save land before editing its file.
        data = json.loads(profile.read_text())
        data.setdefault("preferences", {})["layouts"] = {"mode": mode}
        profile.write_text(json.dumps(data))
    def set_primary(name):
        time.sleep(.8)
        data = json.loads(profile.read_text())
        data.setdefault("display", {})["primaryMonitor"] = name
        profile.write_text(json.dumps(data))
    write_profile({"layouts": {"mode": "stacking"}})
    profile.write_text(json.dumps({"schemaVersion": 1,
        "preferences": {"layouts": {"mode": "stacking"}},
        "background": {"desktopIcons": {"enabled": True}}}))
    shell = base / "shell"
    shell.mkdir()
    for name in ["services", "components", "modules", "assets", "utils"]:
        (shell / name).symlink_to(SOURCE / name)
    shutil.copy(HERE / "desktop_icons_shell.qml", shell / "shell.qml")
    entry = base / "hyprland.lua"
    entry.write_text('local on=hl.on; hl.on=function(name,callback) '
        'if name~="hyprland.start" then return on(name,callback) end end\n'
        'dofile(' + json.dumps(str(config / "hypr/hyprland.lua")) + ')\nhl.on=on\n')
    display = Path(parent["WAYLAND_DISPLAY"])
    if not display.is_absolute(): display = Path(parent["XDG_RUNTIME_DIR"]) / display
    env = dict(parent, HOME=str(home), XDG_RUNTIME_DIR=str(runtime),
        XDG_CONFIG_HOME=str(config), XDG_DATA_HOME=str(base / "data"),
        XDG_CACHE_HOME=str(base / "cache"), XDG_STATE_HOME=str(base / "state"),
        HYPRSTACK_TITLEBAR_PLUGIN=str(prefix / "share/hyprstack/native/hyprstack-bars.so"),
        HYPRSTACK_LIB_DIR=str(prefix / "share/hyprstack/lib"),
        HYPRSTACK_DATA_DIR=str(prefix / "share/hyprstack"),
        QML_IMPORT_PATH=str(prefix / "share/hyprstack/qml"),
        QML2_IMPORT_PATH=str(prefix / "share/hyprstack/qml"),
        WAYLAND_DISPLAY=str(display), AQ_DRM_DEVICES="/dev/null", HYPRSTACK_NESTED="1",
        QT_QPA_PLATFORM="wayland", DBUS_SYSTEM_BUS_ADDRESS=parent["DBUS_SESSION_BUS_ADDRESS"])
    env.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
    children = []

    def launch(command, name):
        with (base / (name + ".log")).open("w") as log:
            proc = subprocess.Popen(command, env=env, stdout=log, stderr=log, start_new_session=True)
        children.append(proc)
        return proc

    def run(command):
        return subprocess.check_output(command, env=env, text=True, timeout=10).strip()

    def wait(check, label, timeout=20):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            try:
                value = check()
            except (OSError, subprocess.SubprocessError, KeyError, ValueError):
                value = None
            if value: return value
            time.sleep(.08)
        raise AssertionError("Timed out: " + label)

    def ipc(method, *args):
        return run([qs, "ipc", "-p", str(shell), "call", "--", "desktopIconsTest", method, *map(str, args)])
    def status(): return json.loads(ipc("status"))
    def ctl(*args): return run(["hyprctl", *args])
    def names(): return sorted(Path(icon["path"]).name for icon in status()["icons"])
    def layout(): return status()["layout"]
    def positions(screen):
        path = prefs / "monitors" / screen / "desktop-icons.json"
        return json.loads(path.read_text()) if path.exists() else {}
    def click(name):
        time.sleep(.3)
        pos = wait(lambda: json.loads(ipc("rect", name)), name)
        layers = [layer for monitor in json.loads(ctl("-j", "layers")).values()
            for level in monitor["levels"].values() for layer in level]
        layer = next(layer for layer in layers if layer["namespace"] == "hyprstack-background")
        run([pointer, str(round(pos["x"] + layer["x"])), str(round(pos["y"] + layer["y"])),
            str(round(status()["width"])), str(round(status()["height"]))])
    def click_point(x, y):
        time.sleep(.3)
        run([pointer, str(round(x)), str(round(y)), str(round(status()["width"])), str(round(status()["height"]))])
    def close_menu():
        # A click outside the menu panel closes it; the panel can cover most
        # of a small screen, so its real bounds decide the point.
        rect = wait(lambda: json.loads(ipc("menuRect")) if ipc("menuRect") != "null" else None, "menu panel")
        width, height = status()["width"], status()["height"]
        def inside(point):
            return rect["x"] <= point[0] <= rect["x"] + rect["w"] \
                and rect["y"] <= point[1] <= rect["y"] + rect["h"]
        outside = [point for point in [(4, height - 4), (width - 4, height - 4), (4, 4), (width - 4, 4)]
            if not inside(point)]
        # On a tiny display the menu can cover everything, with no outside
        # point left to click.
        if outside:
            click_point(*outside[0])
        else:
            ipc("closeMenu")
    def wl_copy(contents, mime="text/uri-list"):
        subprocess.run(["wl-copy", "--type", mime], input=contents, text=True, env=env, check=True)
        time.sleep(.3)
    def key(combo):
        run([keyboard, combo])
        time.sleep(.3)

    focused = json.loads(subprocess.check_output(["hyprctl", "-j", "activewindow"], text=True))
    try:
        launch(["Hyprland", "-c", str(entry)], "compositor")
        sock = wait(lambda: next((runtime / "hypr").glob("*/.socket.sock"), None), "compositor")
        env["HYPRLAND_INSTANCE_SIGNATURE"] = sock.parent.name
        env["WAYLAND_DISPLAY"] = str(wait(lambda: next((p for p in runtime.glob("wayland-*") if p.is_socket()), None), "display"))
        # Keep Qt's pointer seat across separate synthetic clicks on headless displays.
        launch([pointer, "--keep-pointer"], "seat")
        wait(lambda: (base / "seat.log").read_text().strip() == "ready", "virtual pointer seat")
        subprocess.run(["dbus-update-activation-environment", *[k for k in env
            if k.startswith("XDG_") or k in ["HOME", "WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE",
                "DBUS_SYSTEM_BUS_ADDRESS"]]], env=env, check=True)
        shell_proc = launch([qs, "--path", str(shell), "--no-duplicate", "--no-color"], "shell")
        wait(lambda: status()["view"], "desktop icons view")
        wait(lambda: names() == ["Project", "alpha.txt", "beta.txt", "gamma.txt"], "icon grid")
        assert status()["stacking"] and status()["visible"]
        assert all(icon["icon"] for icon in status()["icons"]), status()["icons"]
        rows = status()["rows"]
        for index, name in enumerate(["Project", "alpha.txt", "beta.txt", "gamma.txt"]):
            assert layout()["/".join([str(desktop), name])] == [index // rows, index % rows], \
                (layout(), status()["width"], status()["height"], status()["columns"], rows)
        print("PASS: icons from ~/Desktop fill the first column in order", flush=True)

        base_cell = status()["cell"]["width"]
        ipc("emptyMenu")
        wait(lambda: status()["sizeSlider"], "size slider in the menu")
        # Drag-free real click near the right end of the slider.
        slider = json.loads(ipc("sliderRect"))
        click_point(slider["x"] + slider["w"] * 0.8, slider["y"] + slider["h"] / 2)
        wait(lambda: status()["size"] > 52, "icon size applied")
        wait(lambda: status()["cell"]["width"] > base_cell, "icon cells grow")
        wait(lambda: json.loads(profile.read_text()).get("background", {}).get("desktopIcons", {}).get("iconSize") > 52,
            "saved icon size")
        ipc("setIconSize", 52)
        wait(lambda: abs(status()["cell"]["width"] - base_cell) < 1, "icon size restored")
        ipc("closeMenu")
        print("PASS: the desktop menu slider changes and saves the icon size", flush=True)

        def empty_click():
            click_point(status()["width"] - 20, status()["height"] - 20)

        click("desktopIcon_alpha.txt")
        wait(lambda: status()["selection"] == [str(desktop / "alpha.txt")], "pointer selection")
        empty_click()
        wait(lambda: status()["selection"] == [], "empty area clears selection")
        print("PASS: pointer selection and deselection on the background layer", flush=True)

        if keyboard:
            # The desktop takes keys after a click and while the pointer stays
            # on it, through the top layer bridge.
            click("desktopIcon_alpha.txt")
            wait(lambda: status()["selection"] == [str(desktop / "alpha.txt")], "pointer back on the icon")
            key("ctrl+c")
            wait(lambda: status()["clipboard"]["paths"] == [str(desktop / "alpha.txt")], "Ctrl+C copies")
            key("ctrl+v")
            wait(lambda: (desktop / "alpha (2).txt").exists(), "Ctrl+V pastes")
            wait(lambda: "alpha (2).txt" in names(), "pasted shortcut icon")
            key("ctrl+a")
            wait(lambda: len(status()["selection"]) == status()["screens"][0]["icons"],
                "Ctrl+A selects everything")
            key("escape")
            wait(lambda: status()["selection"] == [], "Escape clears the selection")
            print("PASS: Ctrl+C, Ctrl+V, Ctrl+A and Escape reach the desktop", flush=True)

        ipc("menuAt", str(desktop / "alpha.txt"))
        wait(lambda: status()["menu"] and status()["menuPath"] == str(desktop / "alpha.txt"), "context menu")
        close_menu()
        wait(lambda: not status()["menu"], "context menu closes")
        print("PASS: context menu for the right-clicked icon", flush=True)

        project_cell = layout()[str(desktop / "Project")]
        gamma_cell = layout()[str(desktop / "gamma.txt")]
        ipc("move", str(desktop / "gamma.txt"), project_cell[0], project_cell[1])
        wait(lambda: layout()[str(desktop / "gamma.txt")] == project_cell, "dropped cell")
        assert layout()[str(desktop / "Project")] == gamma_cell, layout()
        screen = run(["hyprctl", "-j", "monitors"])
        screen_name = json.loads(screen)[0]["name"]
        wait(lambda: positions(screen_name).get(str(desktop / "gamma.txt")) == project_cell,
            "saved cells")
        print("PASS: moving an icon swaps cells and persists them", flush=True)

        ipc("move", str(desktop / "alpha.txt"), 1, 0)
        wait(lambda: layout()[str(desktop / "alpha.txt")] == [1, 0], "renamed source cell")
        ipc("rename", str(desktop / "alpha.txt"), "renamed.txt")
        wait(lambda: (desktop / "renamed.txt").exists(), "renamed file")
        wait(lambda: "renamed.txt" in names() and "alpha.txt" not in names(), "renamed icon")
        wait(lambda: positions(screen_name).get(str(desktop / "renamed.txt")) == [1, 0],
            "renamed cell")
        assert str(desktop / "alpha.txt") not in positions(screen_name)
        print("PASS: renaming updates the icon and its saved cell", flush=True)

        ipc("move", str(desktop / "beta.txt"), 1, 1)
        wait(lambda: positions(screen_name).get(str(desktop / "beta.txt")) == [1, 1],
            "trash source cell")
        ipc("trash", str(desktop / "beta.txt"))
        wait(lambda: not (desktop / "beta.txt").exists(), "trashed file")
        wait(lambda: "beta.txt" not in names(), "trashed icon")
        wait(lambda: str(desktop / "beta.txt") not in positions(screen_name), "trashed cell")
        print("PASS: moving an icon to Trash forgets it", flush=True)

        (desktop / "steam.desktop").write_text(
            "[Desktop Entry]\nName=Steam\nIcon=folder-download\nType=Application\n"
            "\n[Desktop Action Store]\nName=Store\nIcon=folder-music\n")
        wait(lambda: "steam.desktop" in names(), "shortcut appears")
        wait(lambda: any(icon["label"] == "Steam" for icon in status()["icons"]), "shortcut label")
        wait(lambda: any("folder-download" in icon["icon"] for icon in status()["icons"]), "shortcut icon")
        assert all("folder-music" not in icon["icon"] for icon in status()["icons"])
        print("PASS: shortcuts use their Name and Icon", flush=True)

        ipc("menuAt", str(desktop / "steam.desktop"))
        wait(lambda: status()["menu"], "shortcut menu")
        assert "open-with" not in status()["menuActions"], status()["menuActions"]
        ipc("menuAt", str(desktop / "Project"))
        assert "open-with" not in status()["menuActions"], status()["menuActions"]
        ipc("menuAt", str(desktop / "gamma.txt"))
        wait(lambda: "open-with" in status()["menuActions"], "open with entry")
        ipc("action", "open-with")
        wait(lambda: status()["picker"], "app picker")
        wait(lambda: "marker" in status()["appChoices"], "installed applications")
        ipc("setAppSearch", "Marker")
        wait(lambda: status()["appChoices"] == ["marker"], "filtered applications")
        ipc("chooseApp", "marker")
        wait(lambda: marker.exists() and marker.read_text() == str(desktop / "gamma.txt"), "application launched")
        print("PASS: Open with launches the chosen application on the file", flush=True)

        # A plain launcher run carries no file argument, not the word
        # "undefined" that a typed optional parameter would produce.
        marker.unlink()
        ipc("launchApp", "marker")
        wait(lambda: marker.exists(), "launcher started the application")
        time.sleep(.5)
        assert marker.read_text() == "", marker.read_text()
        print("PASS: launching an application passes no argument", flush=True)

        (desktop / "nested.txt").write_text("nested")
        wait(lambda: "nested.txt" in names(), "nested source icon")
        ipc("moveInto", str(desktop / "Project"), str(desktop / "nested.txt"))
        wait(lambda: (desktop / "Project" / "nested.txt").is_file(), "moved into folder")
        wait(lambda: "nested.txt" not in names(), "moved icon leaves the desktop")
        (desktop / "nested.txt").write_text("nested again")
        wait(lambda: "nested.txt" in names(), "nested source icon again")
        ipc("moveInto", str(desktop / "Project"), str(desktop / "nested.txt"))
        wait(lambda: (desktop / "Project" / "nested (2).txt").is_file(), "free name in folder")
        print("PASS: dropping entries on a folder moves them inside", flush=True)

        ipc("emptyMenu")
        wait(lambda: status()["menu"], "empty menu")
        assert "new-folder" in status()["menuActions"] and "new-file" in status()["menuActions"], status()["menuActions"]
        ipc("action", "new-folder")
        wait(lambda: status()["editing"], "new folder editor")
        default_folder = status()["editText"]
        ipc("commit")
        wait(lambda: (desktop / default_folder).is_dir(), "created folder")
        wait(lambda: default_folder in names(), "created folder icon")
        ipc("emptyMenu")
        ipc("action", "new-folder")
        wait(lambda: status()["editing"], "second folder editor")
        assert status()["editText"] == default_folder + " (2)", status()["editText"]
        ipc("cancel")
        ipc("emptyMenu")
        ipc("action", "new-file")
        wait(lambda: status()["editing"], "new file editor")
        ipc("setEditText", "created file.txt")
        ipc("commit")
        wait(lambda: (desktop / "created file.txt").is_file(), "created file")
        wait(lambda: "created file.txt" in names(), "created file icon")
        print("PASS: the desktop menu creates folders and files with free names", flush=True)

        ipc("select", "\n".join([str(desktop / "renamed.txt"), str(desktop / "created file.txt")]))
        ipc("menuAt", str(desktop / "renamed.txt"))
        wait(lambda: status()["menu"], "multi selection menu")
        assert "rename" not in status()["menuActions"], status()["menuActions"]
        ipc("action", "trash")
        wait(lambda: not (desktop / "renamed.txt").exists() and not (desktop / "created file.txt").exists(),
            "multi trash")
        wait(lambda: "renamed.txt" not in names() and "created file.txt" not in names(), "multi trash icons")
        print("PASS: menu actions apply to the whole selection", flush=True)

        ipc("select", str(desktop / "gamma.txt"))
        ipc("menuAt", str(desktop / "gamma.txt"))
        wait(lambda: status()["menu"], "copy menu")
        ipc("action", "copy")
        wait(lambda: status()["clipboard"]["paths"] == [str(desktop / "gamma.txt")]
            and not status()["clipboard"]["cut"], "copied")
        time.sleep(.5)
        ipc("emptyMenu")
        wait(lambda: "paste" in status()["menuActions"], "paste entry")
        ipc("action", "paste")
        wait(lambda: (desktop / "gamma (2).txt").exists(), "pasted copy")
        wait(lambda: "gamma (2).txt" in names(), "pasted icon")
        assert (desktop / "gamma.txt").exists()
        print("PASS: copying and pasting duplicates a file", flush=True)

        ipc("select", str(desktop / "gamma (2).txt"))
        ipc("menuAt", str(desktop / "gamma (2).txt"))
        ipc("action", "cut")
        wait(lambda: status()["clipboard"]["cut"], "cut")
        time.sleep(.5)
        ipc("menuAt", str(desktop / "Project"))
        wait(lambda: "paste-into" in status()["menuActions"], "paste into folder")
        ipc("action", "paste-into")
        wait(lambda: (desktop / "Project" / "gamma (2).txt").exists()
            and not (desktop / "gamma (2).txt").exists(), "moved into folder")
        print("PASS: cutting and pasting into a folder moves the file", flush=True)

        ipc("select", "\n".join([str(desktop / "gamma.txt"), str(desktop / "Project")]))
        ipc("menuAt", str(desktop / "steam.desktop"))
        wait(lambda: status()["selection"] == [str(desktop / "steam.desktop")], "right click selects")
        print("PASS: right clicking outside the selection selects that icon", flush=True)

        wl_copy((desktop / "steam.desktop").as_uri() + "\n")
        ipc("emptyMenu")
        ipc("action", "paste")
        wait(lambda: (desktop / "steam (2).desktop").exists(), "pasted from another app")
        print("PASS: files copied in another application paste onto the desktop", flush=True)

        wl_copy("cut\n" + (desktop / "steam (2).desktop").as_uri() + "\n", "x-special/gnome-copied-files")
        ipc("menuAt", str(desktop / "Project"))
        ipc("action", "paste-into")
        wait(lambda: (desktop / "Project" / "steam (2).desktop").exists()
            and not (desktop / "steam (2).desktop").exists(), "moved from another app")
        print("PASS: a cut file from another application moves into a folder", flush=True)

        ctl("output", "create", "headless")
        monitors = wait(lambda: json.loads(ctl("-j", "monitors"))
            if len(json.loads(ctl("-j", "monitors"))) == 2 else None, "second monitor")
        second = next(monitor["name"] for monitor in monitors if monitor["name"] != screen_name)
        screens = wait(lambda: status()["screens"] if len(status()["screens"]) == 2 else None, "second screen")
        wait(lambda: all(item["view"] for item in screens), "views on both screens")
        assert status()["primary"] == screen_name, (status()["primary"], screen_name)
        def counts(): return {item["name"]: item["icons"] for item in status()["screens"]}
        wait(lambda: counts()[screen_name] > 0 and counts()[second] == 0, "icons on the primary display")
        print("PASS: icons stay on the primary display", flush=True)

        set_primary(second)
        wait(lambda: status()["primary"] == second, "primary from the display settings")
        wait(lambda: counts()[second] > 0, "icons follow the primary display")
        print("PASS: the primary display comes from the display settings", flush=True)

        ipc("clearPositions")
        wait(lambda: counts()[second] > 0 and counts()[screen_name] == 0, "all icons on the primary")
        ipc("assign", screen_name, str(desktop / "gamma.txt"), 0, 0)
        wait(lambda: counts()[screen_name] == 1, "icon on the other display")
        wait(lambda: positions(screen_name).get(str(desktop / "gamma.txt")) == [0, 0],
            "saved on the other display")
        cell = status()["cell"]
        first_monitor = next(monitor for monitor in monitors if monitor["name"] == screen_name)
        dropped = json.loads(ipc("dropCell", screen_name, first_monitor["x"] + cell["left"] + 1.6 * cell["width"],
            first_monitor["y"] + cell["top"] + 0.4 * cell["height"]))
        assert dropped == [2, 0], (dropped, first_monitor, cell)
        print("PASS: dragging an icon to another display moves it there", flush=True)

        # Keys and new icons follow the pointer's display.
        ipc("closeMenu")
        ipc("select", str(desktop / "gamma.txt"))
        ipc("copy")
        wait(lambda: status()["clipboard"]["paths"] == [str(desktop / "gamma.txt")], "copied by shortcut")
        second_monitor = next(monitor for monitor in monitors if monitor["name"] == second)
        click_point(second_monitor["x"] + 60, second_monitor["y"] + 60)
        wait(lambda: not status()["wantsKeyboard"], "keys leave the canvas display")
        ipc("paste")
        wait(lambda: (desktop / "gamma (2).txt").exists(), "pasted by shortcut")
        wait(lambda: positions(second).get(str(desktop / "gamma (2).txt")) is not None, "pasted on the pointer display")
        print("PASS: Ctrl+C and Ctrl+V follow the pointer display", flush=True)

        ipc("action", "new-folder")
        wait(lambda: status()["editing"], "new folder editor")
        created = status()["editText"]
        ipc("commit")
        wait(lambda: (desktop / created).is_dir(), "created folder")
        wait(lambda: positions(second).get(str(desktop / created)) is not None, "created on the pointer display")
        print("PASS: new entries are created on the pointer display", flush=True)

        ipc("selectAll")
        wait(lambda: len(status()["selection"]) > 0, "select all")
        ipc("clearSelection")
        wait(lambda: status()["selection"] == [], "escape clears the selection")
        print("PASS: Ctrl+A and Escape", flush=True)

        ipc("toggle", "false")
        wait(lambda: not status()["view"], "icons disabled")
        assert not status()["visible"]
        ipc("toggle", "true")
        wait(lambda: status()["view"], "icons enabled again")
        print("PASS: the option loads and unloads the desktop icons", flush=True)

        set_layout("scrolling")
        wait(lambda: not status()["visible"], "hidden in scrolling mode")
        wait(lambda: not status()["view"], "unloaded in scrolling mode")
        set_layout("stacking")
        wait(lambda: status()["view"], "back in stacking mode")
        print("PASS: the mode switch shows or hides icons according to the option", flush=True)

        ipc("toggle", "false")
        time.sleep(.3)
        set_layout("scrolling")
        wait(lambda: not status()["visible"], "disabled stays hidden")
        time.sleep(.3)
        set_layout("stacking")
        time.sleep(.5)
        assert not status()["view"]
        ipc("toggle", "true")
        wait(lambda: status()["view"], "enabled in stacking")
        print("PASS: a disabled option keeps icons hidden in floating mode", flush=True)

        # A display that goes away keeps its icons: they wait on the remaining
        # display and return when it is back.
        ipc("assign", second, str(desktop / "gamma.txt"), 0, 0)
        wait(lambda: positions(second).get(str(desktop / "gamma.txt")) == [0, 0], "icon saved on the second display")
        gamma = str(desktop / "gamma.txt")
        def gammaScreens(): return json.loads(ipc("screenFor", gamma))
        assert gammaScreens() == {"assigned": second, "saved": second}, gammaScreens()
        try:
            ctl("output", "remove", second)
        except subprocess.CalledProcessError:
            print("SKIP: this Hyprland cannot remove outputs", flush=True)
        else:
            wait(lambda: len(status()["screens"]) == 1, "second display removed")
            # The icons wait on the remaining display and keep their file.
            wait(lambda: gammaScreens()["assigned"] == screen_name, "icon waits on the remaining display")
            assert gammaScreens()["saved"] == second
            assert positions(second).get(gamma) == [0, 0]
            ctl("output", "create", "headless")
            monitors = wait(lambda: json.loads(ctl("-j", "monitors"))
                if len(json.loads(ctl("-j", "monitors"))) == 2 else None, "second monitor again")
            again = next(monitor["name"] for monitor in monitors if monitor["name"] != screen_name)
            wait(lambda: status()["screens"] if len(status()["screens"]) == 2 else None, "second screen again")
            if again == second:
                wait(lambda: gammaScreens()["assigned"] == second, "icon returns to its display")
                print("PASS: icons wait on the remaining display and come back", flush=True)
            else:
                print("SKIP: the recreated headless output is named", again, flush=True)


        assert not ctl("configerrors").strip()
        print("PASS: clean compositor config", flush=True)
        shell_proc.terminate()
    finally:
        try: run(["grim", str(base / "last-frame.png")])
        except (OSError, subprocess.SubprocessError): pass
        for child in reversed(children):
            if child.poll() is None:
                os.killpg(child.pid, signal.SIGTERM)
                try: child.wait(timeout=5)
                except subprocess.TimeoutExpired: os.killpg(child.pid, signal.SIGKILL)
        if focused.get("address"):
            subprocess.run(["hyprctl", "eval", 'hl.dispatch(hl.dsp.focus({window='
                + json.dumps("address:" + focused["address"]) + '}))'], env=parent,
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    main()
