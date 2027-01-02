#!/usr/bin/env python3
"""Exercise the Displays settings page in a nested session.

Run with HYPRSTACK_TEST_PREFIX pointing at a staged installation.
Requires Hyprland 0.57 and an existing Wayland session.
Covers page navigation, runtime monitor changes, per-monitor persistence in
shell.json and reapplication of the stored settings across
a compositor config reload.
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
    # Qt 6.12's DragHandler inherits MultiPointHandler: it has no `point`
    # property, and touching drag.point.modifiers throws a TypeError that
    # kills the whole translation handler (both plain and Shift drags).
    layout_source = (SOURCE / "modules/nexus/pages/displays/MonitorLayout.qml").read_text()
    assert "drag.point" not in layout_source, "use drag.centroid instead of drag.point"
    qs = os.environ.get("HYPRSTACK_TEST_QS", "qs")
    parent = dict(os.environ)
    # Leave room for the instance signature and hyprsunset's Unix socket name.
    base = Path(tempfile.mkdtemp(prefix="hsd-"))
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
    shell = base / "shell"
    shell.mkdir()
    for name in ["services", "components", "modules", "assets", "utils"]:
        (shell / name).symlink_to(SOURCE / name)
    (shell / "shell.qml").symlink_to(HERE / "displays_test_shell.qml")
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
    # Only the third output supports DDC brightness. Probe the actual QML
    # service without accessing any I2C device in the parent session.
    ddc = base / "ddcutil"
    ddc.write_text("""#!/bin/sh
case "$1" in
    detect) echo 'Display 1
   I2C bus: /dev/i2c-7
   DRM connector: card1-MANUAL-3

Display 2
   I2C bus: /dev/i2c-8
   DRM connector: card1-WAYLAND-1' ;;
    -b) [ "$2" = 7 ] && echo 'VCP 10 C 72 120' || echo 'VCP 10 ERR' ;;
