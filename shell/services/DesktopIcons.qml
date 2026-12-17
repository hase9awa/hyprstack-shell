pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.utils

Singleton {
    id: root

    // Whether the desktop icons are wanted at all. The layout mode decides
    // whether they are shown: they belong to the floating desktop, not to the
    // scrolling tape that covers it.
    property bool enabled: false
    // Saved grid cell for each entry, per screen: {screen: {path: [column, row]}}.
    property var positions: ({})
    // Paths copied or cut on a desktop, shared by every screen: {paths, cut}.
    property var clipboard: ({paths: [], cut: false})
    property bool loaded: false

    readonly property bool visible: enabled && Hypr.stacking

    // Icons without a saved screen live on the primary display chosen in the
    // display settings, or the first connected one when it is unset or gone.
    // A display that is gone keeps its saved cells until it comes back.
    readonly property string primaryScreen: {
        const configured = Monitors.primaryName();
        if (configured && Screens.screens.some(screen => screen.name === configured))
            return configured;
        return Screens.screens[0]?.name ?? "";
    }
    // Live drag, shared so the other display can show where the icon lands.
    property var drag: ({active: false, path: "", from: "", x: 0, y: 0})

    // Where an icon belongs: the saved screen that has it, else the primary.
    function assignedScreen(path: string): string {
        for (const screen of Screens.screens)
            if (positions[screen.name]?.[path])
                return screen.name;
        return primaryScreen;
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
        update(next);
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

    function toggle(): void {
        setEnabled(!enabled);
    }

    function setEnabled(value: bool): void {
        if (!loaded || enabled === !!value)
            return;
        enabled = !!value;
        save();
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
        if (swappedPath && swappedPath !== path && swappedCell)
            screenPositions[swappedPath] = [swappedCell[0], swappedCell[1]];
        screenPositions[path] = [cell[0], cell[1]];
        next[screen] = screenPositions;
        update(next);
    }

    function rename(oldPath: string, newPath: string): void {
        const next = {};
        for (const screen in positions) {
            next[screen] = {};
            for (const path in positions[screen])
                next[screen][path === oldPath ? newPath : path] = positions[screen][path];
        }
        update(next);
    }

    function forget(path: string): void {
        const next = {};
        for (const screen in positions) {
            next[screen] = {};
            for (const key in positions[screen])
                if (key !== path)
                    next[screen][key] = positions[screen][key];
        }
        update(next);
    }

    function clone(): var {
        return JSON.parse(JSON.stringify(positions));
    }

    function update(next: var): void {
        positions = next;
        save();
    }

    function save(): void {
        if (!loaded)
            return;
        storage.setText(JSON.stringify({enabled: enabled, positions: positions}));
    }

    PreferenceFile {
        id: storage
        section: "desktopIcons"
        onLoaded: {
            try {
                const data = JSON.parse(text());
                root.enabled = data.enabled === true;
                root.positions = data.positions && typeof data.positions === "object" ? data.positions : {};
            } catch (error) {
                console.warn(`Unable to load desktop icon preferences: ${error}`);
            }
            root.loaded = true;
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
    }
}
