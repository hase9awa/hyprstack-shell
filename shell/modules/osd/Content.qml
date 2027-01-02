pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Hyprstack.Config
import Hyprstack.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils

Item {
    id: root

    required property bool onLeft
    required property real availableHeight
    property bool expanded: false
    readonly property real padding: Tokens.padding.large
    readonly property real masterWidth: Tokens.sizes.osd.sliderWidth
    readonly property real mixerWidth: 250 * Tokens.scale

    implicitWidth: masterWidth + padding * 2 + (expanded ? mixerWidth + Tokens.spacing.large : 0)
    implicitHeight: Math.max(master.implicitHeight, mixer.implicitHeight) + padding * 2

    ColumnLayout {
        id: master

        x: root.onLeft ? root.padding : root.width - root.padding - width
        anchors.verticalCenter: parent.verticalCenter
        width: root.masterWidth
        spacing: Tokens.spacing.small

        CustomMouseArea {
            function onWheel(event: WheelEvent): void {
                if (event.angleDelta.y > 0)
                    Audio.incrementVolume();
                else if (event.angleDelta.y < 0)
                    Audio.decrementVolume();
            }

            Layout.fillWidth: true
            implicitHeight: Tokens.sizes.osd.sliderHeight

            FilledSlider {
                anchors.fill: parent
                icon: Icons.getVolumeIcon(value, Audio.muted)
                value: Audio.volume
                to: GlobalConfig.services.maxVolume
                onMoved: Audio.setVolume(value)
            }
        }

        IconButton {
            objectName: "toggleAppVolumes"
            Layout.alignment: Qt.AlignHCenter
            type: IconButton.Text
            icon: root.expanded === root.onLeft ? "chevron_left" : "chevron_right"
            Accessible.name: Tr.tr("App volumes")
            onClicked: root.expanded = !root.expanded
        }
    }

    Loader {
        id: mixer

        active: root.expanded
        x: root.onLeft ? root.padding + root.masterWidth + Tokens.spacing.large : root.padding
        anchors.verticalCenter: parent.verticalCenter
        width: root.mixerWidth
        sourceComponent: ColumnLayout {
            spacing: Tokens.spacing.medium
            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("App volumes")
                font: Tokens.font.title.small
            }

            StyledText {
                Layout.fillWidth: true
                visible: !apps.count
                text: Tr.tr("No apps playing audio")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.body.small
                wrapMode: Text.WordWrap
            }

            ListView {
                id: apps

                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(contentHeight, root.availableHeight * 0.6, 340 * Tokens.scale)
                visible: count > 0
                clip: true
                spacing: Tokens.spacing.medium
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                model: Audio.playbackApps
                delegate: ColumnLayout {
                    id: app

                    required property var modelData
                    readonly property real volume: Math.max(0, ...modelData.streams.map(s => Audio.getStreamVolume(s)))
                    readonly property bool muted: modelData.streams.every(s => Audio.getStreamMuted(s))

                    width: ListView.view.width - Tokens.spacing.medium
                    spacing: Tokens.spacing.extraSmall

                    RowLayout {
                        Layout.fillWidth: true
                        IconButton {
                            type: IconButton.Text
                            icon: Icons.getVolumeIcon(app.volume, app.muted)
                            Accessible.name: app.modelData.name
                            onClicked: {
                                const mute = !app.muted;
                                for (const stream of app.modelData.streams)
                                    Audio.setStreamMuted(stream, mute);
                            }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: app.modelData.name
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font: Tokens.font.body.small
                        }
                        StyledText {
                            text: Strings.percentOne(app.volume)
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.medium
                        }
                    }

                    StyledSlider {
                        objectName: "appVolumeSlider"
                        Layout.fillWidth: true
                        Layout.topMargin: Tokens.spacing.extraSmall
                        Layout.bottomMargin: Tokens.spacing.small
                        Accessible.name: app.modelData.name
                        to: GlobalConfig.services.maxVolume
                        value: app.volume
                        onInteraction: fraction => {
                            for (const stream of app.modelData.streams)
                                Audio.setStreamVolume(stream, fraction * to);
                        }
                    }
                }
            }
        }
    }
}
