pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Hyprstack.Config
import "Keybinds.js" as Bindings

Singleton {
    id: root

    property var compositorBindings: []
    property var catalog: []
    property string error
    property var pendingEdit: null
    readonly property var bindings: Bindings.fromHyprland(compositorBindings, catalog)
    readonly property bool loading: reader.running || editorState.running

    function reload(): void {
        if (!reader.running)
            reader.running = true;
        if (Hyprland.usingLua && !editorState.running && !pendingEdit)
            editorState.exec(["hyprctl", "repl", "return hyprstack_shortcuts and hyprstack_shortcuts.catalog() or '[]'"]);
    }

    function update(entry: var, chord: var, scanCode: int): bool {
        if (pendingEdit || (chord !== false && Bindings.conflict(chord ?? entry.default, scanCode, entry, compositorBindings)))
            return false;
        const bindings = Object.assign({}, GlobalConfig.keybinds);
        const overrides = Object.assign({}, bindings[entry.description] ?? {});
        const key = chord ?? entry.default;
        if (chord === null || key === entry.default)
            delete overrides[entry.default];
        else
            overrides[entry.default] = key;
        if (Object.keys(overrides).length)
            bindings[entry.description] = overrides;
        else
            delete bindings[entry.description];
        if (JSON.stringify(bindings) === JSON.stringify(GlobalConfig.keybinds))
            return true;
        pendingEdit = { description: entry.description, default: entry.default, key: key || "" };
        GlobalConfig.keybinds = bindings;
        return true;
    }

    function readCatalog(text: string, verify: bool): void {
        const edit = verify ? pendingEdit : null;
        try {
            const result = JSON.parse(text);
            if (!Array.isArray(result))
                throw new Error("Expected an array of editable shortcuts");
            catalog = result;
            if (edit && !result.some(entry => entry.description === edit.description
                && entry.default === edit.default && entry.key === edit.key))
                throw new Error("The new shortcut was not registered");
            if (edit)
                error = "";
        } catch (failure) {
            if (edit)
                error = "Unable to apply keyboard shortcut";
        }
        if (edit) {
            pendingEdit = null;
            refreshTimer.restart();
        }
    }

    Component.onCompleted: reload()

    Connections {
        target: Hyprland
        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "configreloaded")
                refreshTimer.restart();
        }
    }

    Connections {
        target: GlobalConfig
        function onSaved(): void {
            if (root.pendingEdit && !apply.running)
                apply.running = true;
        }
        function onTreeSaveFailed(): void {
            if (root.pendingEdit) {
                root.pendingEdit = null;
                root.error = "Unable to apply keyboard shortcut";
            }
        }
    }

    Timer {
        id: refreshTimer
        interval: 200
        onTriggered: root.reload()
    }

    Process {
        id: reader
        command: ["hyprctl", "-j", "binds"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const bindings = JSON.parse(text);
                    if (!Array.isArray(bindings))
                        throw new Error("Expected an array of shortcuts");
                    root.compositorBindings = bindings;
                    if (root.error === "Unable to read keyboard shortcuts")
                        root.error = "";
                } catch (err) {
                    root.error = "Unable to read keyboard shortcuts";
                }
            }
        }
        onExited: (code, status) => {
            if (code !== 0 || status !== 0)
                root.error = "Unable to read keyboard shortcuts";
        }
    }

    Process {
        id: editorState
        stdout: StdioCollector {
            onStreamFinished: if (!root.pendingEdit) root.readCatalog(text, false)
        }
    }

    Process {
        id: apply
        command: ["hyprctl", "repl", "return hyprstack_shortcuts.apply()"]
        stdout: StdioCollector {
            onStreamFinished: root.readCatalog(text, true)
        }
    }
}
