pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Hyprstack.Config
import Hyprstack.I18n
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.images
import qs.services
import qs.utils

// The second level of the desktop menu: choose the program that opens a file.
Elevation {
    id: root

    objectName: "desktopIconsAppPicker"

    property string targetPath: ""
    property bool opened: false
    readonly property var choices: {
        const query = search.text.trim().toLowerCase();
        const list = [...DesktopEntries.applications.values]
            .filter(entry => !entry.noDisplay && (!query || entry.name.toLowerCase().includes(query)));
        return list.sort((a, b) => a.name.localeCompare(b.name));
    }

    signal picked(entry: var)

    function open(path: string, x: real, y: real): void {
        targetPath = path;
        search.text = "";
        list.currentIndex = -1;
        x = Math.max(Tokens.spacing.small, Math.min(parent.width - width, x));
        y = Math.max(Tokens.spacing.small, Math.min(parent.height - height, y));
        root.x = x;
        root.y = y;
        opened = true;
        search.forceActiveFocus();
    }

    function close(): void {
        opened = false;
        search.text = "";
    }

    function choose(index: int): void {
        const entry = choices[index];
        if (!entry)
            return;
        picked(entry);
        close();
    }

    visible: opened
    z: 110
    level: 2
    radius: Tokens.rounding.large

    width: 300 * Tokens.scale
    height: contents.implicitHeight + contents.anchors.margins * 2

    StyledRect {
        anchors.fill: parent
        radius: parent.radius
        color: Colours.palette.m3surfaceContainerHigh
    }

    ColumnLayout {
        id: contents

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.medium
        spacing: Tokens.spacing.small

        StyledText {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: Tr.tr("Open with")
            font: Tokens.font.title.small
            elide: Text.ElideRight
        }

        StyledText {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.targetPath.substring(root.targetPath.lastIndexOf("/") + 1)
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.medium
            elide: Text.ElideMiddle
        }

        SearchBar {
            id: search

            objectName: "desktopIconsAppSearch"
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.extraSmall
            placeholderText: Tr.tr("Search applications")

            onAccepted: root.choose(list.currentIndex >= 0 ? list.currentIndex : 0)
            Keys.onEscapePressed: root.close()
            Keys.onDownPressed: {
                list.incrementCurrentIndex();
                list.positionViewAtIndex(list.currentIndex, ListView.Contain);
            }
            Keys.onUpPressed: {
                list.decrementCurrentIndex();
                list.positionViewAtIndex(list.currentIndex, ListView.Contain);
            }
        }

        ListView {
            id: list

            objectName: "desktopIconsAppList"
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(contentHeight, 260 * Tokens.scale)
            visible: count > 0
            clip: true
            spacing: Tokens.spacing.extraSmall
            model: root.choices

            StyledScrollBar.vertical: StyledScrollBar {
                flickable: list
            }

            delegate: StyledRect {
                id: app

                required property int index
                required property var modelData

                readonly property bool current: ListView.isCurrentItem

                width: list.width
                implicitHeight: appRow.implicitHeight + Tokens.padding.small * 2

                radius: Tokens.rounding.medium
                color: Qt.alpha(Colours.palette.m3secondaryContainer, current ? 1 : 0)

                StateLayer {
                    color: app.current ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                    onClicked: root.choose(app.index)
                }

                RowLayout {
                    id: appRow

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Tokens.padding.small
                    anchors.rightMargin: Tokens.padding.small
                    spacing: Tokens.spacing.medium

                    CachingIconImage {
                        Layout.preferredWidth: 22 * Tokens.scale
                        Layout.preferredHeight: Layout.preferredWidth
                        source: Icons.getAppIcon(app.modelData?.id ?? "", "application-x-executable")
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: app.modelData?.name ?? ""
                        color: app.current ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                        elide: Text.ElideRight
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.padding.small
            visible: list.count === 0
            horizontalAlignment: Text.AlignHCenter
            text: Tr.tr("No applications available")
            color: Colours.palette.m3onSurfaceVariant
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        }
    }
}
