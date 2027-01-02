pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Hyprstack.Components
import Hyprstack.Config
import Hyprstack.I18n
import Hyprstack.Models
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.components.images
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Wallpapers")
    isSubPage: true

    // Order of the automatic change, matching config::WallpaperOrder
    // (Random, Sequential).
    readonly property list<MenuItem> orderItems: [
        MenuItem {
            text: Tr.tr("Random order")
        },
        MenuItem {
            text: Tr.tr("In order")
        }
    ]

    // The folder dialog walks the wallpapers directory as segments, with the
    // home directory named rather than spelled out.
    function wallDirSegments(): list<string> {
        const dir = Paths.wallsdir;
        if (!dir || dir === Paths.home)
            return ["Home"];
        if (dir.startsWith(`${Paths.home}/`))
            return ["Home", ...dir.slice(Paths.home.length + 1).split("/")];
        return dir.split("/");
    }

    // The grid rebuilds once per folder, when that folder's scan has landed.
    // Rebuilding on the path change alone would measure the old entries
    // against the new folder and flash a grid of category stubs, and doing
    // it twice doubled the churn of several hundred tiles.
    property bool gridDirty: true
    property var gridPending: []
    property int gridRevealed: 0
    readonly property int gridChunk: 24
    // Dropping several hundred tiles in one go is the same freeze the
    // chunked reveal was written for, so the old grid leaves through the
    // same timer, a chunk a frame, before the new one starts filling.
    property bool gridClearing: false
    property int gridClearTotal: 0
    property double gridStamp: 0
    property int gridFrames: 0

    function rebuildGrid(): void {
        if (!gridDirty || Wallpapers.scanning)
            return;
        gridDirty = false;

        const started = Date.now();
        const baseDir = Paths.wallsdir;
        const categories = {};
        const walls = [];
        for (const w of Wallpapers.list) {
            if (w.parentDir !== baseDir) {
                const category = Wallpapers.getCategoryFor(w, baseDir);
                if (category && (!(category in categories) || categories[category].name.localeCompare(w.name) > 0))
                    categories[category] = w;
            } else {
                walls.push(w);
            }
        }
        walls.push(...Object.values(categories));
        walls.sort((a, b) => ((a.parentDir === baseDir) - (b.parentDir === baseDir)) || a.name.localeCompare(b.name));

        // Rows of a short folder stay full; an empty path marks a placeholder.
        while (walls.length < Config.nexus.wallpapersPerRow)
            walls.push(null);

        // Plain records rather than entries: the tiles only need strings, and
        // the old folder's entries are dropped with the old tiles below.
        const tiles = walls.map(w => {
            if (!w)
                return null;
            const isRoot = w.parentDir === baseDir;
            const category = isRoot ? "" : Wallpapers.getCategoryFor(w, baseDir);
            return {
                path: w.path,
                title: isRoot ? w.name : category.slice(0, 1).toUpperCase() + category.slice(1),
                isRoot,
                category
            };
        });

        // The model is only touched from the timer: the synchronous part of
        // a rebuild is building the records, and that is what the log line
        // measures.
        gridPending = tiles;
        gridRevealed = 0;
        gridStamp = started;
        gridFrames = 0;
        gridClearing = gridModel.count > 0;
        gridClearTotal = gridModel.count;
        gridRevealTimer.stop();
        if (gridClearing || gridRevealed < gridPending.length)
            gridRevealTimer.start();
        console.log(`wallpapers: grid rebuilt in ${Date.now() - started}ms (${tiles.length} tiles)`);
    }

    // One chunk per event-loop turn: creating or dropping several hundred
    // tiles at once blocks the whole shell, while chunks keep it painting
    // and let the preview requests stream out at a pace the interface can
    // absorb. Clearing runs first, then the reveal fills the emptied grid.
    function gridTick(): void {
        gridFrames++;
        if (gridClearing) {
            const drop = Math.min(gridChunk, gridModel.count);
            gridModel.remove(gridModel.count - drop, drop);
            if (gridModel.count > 0)
                return;
            gridClearing = false;
            console.log(`wallpapers: grid cleared in ${Date.now() - gridStamp}ms (${gridClearTotal} tiles, ${gridFrames} frames)`);
            gridFrames = 0;
            return;
        }
        revealGridChunk();
        if (gridRevealed >= gridPending.length) {
            gridRevealTimer.stop();
            console.log(`wallpapers: grid revealed in ${Date.now() - gridStamp}ms (${gridPending.length} tiles, ${gridFrames} frames)`);
        }
    }

    function revealGridChunk(): void {
        const next = Math.min(gridRevealed + gridChunk, gridPending.length);
        for (let i = gridRevealed; i < next; i++) {
            const tile = gridPending[i];
            gridModel.append(tile ?? { path: "", title: "", isRoot: false, category: "" });
        }
        gridRevealed = next;
    }

    Component.onCompleted: rebuildGrid()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.small

        ButtonRow {
            Layout.bottomMargin: Tokens.spacing.medium
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.small

            IconTextButton {
                icon: "photo_library"
                text: Tr.tr("Browse")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                onClicked: browseDialog.open()

                FileDialog {
                    id: browseDialog

                    title: Tr.tr("Select an image")
                    filterLabel: Tr.tr("Image files")
                    filters: Images.validImageExtensions
                    onAccepted: paths => {
                        Wallpapers.setWallpaper(paths[0]);
                        root.nState.closeSubPage();
                    }
                }
            }

            IconTextButton {
                icon: "shuffle"
                text: Tr.tr("Random")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                type: IconTextButton.Tonal
                onClicked: {
                    Wallpapers.setRandom();
                    root.nState.closeSubPage();
                }
            }

            IconTextButton {
                icon: "skip_next"
                text: Tr.trCtx("Next", "button")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                type: IconTextButton.Tonal
                disabled: !Wallpapers.canAdvance
                onClicked: Wallpapers.next()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.large
            spacing: Tokens.spacing.medium

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Local wallpapers")
                    font: Tokens.font.title.small
                    elide: Text.ElideMiddle
                }

                // The folder the grid and the random button both read from.
                StyledText {
                    Layout.fillWidth: true
                    text: Paths.shortenHome(Paths.wallsdir)
                    color: Colours.palette.m3outline
                    font: Tokens.font.body.small
                    elide: Text.ElideMiddle
                }
            }

            IconButton {
                icon: "folder"
                type: IconButton.Tonal
                Accessible.name: Tr.trCtx("Select folder", "button")
                onClicked: dirDialog.open()

                FileDialog {
                    id: dirDialog

                    mode: FileDialog.SelectFolder
                    title: Tr.tr("Select a folder with wallpapers")
                    cwd: root.wallDirSegments()
                    onAccepted: paths => {
                        if (paths[0] !== Paths.wallsdir)
                            GlobalConfig.paths.wallpaperDir = paths[0];
                    }
                }
            }
        }

        // What is on screen right now, so a change made here is visible
        // without going back to the parent page.
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            StyledClippingRect {
                implicitWidth: Math.round(128 * Tokens.scale)
                implicitHeight: Math.round(72 * Tokens.scale)
                radius: Tokens.rounding.medium
                color: Colours.tPalette.m3surfaceContainer

                FadeImage {
                    anchors.fill: parent
                    path: Wallpapers.actualCurrent
                    fadeOutAnim: Anim.FastEffects
                    fadeInAnim: Anim.FastEffects
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Current wallpaper")
                    font: Tokens.font.body.small
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Wallpapers.actualCurrent ? Wallpapers.actualCurrent.split("/").pop() : Tr.tr("No wallpaper selected")
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                    elide: Text.ElideMiddle
                }
            }
        }

        SectionHeader {
            Layout.topMargin: Tokens.spacing.medium
            text: Tr.tr("Automatic change")
        }

        ToggleRow {
            first: true
            objectName: "wallpaperAutoChange"
            text: Tr.tr("Change wallpaper automatically")
            subtext: GameMode.wallpaperSuppressed ? Tr.tr("Paused in game mode") : Tr.tr("From the folder above")
            enabled: Wallpapers.orderedPaths.length > 1
            checked: GlobalConfig.background.autoChange.enabled
            onToggled: GlobalConfig.background.autoChange.enabled = checked
        }

        SelectRow {
            objectName: "wallpaperAutoChangeOrder"
            label: Tr.tr("Order")
            subtext: GlobalConfig.background.autoChange.order === WallpaperOrder.Sequential
                ? Tr.tr("After the last wallpaper the list starts over") : ""
            enabled: Wallpapers.orderedPaths.length > 1 && GlobalConfig.background.autoChange.enabled
            menuItems: root.orderItems
            active: root.orderItems[GlobalConfig.background.autoChange.order]
            onSelected: item => GlobalConfig.background.autoChange.order = root.orderItems.indexOf(item)
        }

        StepperRow {
            last: true
            objectName: "wallpaperAutoChangeInterval"
            label: Tr.tr("Interval")
            subtext: Tr.tr("Minutes between changes")
            enabled: Wallpapers.orderedPaths.length > 1 && GlobalConfig.background.autoChange.enabled
            value: GlobalConfig.background.autoChange.interval / 60000
            from: 1
            to: 1440
            onMoved: v => GlobalConfig.background.autoChange.interval = Math.round(v * 60000)
        }

        // The grid fills from this model in chunks; see rebuildGrid() and
        // gridTick() for why the rebuild itself waits for the folder scan
        // and keeps its hands off the model until the timer runs.
        ListModel {
            id: gridModel
        }

        Timer {
            id: gridRevealTimer

            interval: 16
            repeat: true
            onTriggered: root.gridTick()
        }

        Connections {
            target: Wallpapers

            // The list lands while the scan is still marked running, so the
            // rebuild happens on the scanning change just after it.
            function onListChanged() {
                root.gridDirty = true;
                root.rebuildGrid();
            }
            function onScanningChanged() {
                root.rebuildGrid();
            }
        }

        GridLayout {
            Layout.fillWidth: true
            visible: Wallpapers.list.length > 0

            columns: Config.nexus.wallpapersPerRow
            rowSpacing: Tokens.spacing.medium
            columnSpacing: Tokens.spacing.large

            Repeater {
                id: localWalls

                model: gridModel

                WallItem {
                    required property string path
                    required property string title
                    required property bool isRoot
                    required property string category

                    // Empty placeholders for sizing
                    opacity: path !== "" ? 1 : 0
                    enabled: path !== ""

                    source: path
                    text: title
                    onClicked: {
                        if (isRoot) {
                            Wallpapers.setWallpaper(path);
                            root.nState.closeSubPage();
                        } else {
                            root.nState.selectedWallpaperCategory = category;
                            root.nState.openSubPage(2); // Category page
                        }
                    }
                }
            }
        }

        Loader {
            Layout.fillWidth: true

            asynchronous: true
            active: Wallpapers.list.length === 0
            visible: active

            sourceComponent: StyledRect {
                color: Colours.tPalette.m3surfaceContainer
                radius: Tokens.rounding.extraLarge
                implicitHeight: noWallsLayout.implicitHeight + Tokens.padding.extraExtraLarge * 2

                ColumnLayout {
                    id: noWallsLayout

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: "hide_image"
                        color: Colours.palette.m3outline
                        fontStyle: Tokens.font.icon.extraLarge
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Tr.tr("No local wallpapers found")
                        color: Colours.palette.m3outline
                        font: Tokens.font.title.small
                    }

                    IconTextButton {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: Tokens.spacing.medium
                        icon: "folder"
                        text: Tr.trCtx("Select folder", "button")
                        type: IconTextButton.Tonal
                        onClicked: dirDialog.open()
                    }
                }
            }
        }
    }
}
