pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Hyprstack.Config
import Hyprstack.I18n
import qs.components
import qs.modules.nexus.common
import qs.services

PageBase {
    id: root

    function modeString(o: var): string {
        const rate = o.refreshRate ?? 0;
        const rounded = Math.abs(rate - Math.round(rate)) < 0.05 ? Math.round(rate) : rate.toFixed(2);
        return `${o.width}×${o.height} @ ${rounded} Hz · ${o.scale}×`;
    }

    title: Tr.tr("Displays")

    Component.onCompleted: Monitors.refresh()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Arrangement")
        }

        MonitorLayout {
            Layout.fillWidth: true
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            text: Tr.tr("Drag screens to move them; hold Shift for exact placement. Arrow keys nudge the focused screen, Shift gives 1 px steps.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        }

        RowButton {
            first: true
            last: true
            icon: "view_column"
            text: Tr.tr("Arrange automatically")
            subtext: Tr.tr("Line the screens up side by side without overlaps")
            disabled: !Monitors.canAutoArrange
            onClicked: Monitors.autoArrange()
        }

        SectionHeader {
            text: Tr.tr("Monitors")
        }

        Repeater {
            model: Monitors.outputs

            NavRow {
                required property var modelData
                required property int index

                first: index === 0
                last: index === Monitors.outputs.length - 1
                icon: "monitor"
                text: `${modelData.make ?? ""} ${modelData.model ?? ""}`.trim() || modelData.name
                subtext: {
                    if (modelData.disabled)
                        return Tr.trCtx("Disabled", "display");
                    const primary = Monitors.primaryName() === modelData.name ? ` · ${Tr.trCtx("Primary", "display")}` : "";
                    return `${modelData.name} · ${root.modeString(modelData)}${primary}`;
                }
                onClicked: {
                    root.nState.selectedMonitor = modelData.name;
                    root.nState.openSubPage(1);
                }
            }
        }

        SectionHeader {
            text: Tr.tr("Night light")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Filter blue light")
            subtext: NightLight.probed && !NightLight.available ? Tr.tr("Requires hyprsunset to be installed") : Tr.tr("Warm the screen colours in the evening")
            checked: NightLight.available && NightLight.enabled
            disabled: !NightLight.available
            onToggled: GlobalConfig.display.nightLightEnabled = checked
        }

        ToggleRow {
            text: Tr.tr("Enable automatically on a schedule")
            subtext: Tr.tr("Turn the filter on between the times below, even when the switch is off")
            checked: NightLight.available && GlobalConfig.display.nightLightScheduleEnabled
            disabled: !NightLight.available
            onToggled: GlobalConfig.display.nightLightScheduleEnabled = checked
        }

        TextFieldRow {
            id: startTimeRow

            visible: NightLight.available && GlobalConfig.display.nightLightScheduleEnabled
            label: Tr.tr("From")
            subtext: Tr.tr("HH:MM (24-hour)")
            value: NightLight.startTime
            maximumLength: 5
            smallField: true
            onEditingFinished: value => {
                NightLight.setStartTime(value);
                startTimeRow.field.text = Qt.binding(() => startTimeRow.value);
            }
        }

        TextFieldRow {
            id: endTimeRow

            visible: NightLight.available && GlobalConfig.display.nightLightScheduleEnabled
            label: Tr.tr("To")
            subtext: Tr.tr("HH:MM (24-hour)")
            value: NightLight.endTime
            maximumLength: 5
            smallField: true
            onEditingFinished: value => {
                NightLight.setEndTime(value);
                endTimeRow.field.text = Qt.binding(() => endTimeRow.value);
            }
        }

        SliderRow {
            objectName: "nightLightTemperatureRow"
            visible: NightLight.available
            icon: "brightness_6"
            label: Tr.tr("Temperature")
            valueLabel: `${GlobalConfig.display.nightLightTemperature} K`
            value: Math.max(0, Math.min(1, (6500 - GlobalConfig.display.nightLightTemperature) / (6500 - 2500)))
            onMoved: v => GlobalConfig.display.nightLightTemperature = Math.round(6500 - v * (6500 - 2500))
        }

        RowButton {
            objectName: "nightLightResetTemperature"
            visible: NightLight.available
            last: true
            icon: "restart_alt"
            text: Tr.tr("Reset temperature")
            subtext: `${NightLight.defaultTemperature} K`
            disabled: GlobalConfig.display.nightLightTemperature === NightLight.defaultTemperature
            onClicked: NightLight.resetTemperature()
        }
    }
}
