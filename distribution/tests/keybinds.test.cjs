const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const vm = require("node:vm");

const source = fs.readFileSync(path.join(__dirname, "../../shell/services/Keybinds.js"), "utf8");
const bindings = vm.createContext({});
vm.runInContext(source.replace(/^\.pragma library/, ""), bindings);

const launcher = {description: "Shell: Open launcher", default: "SUPER + D", key: "SUPER + D", arg: "own"};
const action = {description: launcher.description, key: "D", modmask: 64, arg: launcher.arg};
const custom = {description: "Custom: Existing action", key: "Y", modmask: 68, arg: "custom"};

test("the live catalogue keeps disabled actions editable and personal binds read-only", () => {
    const groups = bindings.fromHyprland([custom], [{...launcher, key: "", arg: ""}]);
    const shell = groups.find(g => g.category === "Shell");
    assert.equal(shell.shortcuts.length, 0);
    assert.equal(shell.editable[0].default, launcher.default);
    const personal = groups.find(g => g.category === "Custom");
    assert.equal(personal.editable.length, 0);
    assert.equal(personal.shortcuts[0], "Super + Ctrl + Y");
});

test("application shortcuts carry the settings index of their group", () => {
    const apps = [{name: "Firefox"}, {name: "Notes"}];
    const groups = bindings.fromHyprland([
        {description: "AppShortcut: name:Firefox", key: "B", modmask: 64},
        {description: "Applications: Open terminal", key: "Return", modmask: 64},
    ], [], apps);
    assert.equal(groups.find(g => g.action === "Firefox").appIndex, 0);
    assert.equal(groups.find(g => g.action === "Notes"), undefined);
    assert.equal(groups.find(g => g.action === "Open terminal").appIndex, undefined);
});

test("capture distinguishes sided modifiers and preserves non-Latin physical keys", () => {
    const Qt = bindings.Qt = { Key_Meta: 1000, MetaModifier: 64, Key_Alt: 1001, AltModifier: 8,
        Key_A: 65, Key_Z: 90, Key_0: 48, Key_9: 57, Key_F1: 2000, Key_F35: 2034 };
    assert.equal(bindings.sidedModifier({key: Qt.Key_Meta, nativeScanCode: 134}).chord, "Super_R");
    assert.equal(bindings.sidedModifier({key: Qt.Key_Alt, nativeScanCode: 64}).chord, "Alt_L");
    assert.equal(bindings.capture({key: Qt.Key_Meta}), "");
    assert.equal(bindings.capture({key: 0x0414, nativeScanCode: 46, modifiers: 64}), "SUPER + code:46");
    assert.equal(bindings.capture({key: 68, modifiers: 64, isAutoRepeat: true}), "");
});

test("conflicts respect owned handles, scan codes and active submaps", () => {
    assert.equal(bindings.conflict(launcher.key, 0, launcher, [action]), undefined);
    assert.equal(bindings.conflict("CTRL + SUPER + Y", 0, launcher, [custom]), custom);
    const physical = {...custom, key: "", keycode: 29};
    assert.equal(bindings.conflict("SUPER + CTRL + Y", 29, launcher, [physical]), physical);
    const privateMap = {...custom, submap: "resize"};
    assert.equal(bindings.conflict("SUPER + CTRL + Y", 29, launcher, [privateMap]), undefined);
    const shared = {...privateMap, submap_universal: true};
    assert.equal(bindings.conflict("SUPER + CTRL + Y", 29, launcher, [shared]), shared);
    const switcher = {...custom, submap: "hyprstack-switcher", key: "Escape"};
    assert.equal(bindings.conflict("Escape", 0, {description: "Windows: Next window"}, [switcher]), switcher);
});

test("an app named Open terminal cannot own the built-in shortcut", () => {
    const app = {id: "kitty.desktop", name: "Open terminal"};
    const builtin = {description: "Applications: Open terminal", default: "SUPER + Return"};
    const added = {description: "AppShortcut: id:kitty.desktop", default: "SUPER + T"};
    const groups = bindings.fromHyprland([], [builtin, added], [app]);
    assert.equal(groups.length, 2);
    assert.equal(groups.find(g => g.editable[0] === builtin).appIndex, undefined);
    assert.equal(groups.find(g => g.editable[0] === added).appIndex, 0);
    assert.equal(bindings.appDescription({...app, name: "Renamed"}), added.description);
});

test("external Lua sections stay out of the shell list and still reserve their shortcuts", () => {
    const personal = {...custom, description: "Personal editor: Dashboard"};
    const groups = bindings.fromHyprland([personal, action, custom], [launcher]);
    assert.deepEqual(Array.from(groups, g => g.category), ["Shell", "Custom"]);
    assert.equal(bindings.conflict("CTRL + SUPER + Y", 0, launcher, [personal]), personal);
    const registered = {...launcher, description: personal.description};
    assert.equal(bindings.fromHyprland([personal], [registered]).length, 1);
});
