#!/usr/bin/env python3
"""Migrate and atomically update the Hyprstack profile shared by Lua and QML."""
from copy import deepcopy
import fcntl
import json
import os
from pathlib import Path
import stat
import sys
import tempfile


PREFERENCES = ("cli", "effects", "file-dialog", "layouts", "taskbar", "tiling",
               "titlebars", "workspace-icons", "workspaces")


def read_object(path):
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return None
    if not isinstance(value, dict):
        raise ValueError(f"{path}: expected a JSON object")
    return value


def read_legacy(path):
    try:
        return read_object(path)
    except (OSError, ValueError) as error:
        print(f"hyprstack settings: {error}", file=sys.stderr)
        return None


def migrate(profile, directory):
    if profile.get("schemaVersion", 0) >= 1:
        return
    for name in PREFERENCES:
        data = read_legacy(directory / (name + ".json"))
        if data is not None:
            profile.setdefault("preferences", {}).setdefault(name, data)
    if "tokens" not in profile:
        data = read_legacy(directory / "shell-tokens.json")
        if data is not None:
            profile["tokens"] = data
    for path in (directory / "monitors").glob("*/*.json"):
        section = {"shell.json": "monitors", "shell-tokens.json": "monitorTokens"}.get(path.name)
        if section:
            data = read_legacy(path)
            if data is not None:
                profile.setdefault(section, {}).setdefault(path.parent.name, data)
    profile["schemaVersion"] = 1


def update(section=None, values=None):
    directory = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "hyprstack"
    directory.mkdir(parents=True, exist_ok=True)
    with (directory / ".settings.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        path = (directory / "shell.json").resolve()
        original = read_object(path)
        profile = deepcopy(original) if original is not None else {}
        migrate(profile, directory)
        if section is not None:
            profile.setdefault("preferences", {}).setdefault(section, {}).update(values)
        if profile == original:
            return
        mode = stat.S_IMODE(path.stat().st_mode) if original is not None else 0o600
        write_atomic(path, profile, mode)


def write_atomic(path, value, mode=0o600):
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as stream:
        temporary = Path(stream.name)
        try:
            os.fchmod(stream.fileno(), mode)
            json.dump(value, stream, ensure_ascii=False, indent=4)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


# The desktop icon list lives next to each display's own settings, apart from
# the shared shell profile.
def update_desktop_icons(monitor, values):
    if not isinstance(values, dict):
        raise ValueError("expected a JSON object")
    if not monitor or monitor in (".", "..") or "/" in monitor or "\\" in monitor:
        raise ValueError(f"invalid monitor name: {monitor!r}")
    directory = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "hyprstack"
    directory.mkdir(parents=True, exist_ok=True)
    with (directory / ".settings.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        path = directory / "monitors" / monitor / "desktop-icons.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        write_atomic(path, values)


if __name__ == "__main__":
    try:
        if len(sys.argv) == 1:
            update()
        elif len(sys.argv) == 4 and sys.argv[1] == "desktop-icons":
            update_desktop_icons(sys.argv[2], json.loads(sys.argv[3]))
        elif len(sys.argv) == 3 and sys.argv[1] in PREFERENCES:
            values = json.loads(sys.argv[2])
            if not isinstance(values, dict):
                raise ValueError("expected an object for the preference update")
            update(sys.argv[1], values)
        else:
            raise ValueError("expected a preference section and its JSON values")
    except (OSError, ValueError, TypeError, AttributeError) as error:
        print(f"hyprstack settings: {error}", file=sys.stderr)
        sys.exit(1)
