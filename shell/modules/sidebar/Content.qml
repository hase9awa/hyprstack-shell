import QtQuick
import QtQuick.Layouts
import Hyprstack.Config
import qs.components
import qs.services

Item {
    id: root

    required property Props props
    required property ScreenState screenState
    readonly property alias scrolled: dock.scrolled

    ColumnLayout {
        id: layout

        anchors.fill: parent
        spacing: Tokens.spacing.medium

        StyledRect {
            Layout.fillWidth: true
            Layout.fillHeight: true

            radius: Tokens.rounding.large
            color: Colours.tPalette.m3surfaceContainerLow

            NotifDock {
                id: dock
                objectName: "sidebarNotifications"

                props: root.props
                screenState: root.screenState
            }
        }
    }
}
