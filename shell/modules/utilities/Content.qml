pragma ComponentBehavior: Bound

import "cards"
import QtQuick
import QtQuick.Layouts
import Hyprstack.Config
import Hyprstack.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.bar.popouts as BarPopouts

Item {
    id: root

    required property var props
    required property ScreenState screenState
    required property bool showStandaloneCards
    required property BarPopouts.Wrapper popouts
    required property matrix4x4 deformMatrix

    readonly property Brightness.Monitor monitor: Brightness.getMonitorForScreen(screenState.modelData)
    readonly property int enabledCards: Number(brightness.active) + Number(idleInhibit.active)
        + Number(record.active) + Number(toggles.active)
    readonly property real nonAnimHeight: (brightness.active ? brightness.implicitHeight : 0)
        + ((idleInhibit.item as IdleInhibit)?.nonAnimHeight ?? 0)
        + ((record.item as Record)?.nonAnimHeight ?? 0)
        + ((toggles.item as Toggles)?.implicitHeight ?? 0)
        + layout.spacing * Math.max(0, enabledCards - 1)

    implicitWidth: layout.implicitWidth
    implicitHeight: layout.implicitHeight

    ColumnLayout {
        id: layout

        anchors.fill: parent
        spacing: Tokens.spacing.medium

        Loader {
            id: idleInhibit

            Layout.fillWidth: true
            active: Config.utilities.cards.keepAwake && root.showStandaloneCards
            visible: active

            sourceComponent: IdleInhibit {
                objectName: "utilitiesKeepAwake"
            }
        }

        Loader {
            id: record

            Layout.fillWidth: true
            active: Config.utilities.cards.recorder && root.showStandaloneCards
            visible: active
            z: 1

            sourceComponent: Record {
                objectName: "utilitiesScreenRecorder"

                props: root.props
                screenState: root.screenState
            }
        }

        Loader {
            id: brightness

            Layout.fillWidth: true
            active: Config.osd.enableBrightness && !!root.monitor?.showSlider
            visible: active

            sourceComponent: StyledRect {
                implicitHeight: brightnessRow.implicitHeight + Tokens.padding.medium * 2
                radius: Tokens.rounding.large
                color: Colours.tPalette.m3surfaceContainer

                RowLayout {
                    id: brightnessRow
                    anchors.fill: parent
                    anchors.leftMargin: Tokens.padding.large
                    anchors.rightMargin: Tokens.padding.large
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: `brightness_${Math.round(slider.value * 6) + 1}`
                        color: Colours.palette.m3onSurfaceVariant
                    }

                    CustomMouseArea {
                        Layout.fillWidth: true
                        implicitHeight: 28 * Tokens.scale
                        function onWheel(event: WheelEvent): void {
                            const step = Math.sign(event.angleDelta.y) * GlobalConfig.services.brightnessIncrement;
                            root.monitor?.setBrightness(slider.value + step);
                        }

                        StyledSlider {
                            id: slider
                            objectName: "brightnessSlider"
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            Accessible.name: Tr.tr("Brightness")
                            value: root.monitor?.brightness ?? 0
                            onInteraction: v => root.monitor?.setBrightness(v)
                        }
                    }

                    StyledText {
                        text: Strings.percentOne(slider.value)
                        font: Tokens.font.body.small
                    }
                }
            }
        }

        Loader {
            id: toggles

            Layout.fillWidth: true
            active: Config.utilities.cards.quickToggles
            visible: active

            sourceComponent: Toggles {
                objectName: "utilitiesQuickToggles"

                screenState: root.screenState
                popouts: root.popouts
            }
        }
    }

    RecordingDeleteModal {
        props: root.props
        deformMatrix: root.deformMatrix
    }
}
