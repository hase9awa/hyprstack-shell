pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Hyprstack.Config
import qs.services
import qs.utils

Singleton {
    id: root

    // Whether the desktop icons are wanted at all. The layout mode decides
    // whether they are shown: they belong to the floating desktop, not to the
    // scrolling tape that covers it.
    readonly property bool enabled: GlobalConfig.background.desktopIcons.enabled
    // Edge of the icon image in logical pixels.
    readonly property int iconSize: Math.max(24, Math.min(128, GlobalConfig.background.desktopIcons.iconSize))
    // Saved grid cell for each entry, per screen: {screen: {path: [column, row]}}.
    // Screens that go away keep their entries, so the icons come back with the
    // display instead of being lost.
    property var positions: ({})
    // Paths copied or cut on a desktop, shared by every screen: {paths, cut}.
    property var clipboard: ({paths: [], cut: false})
    // Screens whose icon file still needs writing.
    property var pendingSaves: ({})

    readonly property bool visible: enabled && Hypr.stacking

    // Icons without a saved screen live on the primary display chosen in the
    // display settings, or the first connected one when it is unset or gone.
    readonly property string primaryScreen: {
        const configured = Monitors.primaryName();
        if (configured && Screens.screens.some(screen => screen.name === configured))
            return configured;
        return Screens.screens[0]?.name ?? "";
    }

    // Live drag, shared so the other display can show where the icon lands.
    property var drag: ({active: false, path: "", from: "", x: 0, y: 0})

    function toggle(): void {
        setEnabled(!enabled);
    }

    function setEnabled(value: bool): void {
        GlobalConfig.background.desktopIcons.enabled = !!value;
    }

    function setSize(value: int): void {
        GlobalConfig.background.desktopIcons.iconSize = Math.max(24, Math.min(128, Math.round(value)));
    }

    // Where an icon belongs: the saved screen that has it, else the primary.
    // A saved screen that is away is not connected, so its icons are drawn on
    // the primary until it comes back and are then found here again.
    function assignedScreen(path: string): string {
        for (const screen of Screens.screens)
            if (positions[screen.name]?.[path])
                return screen.name;
        return primaryScreen;
    }

    function savedScreen(path: string): string {
        for (const screen in positions)
            if (positions[screen]?.[path])
                return screen;
        return "";
    }

    function cellFor(screen: string, path: string): var {
        const cell = positions[screen]?.[path];
        return Array.isArray(cell) && cell.length === 2 ? cell : null;
    }

    function setClipboard(paths: var, cut: bool): void {
        clipboard = {paths: (paths ?? []).filter(path => path), cut: !!cut};
    }

    function clearCutClipboard(): void {
        if (clipboard.cut)
            clipboard = {paths: [], cut: false};
    }

    // Drops the icon on a cell. The icon already there takes its place:
    // swappedPath is that icon and swappedCell the cell it moves to (the
    // dragged icon's old one), so a drag swaps two icons instead of
    // silently losing one.
    function moveTo(screen: string, path: string, cell: var, swappedPath: string, swappedCell: var): void {
        const next = clone();
        const screenPositions = next[screen] ?? {};
        const touched = [screen];
        if (swappedPath && swappedPath !== path && swappedCell)
            screenPositions[swappedPath] = [swappedCell[0], swappedCell[1]];
        screenPositions[path] = [cell[0], cell[1]];
        // One icon lives on one display: an explicit move drops stale copies
        // left on a display that was away.
        for (const other in next) {
            if (other === screen || next[other][path] === undefined)
                continue;
            delete next[other][path];
            touched.push(other);
        }
        next[screen] = screenPositions;
        update(next, touched);
    }

    // Moves an icon to another display, dropping any old copy of it.
    function relocate(fromScreen: string, toScreen: string, path: string, cell: var): void {
        const next = clone();
        for (const screen in next)
            if (screen !== toScreen)
                delete next[screen][path];
        const target = next[toScreen] ?? {};
        target[path] = [cell[0], cell[1]];
        next[toScreen] = target;
        update(next, [fromScreen, toScreen]);
    }

    // Places a batch of icons on one screen from a starting cell, filling the
    // next free cells in column order.
    function placeMany(screen: string, paths: var, startCell: var, columns: int, rows: int): void {
        if (!paths.length || columns < 1 || rows < 1)
            return;
        const next = clone();
        const map = next[screen] ?? {};
        const occupied = (column, row) => Object.keys(map)
            .some(path => map[path][0] === column && map[path][1] === row);
        let index = Math.max(0, startCell[0] * rows + startCell[1]);
        const last = columns * rows - 1;
        for (const path of paths) {
            while (index < last && occupied(Math.floor(index / rows), index % rows))
                index++;
            map[path] = [Math.floor(index / rows), index % rows];
            index = Math.min(index + 1, last);
        }
        next[screen] = map;
        update(next, [screen]);
    }

    function rename(oldPath: string, newPath: string): void {
        const next = {};
        for (const screen in positions) {
            next[screen] = {};
            for (const path in positions[screen])
                next[screen][path === oldPath ? newPath : path] = positions[screen][path];
        }
        update(next, Object.keys(next));
    }

    function forget(path: string): void {
        const next = {};
        for (const screen in positions) {
            next[screen] = {};
            for (const key in positions[screen])
                if (key !== path)
                    next[screen][key] = positions[screen][key];
        }
        update(next, Object.keys(next));
    }

    function clone(): var {
        return JSON.parse(JSON.stringify(positions));
    }

    function update(next: var, screens: var): void {
        positions = next;
        for (const screen of screens) {
            if (!next[screen] && !pendingSaves[screen])
                continue;
            pendingSaves = Object.assign({}, pendingSaves, {[screen]: true});
        }
        flushSaves();
    }

    function loadScreen(screen: string, contents: string): void {
        // Our own newer state wins over a reload of a file still being written.
        if (writer.running && writer.screen === screen || pendingSaves[screen])
            return;
        let map = ({});
        try {
            const data = JSON.parse(contents);
            if (data && typeof data === "object" && !Array.isArray(data))
                map = data;
        } catch (error) {
            console.warn(`Unable to read desktop icons for ${screen}: ${error}`);
        }
        const next = Object.assign({}, positions);
        next[screen] = map;
        positions = next;
    }

    function flushSaves(): void {
        if (writer.running)
            return;
        const screen = Object.keys(pendingSaves)[0];
        if (!screen) {
            return;
        }
        const rest = Object.assign({}, pendingSaves);
        delete rest[screen];
        pendingSaves = rest;
        writer.screen = screen;
        writer.command = ["python3", `${Quickshell.shellDir}/assets/settings_store.py`,
            "desktop-icons", screen, JSON.stringify(positions[screen] ?? {})];
        writer.running = true;
    }

    function beginDrag(path: string, from: string, x: real, y: real): void {
        drag = {active: true, path: path, from: from, x: x, y: y};
    }

    function moveDrag(x: real, y: real): void {
        if (!drag.active)
            return;
        drag = {active: true, path: drag.path, from: drag.from, x: x, y: y};
    }

    function endDrag(): void {
        drag = {active: false, path: "", from: "", x: 0, y: 0};
    }

    // One reader per connected display for that display's own icon file.
    Variants {
        model: Screens.screens

        FileView {
            required property ShellScreen modelData

            path: `${Paths.config}/monitors/${modelData.name}/desktop-icons.json`
            printErrors: false
            watchChanges: true
            onFileChanged: reload()
            onLoaded: root.loadScreen(modelData.name, text())
            onLoadFailed: root.loadScreen(modelData.name, "{}")
        }
    }

    Process {
        id: writer

        property string screen: ""

        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0)
                console.warn(`Unable to save desktop icons: settings_store exited with ${exitCode}`);
            root.flushSaves();
        }
    }

    IpcHandler {
        target: "desktopIcons"

        function toggle(): void {
            root.toggle();
        }

        function setEnabled(value: string): void {
            root.setEnabled(value === "true" || value === "1");
        }

        function isEnabled(): string {
            return root.enabled ? "1" : "0";
        }

        function isVisible(): string {
            return root.visible ? "1" : "0";
        }

        function setSize(value: string): void {
            root.setSize(parseInt(value));
        }

        function size(): string {
            return `${root.iconSize}`;
        }
    }
}
