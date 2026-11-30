pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Hyprstack.Config
import Hyprstack.I18n
import qs.components.controls
import qs.modules.nexus.common
import qs.services

PageBase {
    id: root

    isSubPage: true

    readonly property var output: Monitors.output(nState.selectedMonitor) ?? Monitors.outputs.find(o => !o.disabled) ?? Monitors.outputs[0] ?? null
    readonly property var record: output ? Monitors.recordFor(output.name) : null
    readonly property bool canConfigure: Monitors.canConfigure(output?.name ?? "")
    readonly property var modes: {
        const parsed = [];
        for (const mode of output?.availableModes ?? []) {
            const p = Monitors.parseMode(mode);
            if (p)
                parsed.push(p);
        }
        return parsed;
    }
    readonly property list<string> resolutions: {
        const seen = [];
        for (const p of modes) {
            const res = `${p.width}x${p.height}`;
            if (!seen.includes(res))
                seen.push(res);
        }
        return seen;
    }
    readonly property string currentResolution: record ? (Monitors.parseMode(record.mode) ? `${Monitors.parseMode(record.mode).width}x${Monitors.parseMode(record.mode).height}` : "") : ""
    readonly property real currentRate: record ? (Monitors.parseMode(record.mode)?.rate ?? 0) : 0
    readonly property list<real> currentRates: {
        const rates = [];
        for (const p of modes) {
            if (`${p.width}x${p.height}` === currentResolution && !rates.includes(p.rate))
                rates.push(p.rate);
        }
        return rates.sort((a, b) => b - a);
    }
    readonly property int enabledCount: Monitors.outputs.filter(o => !o.disabled).length
    // Adaptive sync is offered only on outputs that report the capability;
    // headless and mirrored outputs never do.
    readonly property bool vrrCapable: output?.hardwareDetails?.vrrCapable === true
    readonly property list<var> cleanScales: {
        const p = Monitors.parseMode(root.record?.mode ?? "");
        return p ? Monitors.cleanScalesFor(p.width, p.height) : [1];
    }
    readonly property string logicalSizeText: {
        const p = Monitors.parseMode(root.record?.mode ?? "");
        const scale = root.record?.scale ?? 1;
        if (!p || scale <= 0)
            return "";
        return Tr.tr("Logical resolution: %1×%2").arg(Math.round(p.width / scale)).arg(Math.round(p.height / scale));
    }

    function scaleText(scale: real): string {
        return `${Math.round(scale * 10000) / 100}%`;
    }

    function rateString(rate: real): string {
        return Math.abs(rate - Math.round(rate)) < 0.05 ? String(Math.round(rate)) : rate.toFixed(2);
    }

    function applyMode(resolution: string, rate: real): void {
        Monitors.apply(output.name, {
            mode: `${resolution}@${rateString(rate)}`
        });
    }

    title: output ? `${output.make ?? ""} ${output.model ?? ""}`.trim() || output.name : Tr.tr("Display")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: root.output?.name ?? ""
        }

        SectionHeader {
            visible: Monitors.manualOutputs?.includes(root.output?.name) === true
            text: Tr.tr("Managed by your Hyprland configuration")
        }

        ToggleRow {
            first: true
            text: Tr.trCtx("Enabled", "toggle label")
            subtext: Tr.tr("Use this output")
            checked: root.output !== null && !root.output.disabled
            enabled: root.canConfigure && (root.output.disabled || root.enabledCount > 1)
            onToggled: Monitors.apply(root.output.name, {
                disabled: !checked
            })
        }

        ToggleRow {
            last: true
            text: Tr.tr("Primary display")
            subtext: Tr.tr("The cursor starts on this screen when you log in")
            checked: root.output !== null && Monitors.primaryName() === root.output.name
            enabled: root.output !== null && !root.output.disabled
            onToggled: Monitors.setPrimary(checked ? root.output.name : "")
        }

        SectionHeader {
            visible: !root.output?.disabled
            text: Tr.tr("Mode")
        }

        SelectRow {
            visible: !root.output?.disabled
            enabled: root.canConfigure
            first: true
            label: Tr.tr("Resolution")
            menuItems: resolutionItems.instances
            active: menuItems.find(i => i.value === root.currentResolution) ?? null
            fallbackText: root.currentResolution || Tr.tr("Preferred")
            onSelected: item => {
                const rates = root.modes.filter(p => `${p.width}x${p.height}` === item.value).map(p => p.rate);
                const rate = rates.reduce((best, r) => Math.abs(r - root.currentRate) < Math.abs(best - root.currentRate) ? r : best, rates[0]);
                root.applyMode(item.value, rate);
            }

            Variants {
                id: resolutionItems

                model: root.resolutions

                MenuItem {
                    required property string modelData

                    text: modelData.replace("x", "×")
                    value: modelData
                }
            }
        }

        SelectRow {
            visible: !root.output?.disabled
            enabled: root.canConfigure
            label: Tr.tr("Refresh rate")
            menuItems: rateItems.instances
            active: menuItems.find(i => Math.abs(i.value - root.currentRate) < 0.05) ?? null
            fallbackText: root.currentRate > 0 ? `${root.rateString(root.currentRate)} Hz` : Tr.tr("Preferred")
            onSelected: item => root.applyMode(root.currentResolution, item.value)

            Variants {
                id: rateItems

                model: root.currentRates

                MenuItem {
                    required property real modelData

                    text: `${root.rateString(modelData)} Hz`
                    value: modelData
                }
            }
        }

        SelectRow {
            visible: !root.output?.disabled
            enabled: root.canConfigure
            last: true
            label: Tr.tr("Scale")
            subtext: root.logicalSizeText || Tr.tr("Size of interface elements on this screen")
            menuItems: scaleItems.instances
            active: menuItems.find(i => Math.abs(i.value - (root.record?.scale ?? 1)) < 0.001) ?? null
            fallbackText: root.scaleText(root.record?.scale ?? 1)
            onSelected: item => Monitors.apply(root.output.name, {
                scale: item.value
            })

            Variants {
                id: scaleItems

                model: root.cleanScales

                MenuItem {
                    required property real modelData

                    text: root.scaleText(modelData)
                    value: modelData
                }
            }
        }

        SectionHeader {
            visible: !root.output?.disabled
            text: Tr.tr("Orientation")
        }

        SelectRow {
            visible: !root.output?.disabled
            enabled: root.canConfigure
            first: true
            last: true
            label: Tr.tr("Orientation")
            menuItems: orientationItems.instances
            active: menuItems.find(i => i.value === (root.record?.transform ?? 0)) ?? null
            fallbackText: Tr.trCtx("Landscape", "display orientation")
            onSelected: item => Monitors.apply(root.output.name, {
                transform: item.value
            })

            Variants {
                id: orientationItems

                model: [
                    {
                        text: Tr.trCtx("Landscape", "display orientation"),
                        value: 0
                    },
                    {
                        text: Tr.trCtx("Portrait (90°)", "display orientation"),
                        value: 1
                    },
                    {
                        text: Tr.trCtx("Landscape (180°)", "display orientation"),
                        value: 2
                    },
                    {
                        text: Tr.trCtx("Portrait (270°)", "display orientation"),
                        value: 3
                    }
                ]

                MenuItem {
                    required property var modelData

                    text: modelData.text
                    value: modelData.value
                }
            }
        }

        SectionHeader {
            visible: root.vrrCapable && !root.output?.disabled
            text: Tr.tr("Adaptive sync")
        }

        SelectRow {
            visible: root.vrrCapable && !root.output?.disabled
            enabled: root.canConfigure
            first: true
            last: true
            label: Tr.tr("Adaptive sync")
            subtext: Tr.tr("Variable refresh rate for games and video")
            menuItems: vrrItems.instances
            active: menuItems.find(i => i.value === (root.record?.vrr ?? -1)) ?? null
            fallbackText: Tr.tr("Default (system setting)")
            onSelected: item => Monitors.apply(root.output.name, {
                vrr: item.value
            })

            Variants {
                id: vrrItems

                model: [
                    {
                        text: Tr.tr("Default (system setting)"),
                        value: -1
                    },
                    {
                        text: Tr.tr("Off"),
                        value: 0
                    },
                    {
                        text: Tr.tr("Fullscreen apps only"),
                        value: 2
                    },
                    {
                        text: Tr.tr("Always"),
                        value: 1
                    }
                ]

                MenuItem {
                    required property var modelData

                    text: modelData.text
                    value: modelData.value
                }
            }
        }

        SectionHeader {
            visible: root.output?.hardwareDetails?.hdr === true && !root.output?.disabled
            text: Tr.tr("Colour")
        }

        ToggleRow {
            visible: root.output?.hardwareDetails?.hdr === true && !root.output?.disabled
            enabled: root.canConfigure
            first: true
            last: true
            text: "HDR"
            subtext: Tr.tr("10-bit colour depth for HDR content")
            checked: root.record?.hdr ?? false
            onToggled: Monitors.apply(root.output.name, {
                hdr: checked
            })
        }

        SectionHeader {
            text: Tr.tr("Shell")
        }

        ToggleRow {
            first: true
            last: true
            text: Tr.tr("Show panels on this screen")
            subtext: Tr.tr("Taskbar, wallpapers and popups on this screen")
            checked: root.output ? GlobalConfig.forScreen(root.output.name).enabled : true
            onToggled: GlobalConfig.forScreen(root.output.name).enabled = checked
        }
    }
}
