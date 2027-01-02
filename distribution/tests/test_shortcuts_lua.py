"""Exercise the per-app reconciliation in the Hyprland shortcuts module."""

import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

HARNESS = r"""
-- Exercises the per-app reconciliation in shortcuts.lua without Hyprland.
package.preload["utils.json"] = function()
    return { encode = function(value) return value end }
end

local state = { profile = {} }
package.preload["utils.settings"] = function()
    return { profile = function() return state.profile end }
end

local handles = {}
hl = {
    dsp = {
        exec_cmd = function(command) return { command = command } end,
    },
    bind = function(chord, callback, options)
        local handle = {
            chord = chord,
            callback = callback,
            options = options,
            arg = options and options.description or "",
            description = options and options.description or "",
            removed = false,
        }
        function handle:remove() self.removed = true end
        handles[#handles + 1] = handle
        return handle
    end,
}

local shortcuts = dofile(arg[1])

local function find(description)
    for _, entry in ipairs(shortcuts.catalog()) do
        if entry.description == description then return entry end
    end
end

local function assert(condition, message)
    if not condition then error(message, 2) end
end

-- Register an app at startup.
state.profile = {
    general = { apps = { shortcuts = {
        { id = "firefox.desktop", name = "Firefox", command = "firefox", arguments = "", shortcut = "SUPER + B" },
    } } },
}
shortcuts.apply()
local firefox = find("AppShortcut: id:firefox.desktop")
assert(firefox, "app shortcut missing from the catalogue")
assert(firefox.default == "SUPER + B", "wrong default")
assert(firefox.key == "SUPER + B", "wrong registered key")

-- Re-running with no changes keeps the same bind.
local before = #handles
shortcuts.apply()
assert(#handles == before, "unchanged app was rebound")

-- An override rebinds without changing the default.
state.profile.keybinds = { ["AppShortcut: id:firefox.desktop"] = { ["SUPER + B"] = "SUPER + SHIFT + B" } }
shortcuts.apply()
firefox = find("AppShortcut: id:firefox.desktop")
assert(firefox.default == "SUPER + B", "override changed the default")
assert(firefox.key == "SUPER + SHIFT + B", "override was not applied")

-- Changing the command recreates the bind and keeps the override.
state.profile.general.apps.shortcuts[1].command = "firefox --private-window"
shortcuts.apply()
firefox = find("AppShortcut: id:firefox.desktop")
assert(firefox.key == "SUPER + SHIFT + B", "override lost after a command change")

-- Removing the app drops it and its handle.
local app_handle = nil
for _, handle in ipairs(handles) do
    if handle.options and handle.options.description == "AppShortcut: id:firefox.desktop" and not handle.removed then
        app_handle = handle
    end
end
state.profile.general.apps.shortcuts = {}
shortcuts.apply()
assert(find("AppShortcut: id:firefox.desktop") == nil, "removed app still in the catalogue")
assert(app_handle and app_handle.removed, "removed app handle was not released")

-- A working directory is quoted into a shell line.
state.profile = { general = { apps = { shortcuts = {
    { id = "", name = "Build", command = "make", arguments = "-j4",
      workingDirectory = "/home/user/my project", shortcut = "SUPER + M" },
} } } }
shortcuts.apply()
local build = find("AppShortcut: name:Build")
assert(build and build.key == "SUPER + M", "manual app was not registered")
local last = handles[#handles]
assert(last.chord == "SUPER + M", "wrong chord for manual app")
assert(last.callback.command:find("sh %-c"), "working directory was not wrapped")
assert(last.callback.command:find("my project", 1, true), "working directory missing")

-- Built-in app launchers follow saved defaults, unless this particular
-- original chord has its own target. An edit must not recreate its key.
local launched
hl.exec_cmd = function(command) launched = command end
local files = "Applications: Open file manager"
local terminal = "Applications: Open terminal"
shortcuts.bind_launcher("SUPER + E", files, "explorer", "fallback")
local first = handles[#handles]
shortcuts.bind_launcher("SUPER + F", files, "explorer", "fallback")
local second = handles[#handles]
shortcuts.bind_launcher("SUPER + T", terminal, "terminal", "kitty")
local term = handles[#handles]
local apps = {}
state.profile = { general = { apps = apps } }
shortcuts.finish()
first.callback()
assert(launched == "fallback", "missing shell setting ignored Lua fallback")
apps.explorer = {"my files", "a'b", "$HOME"}
apps.terminal = {"alacritty", "-e"}
shortcuts.apply()
term.callback()
assert(launched == "'alacritty'", "terminal execution separator needs a command")
first.callback()
assert(launched == [['my files' 'a'\''b' '$HOME']], "default arguments were not quoted")
local target = find(files).targetId
apps.shortcutTargets = { [target] = {name="Custom",command="custom",arguments="--test"} }
apps.explorer = {"other"}
shortcuts.apply()
first.callback()
assert(launched == "custom --test" and not first.removed, "override missed its binding")
second.callback()
assert(launched == "'other'", "override leaked to a sibling chord")
state.profile.keybinds = { [files] = { ["SUPER + E"] = "CTRL + E" } }
shortcuts.apply()
assert(first.removed and find(files).key == "CTRL + E", "key was not remapped")
local remapped = handles[#handles]
remapped.callback()
assert(launched == "custom --test", "remap lost target")
apps.shortcutTargets = {}
apps.explorer = {"xdg-open"}
shortcuts.apply()
remapped.callback()
assert(launched == [['xdg-open' "$HOME"]], "reset lost the file manager home directory")
print("shortcuts.lua app reconciliation OK")
"""


class ShortcutsLuaTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("lua") or shutil.which("luajit"), "lua is required")
    def test_application_shortcuts_reconcile_with_settings(self):
        interpreter = shutil.which("lua") or shutil.which("luajit")
        module = Path(__file__).resolve().parents[2] / "shell/assets/hyprland/config/utils/shortcuts.lua"
        with tempfile.NamedTemporaryFile("w", suffix=".lua") as harness:
            harness.write(HARNESS)
            harness.flush()
            result = subprocess.run([interpreter, harness.name, str(module)],
                                    capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("shortcuts.lua app reconciliation OK", result.stdout)


if __name__ == "__main__":
    unittest.main()
