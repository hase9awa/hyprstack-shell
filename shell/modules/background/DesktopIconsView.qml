pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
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
    readonly property bool editing: renamePanel.visible

    readonly property real cellWidth: 96 * Tokens.scale
    readonly property real cellHeight: 104 * Tokens.scale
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
            if (item?.path && x >= item.x && x <= item.x + item.width && y >= item.y && y <= item.y + item.height)
                return item.path;
        }
        return "";
    }

    function pathAtCell(column: int, row: int): string {
        for (let index = 0; index < icons.count; index++) {
            const item = icons.itemAt(index);
            const cell = item?.cell;
            if (cell && cell[0] === column && cell[1] === row)
                return item.path;
        }
        return "";
    }

    // Saved cells first, clamped to what the screen shows, then the first
    // free cells for everything else, filling columns from the top.
    function relayout(): void {
        const list = entries();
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
        const paths = entries().map(entry => entry.path);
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
            add(Tr.tr("Open in file manager"), "folder_open", "reveal");
            add(Tr.tr("Rename"), "edit", "rename");
            add(Tr.tr("Move to Trash"), "delete", "trash");
        } else {
            add(Tr.tr("New folder"), "create_new_folder", "new-folder");
            add(Tr.tr("New file"), "note_add", "new-file");
        }
        add(Tr.tr("Refresh"), "refresh", "refresh");
        menuItems = items;
        contextMenu.items = items;
        contextMenu.active = items[0] ?? null;
        contextMenu.expanded = true;
    }

    function runAction(action: string): void {
        const path = menuPath;
        if (action === "open")
            openEntry(entryFor(path));
        else if (action === "reveal")
            Quickshell.execDetached([...GlobalConfig.general.apps.explorer, path]);
        else if (action === "rename")
            startRename(path);
        else if (action === "trash")
            trash(path);
        else if (action === "refresh")
            files.refresh();
        else if (action === "new-folder")
            startCreate(true, menuAnchor.x, menuAnchor.y);
        else if (action === "new-file")
            startCreate(false, menuAnchor.x, menuAnchor.y);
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
        creating = true;
        creatingFolder = folder;
        renamingPath = "";
        renameField.text = uniqueName(folder ? Tr.tr("New folder") : Tr.tr("New file"));
        placeEditor(x, y + Tokens.spacing.small);
        showEditor();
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

    function trash(path: string): void {
        if (!path)
            return;
        trashProcess.path = path;
        trashProcess.command = ["gio", "trash", path];
        trashProcess.running = true;
    }

    onWidthChanged: relayout()
    onHeightChanged: relayout()
    Component.onCompleted: relayout()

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
        function onPositionsChanged(): void { root.relayout(); }
    }

    // The empty desktop: click to deselect, drag for the rubber band,
    // right click for the desktop menu.
    MouseArea {
        id: surface
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: mouse => {
            if (mouse.button === Qt.RightButton) {
                root.cancelEdit();
                root.openMenu(mouse.x, mouse.y, root.pathAt(mouse.x, mouse.y));
                return;
            }
            root.cancelEdit();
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
                        width: Math.round(52 * Tokens.scale)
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
                    root.cancelEdit();
                    if ((mouse.modifiers & Qt.ControlModifier) !== 0) {
                        root.selection = root.selection.includes(delegate.path)
                            ? root.selection.filter(path => path !== delegate.path)
                            : [...root.selection, delegate.path];
                    } else {
                        root.selection = [delegate.path];
                    }
                }
                onDoubleClicked: root.openEntry(delegate.entry)
                onReleased: {
                    // The drag may already be finished by the time the release
                    // arrives; a moved content is the reliable sign of a drop.
                    if (content.x === 0 && content.y === 0)
                        return;
                    const column = Math.max(0, Math.min(root.columns - 1,
                        Math.round((delegate.x + content.x - root.marginLeft) / root.cellWidth)));
                    const row = Math.max(0, Math.min(root.rows - 1,
                        Math.round((delegate.y + content.y - root.marginTop) / root.cellHeight)));
                    Qt.callLater(() => {
                        content.x = 0;
                        content.y = 0;
                    });
                    const displaced = root.pathAtCell(column, row);
                    DesktopIcons.moveTo(root.screenName, delegate.path, [column, row],
                        displaced, root.layout[displaced]);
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

    // Rename editor.
    Elevation {
        id: renamePanel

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

    Process {
        id: createProcess

        property string path: ""

        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                root.selection = [path];
                root.cancelEdit();
            } else {
                Toaster.toast(Tr.tr("Create failed"), Tr.tr("Unable to create %1").arg(path),
                    "error", Toast.Error);
            }
        }
    }

    Process {
        id: trashProcess

        property string path: ""

        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0)
                DesktopIcons.forget(path);
            else
                Toaster.toast(Tr.tr("Delete failed"), Tr.tr("Unable to move %1 to Trash").arg(path),
                    "error", Toast.Error);
        }
    }
}
