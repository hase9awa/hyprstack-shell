pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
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

    // Context menu and rename editor state.
    property string menuPath: ""
    property var menuItems: []
    property string renamingPath: ""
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
            cancelRename();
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

    function iconSource(entry: var): url {
        if (!entry)
            return "";
        if (entry.isImage)
            return Paths.fileUrl(entry.path);
        let names;
        if (!entry.isDir)
            names = entry.mimeType
                ? [entry.mimeType.replace("/", "-"), `${entry.mimeType.split("/")[0]}-x-generic`, "text-x-generic"]
                : ["text-x-generic"];
        else {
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
    }

    // Rename editor.

    function startRename(path: string): void {
        const entry = entryFor(path);
        if (!entry)
            return;
        renamingPath = path;
        renameField.text = entry.name;
        const rect = iconRect(path);
        renamePanel.x = Math.max(Tokens.spacing.small, Math.min(width - renamePanel.width, rect.x));
        const below = rect.y + rect.height + Tokens.spacing.small;
        renamePanel.y = below + renamePanel.height > height - marginBottom
            ? Math.max(Tokens.spacing.small, rect.y - renamePanel.height - Tokens.spacing.small) : below;
        renamePanel.visible = true;
        renameField.forceActiveFocus();
        renameField.selectAll();
    }

    function cancelRename(): void {
        renamingPath = "";
        pendingRename = null;
        renamePanel.visible = false;
        renameField.text = "";
    }

    function commitRename(): void {
        const path = renamingPath;
        const name = renameField.text.trim();
        if (!path)
            return;
        if (!name || name.includes("/")) {
            renameField.isError = true;
            return;
        }
        const target = path.substring(0, path.lastIndexOf("/") + 1) + name;
        if (target === path) {
            cancelRename();
            return;
        }
        pendingRename = {from: path, to: target};
        renameProcess.command = ["mv", "--", path, target];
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
                root.cancelRename();
                root.openMenu(mouse.x, mouse.y, root.pathAt(mouse.x, mouse.y));
                return;
            }
            root.cancelRename();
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
            readonly property var cell: root.layout[path] ?? [0, 0]
            readonly property url iconUrl: root.iconSource(entry)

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
                        text: delegate.entry?.name ?? ""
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
                    root.cancelRename();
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
            onAccepted: root.commitRename()
            Keys.onEscapePressed: root.cancelRename()
        }
    }

    Process {
        id: renameProcess

        onExited: (exitCode, exitStatus) => {
            const pending = root.pendingRename;
            root.pendingRename = null;
            if (exitCode === 0 && pending) {
                DesktopIcons.rename(pending.from, pending.to);
                root.cancelRename();
            } else {
                Toaster.toast(Tr.tr("Rename failed"), Tr.tr("Unable to rename %1").arg(pending?.from ?? ""),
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
