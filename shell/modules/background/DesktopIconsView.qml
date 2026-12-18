pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Hyprstack
import Hyprstack.Config
import Hyprstack.I18n
import Hyprstack.Models
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.images
import qs.services
import qs.utils

// File and folder icons on the desktop. They live in the background surface,
// so windows always stay above them, and only take input where no window does.
Item {
    id: root

    objectName: "desktopIcons"

    required property ShellScreen screen

    readonly property string screenName: screen?.name ?? ""
    readonly property bool editing: renamePanel.visible || appPicker.opened

    readonly property int iconSize: DesktopIcons.iconSize
    readonly property real iconScale: iconSize / 52
    readonly property real cellWidth: (iconSize + 44) * Tokens.scale
    readonly property real cellHeight: (iconSize + 52) * Tokens.scale
    readonly property real marginLeft: Tokens.padding.extraLargeIncreased
    readonly property real marginTop: Tokens.padding.extraLargeIncreased
    readonly property real marginRight: Tokens.padding.extraLargeIncreased
    // The bar moves to the bottom edge while windows float.
    readonly property real marginBottom: Tokens.sizes.bar.innerWidth + Tokens.padding.largeIncreased

    readonly property int columns: Math.max(1, Math.floor((width - marginLeft - marginRight) / cellWidth))
    readonly property int rows: Math.max(1, Math.floor((height - marginTop - marginBottom) / cellHeight))

    // Requested selection, and the cell on screen for every entry.
    property var selection: []
    property var layout: ({})

    // Rubber band state.
    property bool banding: false
    property real bandStartX: 0
    property real bandStartY: 0
    property real bandX: 0
    property real bandY: 0
    property var bandBase: []

    // Context menu and editor state.
    property string menuPath: ""
    property var menuItems: []
    property string renamingPath: ""
    property bool creating: false
    property bool creatingFolder: true
    property var pendingRename: null
    // Entries still to paste, and where they will land.
    property var pasteQueue: []
    property var pasteTargets: []
    property bool pasteCut: false
    property string pasteDirectory: ""
    // Entries still to move into a folder.
    property var moveQueue: []

    // Cursor position on the virtual desktop, read from the compositor for
    // actions that have no click of their own, and where new or pasted icons
    // land: the display and cell under the cursor.
    property point cursor: Qt.point(-1, -1)
    property string createScreen: ""
    property var createCell: [0, 0]
    property var pasteScreen: ""
    property var pasteCell: [0, 0]

    // Keys belong to the desktop once it was clicked and while the pointer
    // stays on it; a window above takes the pointer, and the keys with it.
    readonly property bool hovered: canvasHover.hovered
    property bool desktopActive: false
    readonly property bool wantsDesktopKeys: hovered && desktopActive && !editing
    readonly property bool wantsKeyboard: editing || wantsDesktopKeys

    onHoveredChanged: {
        if (hovered)
            deactivate.stop();
        else
            deactivate.restart();
    }

    // The pointer briefly reports a leave while a synthetic click is torn
    // down, so only a lasting leave gives the keys up.
    Timer {
        id: deactivate
        interval: 300
        onTriggered: root.desktopActive = false
    }

    HoverHandler {
        id: canvasHover
    }

    function entries(): var {
        return [...(files.entries ?? [])];
    }

    function entryFor(path: string): var {
        return entries().find(entry => entry.path === path);
    }

    function cellX(column: int): real {
        return marginLeft + column * cellWidth;
    }

    function cellY(row: int): real {
        return marginTop + row * cellHeight;
    }

    function iconRect(path: string): rect {
        const cell = layout[path];
        if (!cell)
            return Qt.rect(0, 0, 0, 0);
        return Qt.rect(cellX(cell[0]), cellY(cell[1]), cellWidth, cellHeight);
    }

    function pathAt(x: real, y: real): string {
        for (let index = 0; index < icons.count; index++) {
            const item = icons.itemAt(index);
            if (item?.visible && item.path
                && x >= item.x && x <= item.x + item.width && y >= item.y && y <= item.y + item.height)
                return item.path;
        }
        return "";
    }

    function pathAtCell(column: int, row: int): string {
        for (let index = 0; index < icons.count; index++) {
            const item = icons.itemAt(index);
            const cell = item?.cell;
            if (item?.visible && cell && cell[0] === column && cell[1] === row)
                return item.path;
        }
        return "";
    }

    // Folder under a point of this desktop, for dropping icons into it.
    function folderAt(x: real, y: real): var {
        for (let index = 0; index < icons.count; index++) {
            const item = icons.itemAt(index);
            if (!item?.visible || !item.entry?.isDir)
                continue;
            if (x >= item.x && x <= item.x + item.width && y >= item.y && y <= item.y + item.height)
                return item.entry;
        }
        return null;
    }

    // The display under a global point, and the cell a drop there lands on.
    function monitorAt(x: real, y: real): var {        for (const monitor of Hypr.monitors.values)
            if (x >= monitor.x && x < monitor.x + monitor.width
                && y >= monitor.y && y < monitor.y + monitor.height)
                return monitor;
        return null;
    }

    function gridSize(monitor: var): var {
        if (!monitor)
            return {columns: 1, rows: 1};
        return {
            columns: Math.max(1, Math.floor((monitor.width - marginLeft - marginRight) / cellWidth)),
            rows: Math.max(1, Math.floor((monitor.height - marginTop - marginBottom) / cellHeight))
        };
    }

    function gridFor(screenName: string): var {
        return gridSize(Hypr.monitors.values.find(item => item.name === screenName));
    }

    function cellOn(monitor: var, x: real, y: real): var {
        const grid = gridSize(monitor);
        return [
            Math.max(0, Math.min(grid.columns - 1, Math.round((x - monitor.x - marginLeft) / cellWidth))),
            Math.max(0, Math.min(grid.rows - 1, Math.round((y - monitor.y - marginTop) / cellHeight)))
        ];
    }

    // Display and cell under the cursor, falling back to this view.
    function targetPlacement(): var {
        const monitor = cursor.x >= 0 ? monitorAt(cursor.x, cursor.y) : null;
        const target = monitor ?? Hypr.monitorFor(screen);
        if (!target)
            return null;
        return {screen: target.name, cell: monitor ? cellOn(monitor, cursor.x, cursor.y) : [0, 0]};
    }

    // Runs an action once the compositor has told us where the cursor is.
    function withCursor(action: var): void {
        cursorProcess.action = action;
        cursorProcess.running = true;
    }

    // The cell this display would take the dragged icon on, for the highlight.
    readonly property var dropCell: {
        const drag = DesktopIcons.drag;
        const monitor = Hypr.monitorFor(screen);
        if (!drag.active || drag.from === screenName || !monitor)
            return null;
        const centerX = drag.x + cellWidth / 2;
        const centerY = drag.y + cellHeight / 2;
        if (centerX < monitor.x || centerX >= monitor.x + monitor.width
            || centerY < monitor.y || centerY >= monitor.y + monitor.height)
            return null;
        return cellOn(monitor, drag.x, drag.y);
    }

    // Folder under the dragged icon, highlighted as its drop target.
    readonly property var dropFolder: {
        const drag = DesktopIcons.drag;
        const monitor = Hypr.monitorFor(screen);
        if (!drag.active || drag.from !== screenName || !monitor)
            return null;
        const folder = folderAt(drag.x - monitor.x + cellWidth / 2, drag.y - monitor.y + cellHeight / 2);
        return folder && folder.path !== drag.path ? folder : null;
    }

    function onThisScreen(path: string): bool {
        return DesktopIcons.assignedScreen(path) === screenName;
    }

    // Every icon belongs to one display: its saved one, or the primary.
    // Saved cells first, clamped to what the screen shows, then the first
    // free cells for everything else, filling columns from the top.
    function relayout(): void {
        const list = entries().filter(entry => onThisScreen(entry.path));
        const used = ({});
        const next = ({});
        for (const entry of list) {
            const stored = DesktopIcons.cellFor(screenName, entry.path);
            if (!stored)
                continue;
            const column = Math.max(0, Math.min(columns - 1, stored[0]));
            const row = Math.max(0, Math.min(rows - 1, stored[1]));
            const key = `${column}:${row}`;
            if (used[key])
                continue;
            used[key] = true;
            next[entry.path] = [column, row];
        }
        let cursor = 0;
        for (const entry of list) {
            if (next[entry.path])
                continue;
            while (true) {
                const column = Math.floor(cursor / rows);
                const row = cursor % rows;
                cursor++;
                if (column >= columns) {
                    // A full screen stacks the rest on the last cell rather
                    // than dropping them.
                    next[entry.path] = [columns - 1, rows - 1];
                    break;
                }
                const key = `${column}:${row}`;
                if (used[key])
                    continue;
                used[key] = true;
                next[entry.path] = [column, row];
                break;
            }
        }
        layout = next;
    }

    function prune(): void {
        const paths = entries().filter(entry => onThisScreen(entry.path)).map(entry => entry.path);
        selection = selection.filter(path => paths.includes(path));
        if (renamingPath && !paths.includes(renamingPath))
            cancelEdit();
    }

    // Reads Name and Icon from the [Desktop Entry] section of a shortcut,
    // ignoring the per-action sections below it.
    function parseDesktopEntry(contents: string): var {
        const info = {name: "", icon: ""};
        let section = "";
        for (const line of contents.split("\n")) {
            const trimmed = line.trim();
            if (trimmed.startsWith("[") && trimmed.endsWith("]")) {
                section = trimmed;
                continue;
            }
            if (section !== "[Desktop Entry]")
                continue;
            const index = trimmed.indexOf("=");
            if (index <= 0)
                continue;
            const key = trimmed.slice(0, index);
            const value = trimmed.slice(index + 1);
            if (key === "Name" && !info.name)
                info.name = value;
            else if (key === "Icon" && !info.icon)
                info.icon = value;
        }
        return info;
    }

    // First free name for a new entry, keeping the extension of the default.
    function uniqueName(base: string): string {
        const names = entries().map(entry => entry.name);
        if (!names.includes(base))
            return base;
        const dot = base.lastIndexOf(".");
        const stem = dot > 0 ? base.slice(0, dot) : base;
        const suffix = dot > 0 ? base.slice(dot) : "";
        for (let index = 2; ; index++) {
            const candidate = `${stem} (${index})${suffix}`;
            if (!names.includes(candidate))
                return candidate;
        }
    }

    function openEntry(entry: var): void {
        if (!entry)
            return;
        const mime = entry.mimeType ?? "";
        if (entry.isDir)
            Quickshell.execDetached([...GlobalConfig.general.apps.explorer, entry.path]);
        else if (entry.suffix.toLowerCase() === "desktop")
            Quickshell.execDetached(["gio", "launch", entry.path]);
        else if (mime.startsWith("audio/") || mime.startsWith("video/"))
            Quickshell.execDetached([...GlobalConfig.general.apps.playback, entry.path]);
        else
            Quickshell.execDetached(["xdg-open", entry.path]);
    }

    function iconSource(entry: var, shortcutIcon: string): url {
        if (!entry)
            return "";
        if (entry.isImage)
            return Paths.fileUrl(entry.path);
        const isShortcut = (entry.suffix ?? "").toLowerCase() === "desktop";
        if (isShortcut && shortcutIcon) {
            if (shortcutIcon.startsWith("/"))
                return Paths.fileUrl(shortcutIcon);
            const path = Quickshell.iconPath(shortcutIcon, true) || CUtils.findIconFile(shortcutIcon);
            if (path)
                return path;
        }
        let names;
        if (!entry.isDir) {
            const mime = entry.mimeType ?? "";
            names = mime ? [mime.replace("/", "-"), `${mime.split("/")[0]}-x-generic`] : [];
            names.push(isShortcut ? "application-x-executable" : "text-x-generic");
        } else {
            const kind = [[Paths.desktop, "desktop"], [Paths.documents, "documents"], [Paths.downloads, "download"],
                [Paths.music, "music"], [Paths.pictures, "pictures"], [Paths.videos, "videos"]]
                .find(pair => pair[0] && pair[0] === entry.path);
            names = [kind ? `folder-${kind[1]}` : "folder", "folder", "inode-directory"];
        }
        // The default missing-icon checkerboard reports Ready too, so check
        // that the provider knows the name before asking for a texture.
        for (const name of names) {
            const path = Quickshell.iconPath(name, true);
            if (path)
                return path;
        }
        return "";
    }

    // Selection and the rubber band.

    function updateBandSelection(append: bool): void {
        const rect = Qt.rect(Math.min(bandStartX, bandX), Math.min(bandStartY, bandY),
            Math.abs(bandX - bandStartX), Math.abs(bandY - bandStartY));
        const hits = [];
        for (let index = 0; index < icons.count; index++) {
            const item = icons.itemAt(index);
            if (!item?.path)
                continue;
            const hit = rect.x <= item.x + item.width && rect.x + rect.width >= item.x
                && rect.y <= item.y + item.height && rect.y + rect.height >= item.y;
            if (hit)
                hits.push(item.path);
        }
        selection = append ? [...new Set([...bandBase, ...hits])] : hits;
    }

    // Context menu.

    function openMenu(x: real, y: real, path: string): void {
        // Right clicking an icon outside the selection starts a new one;
        // inside it, the menu acts on everything selected.
        if (path && !selection.includes(path))
            selection = [path];
        appPicker.close();
        menuAnchor.x = Math.min(x, width - 1);
        menuAnchor.y = Math.min(y, height - 1);
        menuPath = path;
        contextMenu.expanded = false;
        contextMenu.items = [];
        for (const item of menuItems)
            item.destroy();
        const items = [];
        const add = (text, icon, action) => {
            items.push(menuItemComponent.createObject(contextMenu,
                {text: text, icon: icon, value: action}));
        };
        if (path) {
            add(Tr.tr("Open"), "open_in_new", "open");
            const entry = entryFor(path);
            if (entry && !entry.isDir && (entry.suffix ?? "").toLowerCase() !== "desktop")
                add(Tr.tr("Open with"), "apps", "open-with");
            add(Tr.tr("Open in file manager"), "folder_open", "reveal");
            add(Tr.tr("Copy"), "content_copy", "copy");
            add(Tr.tr("Cut"), "content_cut", "cut");
            if (entryFor(path)?.isDir)
                add(Tr.tr("Paste into folder"), "content_paste", "paste-into");
            if (selection.length <= 1)
                add(Tr.tr("Rename"), "edit", "rename");
            add(Tr.tr("Move to Trash"), "delete", "trash");
        } else {
            add(Tr.tr("Paste"), "content_paste", "paste");
            add(Tr.tr("New folder"), "create_new_folder", "new-folder");
            add(Tr.tr("New file"), "note_add", "new-file");
            items.push(menuItemComponent.createObject(contextMenu,
                {text: Tr.tr("Icon size"), content: sizeSliderComponent}));
        }
        add(Tr.tr("Refresh"), "refresh", "refresh");
        menuItems = items;
        contextMenu.items = items;
        contextMenu.active = items[0] ?? null;
        contextMenu.expanded = true;
    }

    // Actions apply to the whole selection, falling back to the icon the
    // menu was opened on.
    function actionPaths(): var {
        const paths = (selection.length ? selection : (menuPath ? [menuPath] : []))
            .filter(path => onThisScreen(path));
        return paths;
    }

    function runAction(action: string): void {
        const paths = actionPaths();
        if (action === "open") {
            for (const path of paths)
                openEntry(entryFor(path));
        } else if (action === "reveal") {
            const folders = [...new Set(paths.map(path => entryFor(path)?.isDir ? path
                : path.substring(0, path.lastIndexOf("/"))))];
            for (const folder of folders)
                Quickshell.execDetached([...GlobalConfig.general.apps.explorer, folder]);
        } else if (action === "open-with") {
            startOpenWith(paths[0] ?? "", menuAnchor.x, menuAnchor.y);
        } else if (action === "copy") {
            copyToClipboard(paths, false);
        } else if (action === "cut") {
            copyToClipboard(paths, true);
        } else if (action === "paste") {
            pasteFromClipboard(Paths.desktop);
        } else if (action === "paste-into") {
            pasteFromClipboard(menuPath);
        } else if (action === "rename") {
            startRename(paths[0] ?? "");
        } else if (action === "trash") {
            trash(paths);
        } else if (action === "refresh") {
            files.refresh();
        } else if (action === "new-folder") {
            startCreate(true, menuAnchor.x, menuAnchor.y);
        } else if (action === "new-file") {
            startCreate(false, menuAnchor.x, menuAnchor.y);
        }
    }

    // Name editor, shared by renaming and creating.

    function placeEditor(x: real, y: real): void {
        renamePanel.x = Math.max(Tokens.spacing.small, Math.min(width - renamePanel.width, x));
        renamePanel.y = Math.max(Tokens.spacing.small, Math.min(height - marginBottom - renamePanel.height, y));
    }

    function showEditor(): void {
        renameField.isError = false;
        renamePanel.visible = true;
        renameField.forceActiveFocus();
        renameField.selectAll();
    }

    function startRename(path: string): void {
        const entry = entryFor(path);
        if (!entry)
            return;
        creating = false;
        renamingPath = path;
        renameField.text = entry.name;
        const rect = iconRect(path);
        placeEditor(rect.x, rect.y + rect.height + Tokens.spacing.small);
        showEditor();
    }

    function startCreate(folder: bool, x: real, y: real): void {
        withCursor(() => {
            const placement = targetPlacement();
            creating = true;
            creatingFolder = folder;
            createScreen = placement?.screen ?? screenName;
            createCell = placement?.cell ?? [0, 0];
            renamingPath = "";
            renameField.text = uniqueName(folder ? Tr.tr("New folder") : Tr.tr("New file"));
            placeEditor(x, y + Tokens.spacing.small);
            showEditor();
        });
    }

    function cancelEdit(): void {
        renamingPath = "";
        creating = false;
        pendingRename = null;
        renamePanel.visible = false;
        renameField.text = "";
    }

    function commitEdit(): void {
        if (!creating && !renamingPath)
            return;
        const name = renameField.text.trim();
        if (!name || name.includes("/")) {
            renameField.errorText = Tr.tr("A name cannot contain /");
            renameField.isError = true;
            return;
        }
        const base = creating ? Paths.desktop : renamingPath.substring(0, renamingPath.lastIndexOf("/"));
        const target = `${base}/${name}`;
        if (entryFor(target) && target !== renamingPath) {
            renameField.errorText = Tr.tr("An item with this name already exists");
            renameField.isError = true;
            return;
        }
        if (creating) {
            createProcess.path = target;
            createProcess.command = creatingFolder ? ["mkdir", "--", target] : ["touch", "--", target];
            createProcess.running = true;
            return;
        }
        if (target === renamingPath) {
            cancelEdit();
            return;
        }
        pendingRename = {from: renamingPath, to: target};
        renameProcess.command = ["mv", "--", renamingPath, target];
        renameProcess.running = true;
    }

    // Open-with picker.

    function startOpenWith(path: string, x: real, y: real): void {
        if (!path)
            return;
        contextMenu.expanded = false;
        appPicker.open(path, x, y);
    }

    function trash(paths: var): void {
        const list = (paths ?? []).filter(path => path);
        if (!list.length)
            return;
        trashProcess.paths = list;
        trashProcess.command = ["gio", "trash", ...list];
        trashProcess.running = true;
    }

    // Moves entries into a folder, one at a time so each gets a free name.
    function moveInto(folder: string, paths: var): void {
        const list = (paths ?? []).filter(path => path && path !== folder);
        if (!list.length)
            return;
        const reserved = new Set();
        moveQueue = list.map(path => ({from: path,
            to: `${folder}/${freeName(folder, path.substring(path.lastIndexOf("/") + 1), reserved)}`}));
        moveNext();
    }

    function moveNext(): void {
        if (!moveQueue.length)
            return;
        const item = moveQueue[0];
        moveProcess.command = ["mv", "--", item.from, item.to];
        moveProcess.running = true;
    }

    // The system clipboard carries file lists (text/uri-list or the GNOME
    // cut/copy format), so files move between the desktop and other apps.
    function copyToClipboard(paths: var, cut: bool): void {
        const list = (paths ?? []).filter(path => path);
        if (!list.length)
            return;
        DesktopIcons.setClipboard(list, cut);
        clipboardWrite.type = cut ? "x-special/gnome-copied-files" : "text/uri-list";
        clipboardWrite.payload = (cut ? "cut\n" : "") + list.map(path => Paths.fileUrl(path)).join("\n") + "\n";
        clipboardWrite.command = ["wl-copy", "--type", clipboardWrite.type];
        clipboardWrite.stdinEnabled = true;
        clipboardWrite.running = true;
    }

    function pasteFromClipboard(directory: string): void {
        pasteDirectory = directory || Paths.desktop;
        withCursor(() => {
            const placement = targetPlacement();
            pasteScreen = placement?.screen ?? screenName;
            pasteCell = placement?.cell ?? [0, 0];
            clipboardTypes.running = true;
        });
    }

    function readClipboardTypes(types: string): void {
        const list = types.split("\n").map(type => type.trim());
        if (list.includes("x-special/gnome-copied-files"))
            readClipboardType("x-special/gnome-copied-files");
        else if (list.includes("text/uri-list"))
            readClipboardType("text/uri-list");
        else
            reportEmptyClipboard();
    }

    function readClipboardType(type: string): void {
        clipboardRead.command = ["wl-paste", "--type", type];
        clipboardRead.running = true;
    }

    function reportEmptyClipboard(): void {
        Toaster.toast(Tr.tr("Paste failed"), Tr.tr("The clipboard has no files"), "error", Toast.Warning);
    }

    function parseClipboard(contents: string): void {
        const lines = contents.split("\n").map(line => line.trim())
            .filter(line => line && !line.startsWith("#"));
        let cut = false;
        if (lines[0] === "copy" || lines[0] === "cut")
            cut = lines.shift() === "cut";
        const paths = lines.filter(line => line.startsWith("file://")).map(line => Paths.toLocalFile(line));
        if (!paths.length) {
            reportEmptyClipboard();
            return;
        }
        queuePaste(paths, cut, pasteDirectory);
    }

    // First name in a folder that is free, keeping the extension, and
    // reserving it so a batch of entries never collides with itself.
    function freeName(directory: string, base: string, reserved: var): string {
        const dot = base.lastIndexOf(".");
        const stem = dot > 0 ? base.slice(0, dot) : base;
        const suffix = dot > 0 ? base.slice(dot) : "";
        let name = base;
        const taken = candidate => reserved.has(candidate)
            || CUtils.fileInfo(`${directory}/${candidate}`).exists;
        for (let index = 2; taken(name); index++)
            name = `${stem} (${index})${suffix}`;
        reserved.add(name);
        return name;
    }

    // Copies or moves clipboard entries into a desktop folder one at a time
    // so each one can get its own free name.
    function queuePaste(paths: var, cut: bool, directory: string): void {
        const targetDir = directory || Paths.desktop;
        const reserved = new Set();
        pasteQueue = [];
        pasteCut = cut;
        for (const path of paths) {
            if (cut && path === `${targetDir}/${path.substring(path.lastIndexOf("/") + 1)}`)
                continue; // Cutting back into the same folder changes nothing.
            const base = path.substring(path.lastIndexOf("/") + 1);
            pasteQueue.push({from: path, to: `${targetDir}/${freeName(targetDir, base, reserved)}`});
        }
        if (!pasteQueue.length) {
            if (cut) {
                DesktopIcons.clearCutClipboard();
                clipboardClear.running = true;
            }
            return;
        }
        pasteTargets = targetDir === Paths.desktop ? pasteQueue.map(item => item.to) : [];
        pasteNext();
    }

    function pasteNext(): void {
        if (!pasteQueue.length) {
            selection = pasteTargets;
            if (pasteTargets.length) {
                const grid = gridFor(pasteScreen);
                DesktopIcons.placeMany(pasteScreen, pasteTargets, pasteCell, grid.columns, grid.rows);
            }
            pasteTargets = [];
            if (pasteCut) {
                DesktopIcons.clearCutClipboard();
                clipboardClear.running = true;
            }
            pasteCut = false;
            return;
        }
        const item = pasteQueue[0];
        pasteProcess.command = pasteCut ? ["mv", "--", item.from, item.to] : ["cp", "-r", "--", item.from, item.to];
        pasteProcess.running = true;
    }

    onWidthChanged: relayout()
    onHeightChanged: relayout()
    onColumnsChanged: relayout()
    onRowsChanged: relayout()
    Component.onCompleted: relayout()
    Component.onDestruction: {
        if (DesktopIcons.drag.from === screenName)
            DesktopIcons.endDrag();
    }

    Connections {
        target: Screens
        function onScreensChanged(): void {
            root.relayout();
            root.prune();
        }
    }

    FileSystemModel {
        id: files
        path: Paths.desktop
        showHidden: false
        watchChanges: true
        foldersFirst: true
        sortBy: FileSystemModel.Name
        onEntriesChanged: {
            root.relayout();
            root.prune();
        }
    }

    Connections {
        target: DesktopIcons
        function onPositionsChanged(): void {
            root.relayout();
            root.prune();
        }
    }

    // Keys on the desktop, named so the menu and the tests share them.
    function copySelection(cut: bool): void {
        if (selection.length > 0)
            copyToClipboard(selection, cut);
    }

    function pasteSelection(): void {
        pasteFromClipboard(Paths.desktop);
    }

    function selectAll(): void {
        selection = entries().filter(entry => onThisScreen(entry.path)).map(entry => entry.path);
    }

    function clearSelection(): void {
        selection = [];
    }

    function dismiss(): void {
        if (contextMenu.expanded)
            contextMenu.expanded = false;
        else
            clearSelection();
    }

    // Hyprland gives keyboard focus only to top layer surfaces, so desktop
    // keys come through this input-transparent bridge. It takes them with
    // exclusive focus while the desktop was clicked and the pointer is on it.
    PanelWindow {
        id: keyboardBridge

        visible: root.visible
        anchors.top: true
        anchors.left: true
        anchors.right: true
        implicitHeight: 1
        color: "transparent"
        WlrLayershell.namespace: "hyprstack-desktop-keys"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: root.wantsDesktopKeys
            ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        mask: Region {}

        Item {
            anchors.fill: parent

            Shortcut {
                sequence: "Ctrl+C"
                enabled: root.selection.length > 0
                onActivated: root.copySelection(false)
            }
            Shortcut {
                sequence: "Ctrl+X"
                enabled: root.selection.length > 0
                onActivated: root.copySelection(true)
            }
            Shortcut {
                sequence: "Ctrl+V"
                onActivated: root.pasteSelection()
            }
            Shortcut {
                sequence: "Ctrl+A"
                onActivated: root.selectAll()
            }
            Shortcut {
                sequence: "Delete"
                enabled: root.selection.length > 0
                onActivated: root.trash(root.selection)
            }
            Shortcut {
                sequence: "F2"
                enabled: root.selection.length === 1
                onActivated: root.startRename(root.selection[0])
            }
            Shortcut {
                sequence: "Return"
                enabled: root.selection.length > 0
                onActivated: root.openEntry(root.entryFor(root.selection[0]))
            }
            Shortcut {
                sequence: "Escape"
                onActivated: root.dismiss()
            }
        }
    }

    // The empty desktop: click to deselect, drag for the rubber band,
    // right click for the desktop menu.
    MouseArea {
        id: surface
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: mouse => {
            root.desktopActive = true;
            if (mouse.button === Qt.RightButton) {
                root.cancelEdit();
                root.openMenu(mouse.x, mouse.y, root.pathAt(mouse.x, mouse.y));
                return;
            }
            root.cancelEdit();
            appPicker.close();
            const append = (mouse.modifiers & Qt.ControlModifier) !== 0;
            root.bandBase = append ? root.selection : [];
            if (!append)
                root.selection = [];
            root.bandStartX = root.bandX = mouse.x;
            root.bandStartY = root.bandY = mouse.y;
            root.banding = true;
        }
        onPositionChanged: mouse => {
            if (!root.banding)
                return;
            root.bandX = Math.max(0, Math.min(root.width, mouse.x));
            root.bandY = Math.max(0, Math.min(root.height, mouse.y));
            root.updateBandSelection((mouse.modifiers & Qt.ControlModifier) !== 0);
        }
        onReleased: root.banding = false
    }

    Repeater {
        id: icons
        model: files
        delegate: Item {
            id: delegate

            objectName: `desktopIcon_${modelData?.name ?? ""}`

            required property int index
            required property var modelData

            readonly property var entry: modelData
            readonly property string path: entry?.path ?? ""
            readonly property bool isShortcut: (entry?.suffix ?? "").toLowerCase() === "desktop"
            property var shortcutInfo: ({name: "", icon: ""})
            readonly property string displayName: isShortcut && shortcutInfo.name ? shortcutInfo.name : (entry?.name ?? "")
            readonly property var cell: root.layout[path] ?? [0, 0]
            readonly property url iconUrl: root.iconSource(entry, shortcutInfo.icon)

            FileView {
                path: delegate.isShortcut ? delegate.path : ""
                printErrors: false
                onLoaded: delegate.shortcutInfo = root.parseDesktopEntry(text())
            }

            width: root.cellWidth
            height: root.cellHeight
            x: root.cellX(cell[0])
            y: root.cellY(cell[1])
            z: dragLayer.drag.active ? 10 : 0
            // Every icon belongs to exactly one display.
            visible: path.length > 0 && root.onThisScreen(path)
            // Cut entries wait for their paste dimmed.
            opacity: DesktopIcons.clipboard.cut && DesktopIcons.clipboard.paths.includes(path) ? 0.5 : 1

            Behavior on opacity {
                Anim {}
            }

            Item {
                id: content

                width: delegate.width
                height: delegate.height

                Behavior on x {
                    enabled: !dragLayer.drag.active
                    Anim {}
                }
                Behavior on y {
                    enabled: !dragLayer.drag.active
                    Anim {}
                }
                Behavior on scale {
                    Anim {}
                }

                scale: dragLayer.drag.active ? 1.05 : 1

                StyledRect {
                    anchors.fill: parent
                    anchors.margins: Tokens.spacing.extraSmall
                    radius: Tokens.rounding.medium
                    color: Qt.alpha(Colours.palette.m3primary,
                        root.selection.includes(delegate.path) ? 0.24 : (dragLayer.containsMouse ? 0.08 : 0))
                }

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.topMargin: Tokens.padding.small
                    spacing: Tokens.spacing.extraSmall

                    Item {
                        width: Math.round(root.iconSize * Tokens.scale)
                        height: width
                        x: (parent.width - width) / 2

                        CachingIconImage {
                            id: image
                            anchors.fill: parent
                            source: delegate.iconUrl
                        }

                        MaterialIcon {
                            anchors.centerIn: parent
                            visible: image.status !== Image.Ready
                            text: delegate.entry?.isDir ? "folder" : "draft"
                            color: delegate.entry?.isDir ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                            fill: delegate.entry?.isDir ? 1 : 0
                            fontStyle: Tokens.font.icon.builders.extraLarge.scale(2).build()
                        }
                    }

                    StyledText {
                        width: parent.width - Tokens.padding.small * 2
                        x: (parent.width - width) / 2
                        horizontalAlignment: Text.AlignHCenter
                        text: delegate.displayName
                        font.pointSize: Math.max(6, Tokens.font.body.small.pointSize * root.iconScale)
                        color: "white"
                        style: Text.Outline
                        styleColor: Qt.alpha("black", 0.6)
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }
            }

            StateLayer {
                id: dragLayer

                anchors.fill: parent
                radius: Tokens.rounding.medium
                color: "white"

                drag.target: content

                onClicked: mouse => {
                    root.desktopActive = true;
                    root.cancelEdit();
                    appPicker.close();
                    if ((mouse.modifiers & Qt.ControlModifier) !== 0) {
                        root.selection = root.selection.includes(delegate.path)
                            ? root.selection.filter(path => path !== delegate.path)
                            : [...root.selection, delegate.path];
                    } else {
                        root.selection = [delegate.path];
                    }
                }
                onDoubleClicked: root.openEntry(delegate.entry)
                onPositionChanged: {
                    if (!drag.active)
                        return;
                    const monitor = Hypr.monitorFor(root.screen);
                    const x = (monitor?.x ?? 0) + delegate.x + content.x;
                    const y = (monitor?.y ?? 0) + delegate.y + content.y;
                    if (DesktopIcons.drag.active)
                        DesktopIcons.moveDrag(x, y);
                    else
                        DesktopIcons.beginDrag(delegate.path, root.screenName, x, y);
                }
                onCanceled: DesktopIcons.endDrag()
                onReleased: {
                    // The drag may already be finished by the time the release
                    // arrives; a moved content is the reliable sign of a drop.
                    if (content.x === 0 && content.y === 0) {
                        DesktopIcons.endDrag();
                        return;
                    }
                    const monitor = Hypr.monitorFor(root.screen);
                    const globalX = (monitor?.x ?? 0) + delegate.x + content.x;
                    const globalY = (monitor?.y ?? 0) + delegate.y + content.y;
                    const target = root.monitorAt(globalX + root.cellWidth / 2, globalY + root.cellHeight / 2);
                    Qt.callLater(() => {
                        content.x = 0;
                        content.y = 0;
                    });
                    DesktopIcons.endDrag();
                    const folder = root.folderAt(delegate.x + content.x + root.cellWidth / 2,
                        delegate.y + content.y + root.cellHeight / 2);
                    if (folder && folder.path !== delegate.path) {
                        // Dropped on a folder: the icon goes inside it.
                        root.moveInto(folder.path, root.selection.includes(delegate.path)
                            ? root.selection : [delegate.path]);
                        return;
                    }
                    if (target && target.name !== root.screenName) {
                        // Dropped on another display: the icon moves there.
                        DesktopIcons.relocate(root.screenName, target.name, delegate.path,
                            root.cellOn(target, globalX, globalY));
                        return;
                    }
                    const column = Math.max(0, Math.min(root.columns - 1,
                        Math.round((delegate.x + content.x - root.marginLeft) / root.cellWidth)));
                    const row = Math.max(0, Math.min(root.rows - 1,
                        Math.round((delegate.y + content.y - root.marginTop) / root.cellHeight)));
                    const displaced = root.pathAtCell(column, row);
                    // An icon only temporarily drawn here from a display that
                    // is away keeps its own place there.
                    const saved = displaced ? DesktopIcons.savedScreen(displaced) : "";
                    const swaps = displaced && (saved === "" || saved === root.screenName);
                    DesktopIcons.moveTo(root.screenName, delegate.path, [column, row],
                        swaps ? displaced : "", swaps ? root.layout[displaced] : null);
                }
            }
        }
    }

    StyledRect {
        objectName: "desktopIconsBand"
        visible: root.banding
        z: 50
        x: Math.min(root.bandStartX, root.bandX)
        y: Math.min(root.bandStartY, root.bandY)
        width: Math.abs(root.bandX - root.bandStartX)
        height: Math.abs(root.bandY - root.bandStartY)
        radius: Tokens.rounding.small
        color: Qt.alpha(Colours.palette.m3primary, 0.12)
        border.width: 1
        border.color: Colours.palette.m3primary
    }

    // Shows where an icon dragged from another display will land.
    StyledRect {
        objectName: "desktopIconsDropCell"
        visible: root.dropCell !== null
        z: 60
        x: root.dropCell ? root.cellX(root.dropCell[0]) : 0
        y: root.dropCell ? root.cellY(root.dropCell[1]) : 0
        width: root.cellWidth
        height: root.cellHeight
        radius: Tokens.rounding.medium
        color: Qt.alpha(Colours.palette.m3primary, 0.18)
        border.width: 1
        border.color: Colours.palette.m3primary
    }

    // Shows the folder an icon dragged over it will go into.
    StyledRect {
        objectName: "desktopIconsDropFolder"
        visible: root.dropFolder !== null
        z: 55
        x: root.dropFolder ? root.iconRect(root.dropFolder.path).x : 0
        y: root.dropFolder ? root.iconRect(root.dropFolder.path).y : 0
        width: root.cellWidth
        height: root.cellHeight
        radius: Tokens.rounding.medium
        color: Qt.alpha(Colours.palette.m3primary, 0.24)
        border.width: 2
        border.color: Colours.palette.m3primary
    }

    // The menu is positioned at the click and fills the window while open.
    Item {
        id: menuAnchor
        width: 1
        height: 1
    }

    Menu {
        id: contextMenu

        objectName: "desktopIconsMenu"

        attachTo: menuAnchor
        attachSideX: Menu.Left
        attachSideY: Menu.Top
        thisSideX: Menu.Left
        thisSideY: Menu.Top
        onItemSelected: item => root.runAction(item.value)
    }

    Component {
        id: menuItemComponent
        MenuItem {}
    }

    // The size row lives inside the desktop menu.
    Component {
        id: sizeSliderComponent

        ColumnLayout {
            spacing: Tokens.spacing.extraSmall

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                MaterialIcon {
                    Layout.alignment: Qt.AlignVCenter
                    text: "photo_size_select_large"
                    color: Colours.palette.m3onSurfaceVariant
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.alignment: Qt.AlignVCenter
                    text: Tr.tr("Icon size")
                    elide: Text.ElideRight
                    color: Colours.palette.m3onSurface
                }

                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    horizontalAlignment: Text.AlignRight
                    text: `${DesktopIcons.iconSize} px`
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            StyledSlider {
                objectName: "desktopIconSizeSlider"

                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                from: 24
                to: 128
                stepSize: 2
                value: DesktopIcons.iconSize
                onInteraction: position => DesktopIcons.setSize(from + (to - from) * position)
            }
        }
    }

    AppPicker {
        id: appPicker

        onPicked: entry => ThemeSync.launchEntry(entry, appPicker.targetPath)
    }

    // Rename editor.
    Elevation {        id: renamePanel

        objectName: "desktopIconsRename"
        visible: false
        z: 100
        level: 2
        radius: Tokens.rounding.large
        width: 260 * Tokens.scale
        height: renameField.implicitHeight + Tokens.padding.medium * 2

        StyledRect {
            anchors.fill: parent
            radius: parent.radius
            color: Colours.palette.m3surfaceContainerHigh
        }

        StyledTextField {
            id: renameField

            objectName: "desktopIconsRenameField"
            anchors.fill: parent
            anchors.margins: Tokens.padding.medium
            type: StyledTextField.Filled
            placeholderText: Tr.tr("New name")
            validate: /^[^\/]*$/
            errorText: Tr.tr("A name cannot contain /")
            emptyIsValid: false
            onAccepted: root.commitEdit()
            Keys.onEscapePressed: root.cancelEdit()
        }
    }

    Process {
        id: renameProcess

        onExited: (exitCode, exitStatus) => {
            const pending = root.pendingRename;
            root.pendingRename = null;
            if (exitCode === 0 && pending) {
                DesktopIcons.rename(pending.from, pending.to);
                root.cancelEdit();
            } else {
                Toaster.toast(Tr.tr("Rename failed"), Tr.tr("Unable to rename %1").arg(pending?.from ?? ""),
                    "error", Toast.Error);
            }
        }
    }

    // Where the cursor is, for actions that have no click of their own.
    Process {
        id: cursorProcess

        property var action: null

        command: ["hyprctl", "cursorpos"]
        stdout: StdioCollector {
            id: cursorOutput
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                const point = cursorOutput.text.trim().split(",").map(value => parseInt(value));
                if (point.length === 2 && !isNaN(point[0]) && !isNaN(point[1]))
                    root.cursor = Qt.point(point[0], point[1]);
            }
            const action = cursorProcess.action;
            cursorProcess.action = null;
            if (action)
                action();
        }
    }

    Process {
        id: createProcess

        property string path: ""

        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                const grid = root.gridFor(root.createScreen);
                DesktopIcons.placeMany(root.createScreen, [path], root.createCell, grid.columns, grid.rows);
                root.selection = [path];
                root.cancelEdit();
            } else {
                Toaster.toast(Tr.tr("Create failed"), Tr.tr("Unable to create %1").arg(path),
                    "error", Toast.Error);
            }
        }
    }

    Process {
        id: pasteProcess

        onExited: (exitCode, exitStatus) => {
            const item = root.pasteQueue[0];
            if (exitCode !== 0) {
                Toaster.toast(Tr.tr("Paste failed"), Tr.tr("Unable to paste %1").arg(item?.from ?? ""),
                    "error", Toast.Error);
                root.pasteQueue = [];
                root.pasteTargets = [];
                root.pasteCut = false;
                return;
            }
            root.pasteQueue = root.pasteQueue.slice(1);
            root.pasteNext();
        }
    }

    Process {
        id: clipboardWrite

        property string type: "text/uri-list"
        property string payload: ""

        stdinEnabled: true
        onStarted: {
            write(payload);
            stdinEnabled = false;
        }
    }

    Process {
        id: clipboardTypes

        command: ["wl-paste", "--list-types"]
        stdout: StdioCollector {
            onStreamFinished: root.readClipboardTypes(text)
        }
    }

    Process {
        id: clipboardRead

        stdout: StdioCollector {
            onStreamFinished: root.parseClipboard(text)
        }
    }

    Process {
        id: clipboardClear

        command: ["wl-copy", "--clear"]
    }

    Process {
        id: trashProcess

        property var paths: []

        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                for (const path of paths)
                    DesktopIcons.forget(path);
            } else {
                Toaster.toast(Tr.tr("Delete failed"), Tr.tr("Unable to move %1 to Trash").arg(paths.join(", ")),
                    "error", Toast.Error);
            }
        }
    }

    Process {
        id: moveProcess

        onExited: (exitCode, exitStatus) => {
            const item = root.moveQueue[0];
            if (exitCode !== 0) {
                Toaster.toast(Tr.tr("Move failed"), Tr.tr("Unable to move %1").arg(item?.from ?? ""),
                    "error", Toast.Error);
                root.moveQueue = [];
                return;
            }
            if (item)
                DesktopIcons.forget(item.from);
            root.moveQueue = root.moveQueue.slice(1);
            root.moveNext();
        }
    }
}