esac
""")
    ddc.chmod(0o755)
    env["PATH"] = str(base) + ":" + env["PATH"]
    children = []

    def launch(command, name):
        with (base / (name + ".log")).open("w") as log:
            process = subprocess.Popen(command, env=env, stdout=log, stderr=log, start_new_session=True)
        children.append(process)
        return process

    def run(command):
        return subprocess.check_output(command, env=env, text=True, timeout=10).strip()

    def wait(check, label):
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            result = check()
            if result:
                return result
            time.sleep(.05)
        raise AssertionError("Timed out: " + label)

    def ctl(*args):
        return run(["hyprctl", *args])

    def ipc(method, *args):
        return run([qs, "ipc", "-p", str(shell), "call", "--", "displaysTest", method, *args])

    def status():
        try:
            return json.loads(ipc("status"))
        except (subprocess.CalledProcessError, json.JSONDecodeError):
            return {}

    def brightness(name):
        return json.loads(ipc("brightness", name))

    def output(name):
        return next((o for o in status().get("outputs", []) if o["name"] == name), None)

    def primary_option():
        try:
            return json.loads(ctl("-j", "getoption", "cursor:default_monitor")).get("str")
        except (subprocess.CalledProcessError, json.JSONDecodeError):
            return None

    def stored_primary():
        path = prefs / "shell.json"
        if not path.exists():
            return None
        try:
            return json.loads(path.read_text()).get("display", {}).get("primaryMonitor")
        except json.JSONDecodeError:
            return None

    def stored_display():
        path = prefs / "shell.json"
        if not path.exists():
            return {}
        try:
            return json.loads(path.read_text()).get("display", {})
        except json.JSONDecodeError:
            return {}

    def stored_file(name):
        path = prefs / "shell.json"
        if not path.exists():
            return {}
        try:
            return json.loads(path.read_text()).get("monitors", {}).get(name, {}).get("display", {})
        except json.JSONDecodeError:
            return {}

    try:
        launch(["Hyprland", "-c", str(entry)], "compositor")
        sock = wait(lambda: next((runtime / "hypr").glob("*/.socket.sock"), None), "compositor")
        env["HYPRLAND_INSTANCE_SIGNATURE"] = sock.parent.name
        env["WAYLAND_DISPLAY"] = str(wait(lambda: next((p for p in runtime.glob("wayland-*") if p.is_socket()), None), "display"))
        subprocess.run(["dbus-update-activation-environment", *[k for k in env
            if k.startswith("XDG_") or k in ["HOME", "WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE",
                                             "DBUS_SYSTEM_BUS_ADDRESS"]]], env=env, check=True)
        launch([qs, "--path", str(shell), "--no-duplicate", "--no-color"], "shell")
        wait(lambda: len(status().get("outputs") or []) == 1 and status().get("manualOutputs") == [],
             "shell startup")
        first = output("WAYLAND-1")
        assert first and first["width"] == 1280 and first["scale"] == 1, first
        parsed = status()["parsedMode"]
        assert parsed and parsed["width"] == 1280 and parsed["height"] == 800 and parsed["rate"] == 60, parsed
        print("PASS: monitor state reported", flush=True)

        ipc("open")
        ipc("goto", "1")
        ipc("select", "WAYLAND-1")
        ipc("sub", "1")
        time.sleep(1.5)
        state = status()
        assert state["visible"] and state["page"] == 1 and state["subpages"] == [1], state
        run(["grim", str(base / "displays.png")])
        print("PASS: Displays page and monitor sub-page open", flush=True)

        # The arrangement field must actually draw the monitor rects.
        ipc("back")
        wait(lambda: status().get("subpages") == [], "back to the displays page")
        time.sleep(0.5)
        rects = json.loads(ipc("layoutRects"))
        assert len(rects) == 1 and rects[0]["name"] == "WAYLAND-1", rects
        assert rects[0]["visible"] and rects[0]["width"] > 10 and rects[0]["height"] > 10, rects
        print("PASS: arrangement field renders the monitor", flush=True)
        ipc("select", "WAYLAND-1")
        ipc("sub", "1")
        wait(lambda: status().get("subpages") == [1], "re-enter monitor sub-page")

        assert ipc("backVisible") == "true", "monitor sub-page has no back button"
        ipc("back")
        wait(lambda: status().get("subpages") == [], "back to the monitor list")
        ipc("select", "WAYLAND-1")
        ipc("sub", "1")
        wait(lambda: status().get("subpages") == [1], "re-enter monitor sub-page")
        print("PASS: back button returns to the monitor list", flush=True)

        ipc("apply", "WAYLAND-1", '{"scale":2}')
        wait(lambda: output("WAYLAND-1")["scale"] == 2, "scale applied")
        wait(lambda: stored_file("WAYLAND-1").get("scale") == 2, "scale stored")
        assert not (prefs / "monitors.lua").exists(), "GUI must not write monitors.lua"
        print("PASS: scale applied at runtime and stored per monitor", flush=True)

        # 1.75 does not divide 1280x800 on Hyprland's 1/120 scale grid; it
        # would reject it with "Invalid scale passed to monitor" and
        # substitute its own value. The nearest clean scale is 200/120.
        ipc("apply", "WAYLAND-1", '{"scale":1.75}')
        wait(lambda: abs(output("WAYLAND-1")["scale"] - 5 / 3) < 0.001, "unclean scale snapped")
        wait(lambda: abs(stored_file("WAYLAND-1").get("scale", 0) - 5 / 3) < 0.001, "snapped scale stored")
        hyprland_log = next((base / "r" / "hypr").glob("*/hyprland.log")).read_text()
        assert "Invalid scale" not in hyprland_log
        ipc("apply", "WAYLAND-1", '{"scale":2}')
        wait(lambda: output("WAYLAND-1")["scale"] == 2, "scale restored")
        print("PASS: unclean scale snapped to a clean divisor", flush=True)

        ctl("eval", 'hl.monitor({output="PANEL-2",mode="1280x800@60",position="1280x0",scale=1})')
        ctl("output", "create", "headless", "PANEL-2")
        wait(lambda: output("PANEL-2") is not None, "second output")
        ipc("apply", "PANEL-2", '{"x":640,"y":0,"autoPosition":false}')
        wait(lambda: output("PANEL-2")["x"] == 640, "position applied")
        wait(lambda: stored_file("PANEL-2").get("x") == 640, "position stored")
        assert stored_file("PANEL-2").get("autoPosition") is False
        # Back on the main page the field must show both rects inside the
        # canvas — a refit computed against a mid-transition width used to
        # leave them outside with a stale scale.
        ipc("back")
        wait(lambda: status().get("subpages") == [], "back to displays page")
        time.sleep(0.5)
        rects = json.loads(ipc("layoutRects"))
        assert len(rects) == 2, rects
        assert all(r["visible"] and r["x"] >= 0 and r["y"] >= 0 and r["width"] > 10 for r in rects), rects
        print("PASS: arrangement stored per monitor", flush=True)

        # Growing WAYLAND-1 to its full 1280px would overlap PANEL-2 at x=640;
        # the neighbour must be pushed aside before the compositor notices
        # ("Your monitor layout is set up incorrectly" otherwise).
        ipc("apply", "WAYLAND-1", '{"scale":1}')
        wait(lambda: output("WAYLAND-1")["scale"] == 1, "growing scale applied")
        wait(lambda: output("PANEL-2")["x"] == 1280, "neighbour pushed aside")
        wait(lambda: stored_file("PANEL-2").get("x") == 1280, "pushed position stored")
        hyprland_log = next((base / "r" / "hypr").glob("*/hyprland.log")).read_text()
        assert "detected overlap" not in hyprland_log, "compositor saw an overlapping layout"
        ipc("apply", "WAYLAND-1", '{"scale":2}')
        wait(lambda: output("WAYLAND-1")["scale"] == 2, "scale restored")
        print("PASS: growing a monitor pushes overlapping neighbours aside", flush=True)

        # Auto-arrange hands positions back to the compositor: WAYLAND-1 is
        # 640 logical pixels wide at scale 2, so PANEL-2 lands at x=640.
        ipc("autoArrange")
        wait(lambda: output("PANEL-2") and output("PANEL-2")["x"] == 640, "auto arrangement")
        wait(lambda: stored_file("PANEL-2").get("autoPosition") is True, "auto position stored")
        print("PASS: automatic arrangement lines the screens up", flush=True)

        # Manually placing one screen pins the others at their current
        # positions: auto-positioned outputs get re-arranged by the
        # compositor on every rule change, which reads as snapping.
        ipc("apply", "WAYLAND-1", '{"x":0,"y":40,"autoPosition":false}')
        wait(lambda: output("WAYLAND-1")["y"] == 40, "manual offset applied")
        wait(lambda: stored_file("PANEL-2").get("autoPosition") is False, "neighbour pinned")
        assert output("PANEL-2")["x"] == 640, output("PANEL-2")
        ipc("apply", "WAYLAND-1", '{"x":0,"y":0,"autoPosition":false}')
        wait(lambda: output("WAYLAND-1")["y"] == 0, "offset reverted")
        print("PASS: manual placement pins the other screens", flush=True)

        # Shift while dragging is the exact-placement mode: a 7 px nudge must
        # stay at 647 instead of snapping back to the neighbour's edge at 640.
        # The same motion without Shift still magnetises.
        ipc("back")
        wait(lambda: status().get("subpages") == [], "back to displays page")
        ipc("dragMonitor", "PANEL-2", "7", "0", "true")
        wait(lambda: output("PANEL-2")["x"] == 647, "Shift drag exact position")
        print("PASS: Shift drag places the screen exactly", flush=True)
        ipc("dragMonitor", "PANEL-2", "-7", "0", "false")
        wait(lambda: output("PANEL-2")["x"] == 640, "ordinary drag snaps")
        print("PASS: ordinary drag still magnetises", flush=True)

        ipc("apply", "WAYLAND-1", '{"transform":1}')
        wait(lambda: output("WAYLAND-1")["transform"] == 1, "transform applied")
        print("PASS: orientation applied", flush=True)

        ipc("setPrimary", "WAYLAND-1")
        wait(lambda: primary_option() == "WAYLAND-1", "primary applied")
        wait(lambda: stored_primary() == "WAYLAND-1", "primary stored")
        rects = json.loads(ipc("layoutRects"))
        assert sum(r["primary"] for r in rects) == 1, rects
        assert next(r["name"] for r in rects if r["primary"]) == "WAYLAND-1", rects
        badge = json.loads(ipc("layoutPrimaryBadge"))
        assert badge["visible"] and badge["text"], badge
        print("PASS: primary display applied, stored and labelled in the preview", flush=True)

        ipc("apply", "PANEL-2", '{"disabled":true}')
        wait(lambda: output("PANEL-2")["disabled"], "output disabled")
        wait(lambda: stored_file("PANEL-2").get("disabled") is True, "disabled stored")
        ipc("apply", "PANEL-2", '{"disabled":false}')
        wait(lambda: not output("PANEL-2")["disabled"], "output re-enabled")
        wait(lambda: stored_file("PANEL-2").get("disabled") is False, "output re-enabled on disk")
        assert output("PANEL-2")["x"] == 640, output("PANEL-2")
        print("PASS: disabling and re-enabling restores the stored settings", flush=True)

        ctl("reload")
        wait(lambda: output("WAYLAND-1") and output("WAYLAND-1")["scale"] == 2
             and output("WAYLAND-1")["transform"] == 1, "settings restored after reload")
        assert output("PANEL-2") and output("PANEL-2")["x"] == 640, output("PANEL-2")
        assert primary_option() == "WAYLAND-1", primary_option()
        print("PASS: stored settings reapply after a config reload", flush=True)

        ipc("setPrimary", "")
        wait(lambda: primary_option() == "", "primary cleared")
        assert not any(r["primary"] for r in json.loads(ipc("layoutRects")))
        assert not json.loads(ipc("layoutPrimaryBadge"))["visible"]
        print("PASS: primary display resets to the compositor default", flush=True)

        # Adaptive sync is carried by the monitor rule only when a policy
        # was chosen; -1 must stay silent so misc:vrr keeps working.
        ipc("apply", "WAYLAND-1", '{"vrr":1}')
        wait(lambda: stored_file("WAYLAND-1").get("vrr") == 1, "vrr stored")
        # The rule must have been accepted: the output stays configured at
        # its mode instead of being reset by a rejected monitor rule.
        wait(lambda: output("WAYLAND-1")["width"] == 1280 and output("WAYLAND-1")["scale"] == 2,
             "output healthy after vrr rule")
        hyprland_log = next((base / "r" / "hypr").glob("*/hyprland.log")).read_text()
        assert "Invalid" not in hyprland_log, "compositor rejected the monitor rule"
        ipc("apply", "WAYLAND-1", '{"vrr":-1}')
        wait(lambda: stored_file("WAYLAND-1").get("vrr") == -1, "vrr reset stored")
        print("PASS: adaptive sync stored and reset", flush=True)

        # Night light: hyprsunset is optional, so with it missing the page
        # must simply report the capability as absent and stay quiet.
        state = status()
        assert state["nightLight"]["enabled"] is False, state["nightLight"]
        print(f"PASS: night light reports hyprsunset availability ({state['nightLight']['available']})", flush=True)

        ipc("back")
        wait(lambda: status().get("subpages") == [], "back to displays page")
        assert ipc("nightSliderVisible") == str(state["nightLight"]["available"]).lower()
        print("PASS: temperature slider is available before enabling the filter", flush=True)

        if state["nightLight"]["available"]:
            ipc("setNightTemperature", "3000")
            wait(lambda: status()["nightLight"]["temperature"] == 3000, "temperature changed")
            reset_state = json.loads(ipc("nightResetState"))
            assert reset_state["found"] and reset_state["visible"] and not reset_state["disabled"], reset_state
            ipc("clickNightTemperatureReset")
            wait(lambda: status()["nightLight"]["temperature"] == 4500, "temperature reset")
            wait(lambda: stored_display().get("nightLightTemperature") == 4500, "temperature reset stored")
            assert json.loads(ipc("nightResetState"))["disabled"] is True
            print("PASS: temperature reset button restores the default", flush=True)

        # Schedule is independent of the manual switch and may cross midnight.
        ipc("setNightLight", "false", "true", "22:00", "07:00")
        wait(lambda: status()["nightLight"]["scheduleEnabled"] is True, "night schedule enabled")
        wait(lambda: stored_display().get("nightLightScheduleEnabled") is True, "night schedule stored")
        for moment, expected in [
            ("2026-01-02T21:59:00", False),
            ("2026-01-02T22:00:00", True),
            ("2026-01-03T06:59:00", True),
            ("2026-01-03T07:00:00", False),
        ]:
            assert ipc("scheduleAt", moment) == str(expected).lower(), (moment, expected)
        print("PASS: night schedule handles an interval crossing midnight", flush=True)

        ipc("setNightLight", "false", "true", "9:00", "17:00")
        wait(lambda: status()["nightLight"]["startTime"] == "09:00", "start time normalised")
        wait(lambda: stored_display().get("nightLightStartTime") == "09:00", "start time stored")
        wait(lambda: stored_display().get("nightLightEndTime") == "17:00", "end time stored")
        for moment, expected in [
            ("2026-01-02T08:59:00", False),
            ("2026-01-02T09:00:00", True),
            ("2026-01-02T16:59:00", True),
            ("2026-01-02T17:00:00", False),
        ]:
            assert ipc("scheduleAt", moment) == str(expected).lower(), (moment, expected)
        ipc("setNightLight", "false", "true", "bad", "25:00")
        assert status()["nightLight"]["startTime"] == "09:00", status()["nightLight"]
        print("PASS: night schedule boundaries and invalid times", flush=True)

        ipc("setNightLight", "true", "false", "22:00", "07:00")
        wait(lambda: status()["nightLight"]["active"] is True, "forced night light active")
        if state["nightLight"]["available"]:
            def sunset(*args):
                try:
                    return ctl("hyprsunset", *args)
                except subprocess.CalledProcessError:
                    return ""

            wait(lambda: sunset("temperature") == "4500" and sunset("identity", "get") == "false",
                 "hyprsunset applies night light")
            for temperature in (3900, 4100, 3300):
                ipc("setNightTemperature", str(temperature))
            wait(lambda: sunset("temperature") == "3300", "hyprsunset applies the latest temperature")
        ipc("setNightLight", "false", "false", "22:00", "07:00")
        wait(lambda: status()["nightLight"]["active"] is False, "night light reset")
        if state["nightLight"]["available"]:
            wait(lambda: sunset("identity", "get") == "true", "hyprsunset resets the colour matrix")
        print("PASS: forced night light still works without a schedule", flush=True)

        # An extreme drag used to pan the camera until no monitor was visible;
        # the clamped target must still leave every rect inside the field.
        ipc("back")
        wait(lambda: status().get("subpages") == [], "back to displays page")
        wait(lambda: len(json.loads(ipc("layoutRects"))) == 2, "both displays drawn before far drag")
        before_drag = stored_file("PANEL-2")
        ipc("dragMonitor", "PANEL-2", "100000", "100000", "false")
        wait(lambda: stored_file("PANEL-2") != before_drag, "far drag stored")
        wait(lambda: len(json.loads(ipc("layoutRects"))) == 2, "both displays drawn after far drag")
        rects = json.loads(ipc("layoutRects"))
        assert all(-10 <= r["x"] < 2000 and -10 <= r["y"] < 1000 for r in rects), rects
        print("PASS: far drag keeps every monitor inside the canvas", flush=True)

        # In a mixed setup, edit a manual monitor in the shell. The untouched
        # colour and VRR settings should come from the original rule.
        ctl("output", "create", "headless", "MANUAL-3")
        wait(lambda: output("MANUAL-3"), "manual output connected")
        outputs = json.loads(ctl("-j", "monitors", "all"))
        info = next(o for o in outputs if o["name"] == "MANUAL-3")
        description = info["description"]
        unique_description = description and sum(o["description"] == description for o in outputs) == 1
        selector = "desc:" + description if unique_description else info["name"]
        (prefs / "monitors.lua").write_text(
            f'hl.monitor({{output={json.dumps(selector)},position="2560x0",scale=1,'
            'mode="modeline 83.50 1280 1352 1480 1680 800 803 809 831 +hsync -vsync",'
            'cm="hdr",bitdepth=10,supports_hdr=1,supports_wide_color=1})\n'
            f'hl.monitor({{output={json.dumps(selector)},sdr_max_luminance=350,vrr=1}})\n')
        ctl("reload")
        wait(lambda: "MANUAL-3" in (status().get("manualOutputs") or []), "manual rule discovered")
        wait(lambda: output("MANUAL-3")["x"] == 2560 and output("MANUAL-3")["white"] == 350,
             "manual rule applied")
        ipc("select", "MANUAL-3")
        ipc("sub", "1")
        wait(lambda: ipc("modeControlsEnabled") == "true", "manual monitor resolution and refresh controls enabled")
        ipc("apply", "MANUAL-3", '{"scale":2}')
        wait(lambda: output("MANUAL-3")["scale"] == 2, "scale applied over the manual rule")
        wait(lambda: stored_file("MANUAL-3").get("overrides") == ["scale"], "only the edited field is saved as an override")
        original = output("MANUAL-3")
        assert original["white"] == 350 and original["colour"] == "hdr" and original["vrrPolicy"] == 1, original
        saved = stored_file("MANUAL-3")
        ipc("apply", "WAYLAND-1", '{"x":0,"y":30,"autoPosition":false}')
        wait(lambda: output("WAYLAND-1")["y"] == 30, "another output moves")
        ctl("reload")
        wait(lambda: "MANUAL-3" in (status().get("manualOutputs") or []), "manual rule rediscovered")
        wait(lambda: output("MANUAL-3") == original, "HDR, VRR and the new scale restored")
        assert stored_file("MANUAL-3") == saved
        print("PASS: manual monitor can be edited and retains HDR and VRR through reload", flush=True)

        ctl("eval", "display_test_mode_pending = true")
        ipc("apply", "MANUAL-3", '{"mode":"1280x800@60"}')
        wait(lambda: stored_file("MANUAL-3").get("mode") == "1280x800@60"
             and "mode" in stored_file("MANUAL-3").get("overrides", []), "new mode saved")
        wait(lambda: ctl("repl", "return tostring(display_test_mode_pending)") == "nil",
             "modeline override reloads after the save")
        wait(lambda: output("MANUAL-3")["white"] == 350 and output("MANUAL-3")["scale"] == 2
             and output("MANUAL-3")["colour"] == "hdr" and output("MANUAL-3")["vrrPolicy"] == 1,
             "other monitor options retained after switching from a modeline")
        print("PASS: changing a manual modeline preserves unrelated display fields", flush=True)

        # Turning HDR off also forces HDR support off for this output, so
        # render:cm_auto_hdr cannot switch it back to HDR for fullscreen apps.
        wait(lambda: "MANUAL-3" in (status().get("manualOutputs") or []), "manual rule ready for HDR test")
        wait(lambda: brightness("MANUAL-3").get("supported"), "DDC brightness read")
        assert brightness("MANUAL-3") == {"supported": True, "visible": False, "value": 0.6}
        assert brightness("WAYLAND-1")["visible"] is False
        ipc("apply", "MANUAL-3", '{"hdr":false}')
        wait(lambda: stored_file("MANUAL-3").get("hdr") is False
             and "hdr" in stored_file("MANUAL-3").get("overrides", []), "HDR off stored")
        wait(lambda: output("MANUAL-3")["colour"] == "srgb", "HDR off applied")
        wait(lambda: brightness("MANUAL-3")["visible"], "SDR brightness slider")
        # A later rule that asks for HDR but does not name supports_hdr must
        # keep the shell's -1 and stay in SDR.
        ctl("eval", 'hl.monitor({output="MANUAL-3",cm="hdr",bitdepth=10})')
        ipc("refresh")
        time.sleep(0.3)
        assert output("MANUAL-3")["colour"] == "srgb", output("MANUAL-3")
        # Forcing support back on proves the check above was not a no-op.
        ctl("eval", 'hl.monitor({output="MANUAL-3",supports_hdr=1,cm="hdr",bitdepth=10})')
        ipc("refresh")
        wait(lambda: output("MANUAL-3")["colour"] == "hdr", "forced HDR support")
        assert brightness("MANUAL-3")["visible"] is False
        print("PASS: only controllable SDR outputs expose brightness", flush=True)
        ctl("reload")
        wait(lambda: output("MANUAL-3")["colour"] == "srgb", "stored HDR off restored after reload")
        print("PASS: HDR off disables HDR support for that monitor only", flush=True)

        log = (base / "shell.log").read_text()
        errors = [line for line in log.splitlines()
                  if ("ReferenceError" in line or "TypeError" in line or "is not defined" in line
                      or (("displays/" in line or "Monitors.qml" in line) and "WARN" in line))]
        assert not errors, "\n".join(errors)
        print("PASS: no QML errors on the new pages", flush=True)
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
