pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Hyprstack.Config
import qs.components.misc

Singleton {
    id: root

    property list<var> ddcMonitors: []
    readonly property var ddcMonitorMap: {
        const map = {};
        for (const m of ddcMonitors)
            map[m.connector] = m;
        return map;
    }
    readonly property list<Monitor> monitors: variants.instances // qmllint disable incompatible-type
    property bool appleDisplayPresent: false

    function getMonitorForScreen(screen: ShellScreen): var {
        return screen ? monitors.find(m => m.modelData === screen) ?? null : null; // qmllint disable missing-property
    }

    function getMonitor(query: string): var {
        if (query === "active") {
            return monitors.find(m => m.modelData.name === Hypr.focusedMonitor?.name); // qmllint disable missing-property
        }

        if (query.startsWith("model:")) {
            const model = query.slice(6);
            return monitors.find(m => m.modelData.model === model); // qmllint disable missing-property
        }

        if (query.startsWith("serial:")) {
            const serial = query.slice(7);
            return monitors.find(m => m.modelData.serialNumber === serial); // qmllint disable missing-property
        }

        if (query.startsWith("id:")) {
            const id = parseInt(query.slice(3), 10);
            return monitors.find(m => Hypr.monitorFor(m.modelData)?.id === id); // qmllint disable missing-property
        }

        return monitors.find(m => m.modelData.name === query); // qmllint disable missing-property
    }

    function increaseBrightness(): void {
        const monitor = getMonitor("active");
        if (monitor)
            monitor.setBrightness(monitor.brightness + GlobalConfig.services.brightnessIncrement);
    }

    function decreaseBrightness(): void {
        const monitor = getMonitor("active");
        if (monitor)
            monitor.setBrightness(monitor.brightness - GlobalConfig.services.brightnessIncrement);
    }

    onMonitorsChanged: {
        ddcMonitors = [];
        ddcProc.running = true;
    }

    Variants {
        id: variants

        model: Quickshell.screens // Don't respect excluded screens cause ipc

        Monitor {}
    }

    Process {
        running: true
        command: ["sh", "-c", "asdbctl get"] // To avoid warnings if asdbctl is not installed
        stdout: StdioCollector {
            onStreamFinished: root.appleDisplayPresent = text.trim().length > 0
        }
    }

    Process {
        id: ddcProc

        command: ["ddcutil", "detect", "--brief"]
        stdout: StdioCollector {
            onStreamFinished: {
                const displays = [];
                for (const block of text.split(/\n\s*\n/)) {
                    const bus = block.match(/I2C bus:\s*\/dev\/i2c-(\d+)/);
                    const connector = block.match(/DRM connector:\s*(?:card\d+-)?(\S+)/);
                    if (block.trim().startsWith("Display ") && bus && connector)
                        displays.push({ busNum: bus[1], connector: connector[1] });
                }
                root.ddcMonitors = displays;
            }
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "brightnessUp"
        description: "Increase brightness"
        onPressed: root.increaseBrightness()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "brightnessDown"
        description: "Decrease brightness"
        onPressed: root.decreaseBrightness()
    }

    IpcHandler {
        function get(): real {
            return getFor("active");
        }

        // Allows searching by active/model/serial/id/name
        function getFor(query: string): real {
            const monitor = root.getMonitor(query);
            return monitor?.supported ? monitor.brightness : -1;
        }

        function set(value: string): string {
            return setFor("active", value);
        }

        // Handles brightness value like brightnessctl: 0.1, +0.1, 0.1-, 10%, +10%, 10%-
        function setFor(query: string, value: string): string {
            const monitor = root.getMonitor(query);
            if (!monitor)
                return "Invalid monitor: " + query;

            if (!monitor.supported)
                return "Brightness unavailable: " + query;

            let targetBrightness;
            if (value.endsWith("%-")) {
                const percent = parseFloat(value.slice(0, -2));
                targetBrightness = monitor.brightness - (percent / 100);
            } else if (value.startsWith("+") && value.endsWith("%")) {
                const percent = parseFloat(value.slice(1, -1));
                targetBrightness = monitor.brightness + (percent / 100);
            } else if (value.endsWith("%")) {
                const percent = parseFloat(value.slice(0, -1));
                targetBrightness = percent / 100;
            } else if (value.startsWith("+")) {
                const increment = parseFloat(value.slice(1));
                targetBrightness = monitor.brightness + increment;
            } else if (value.endsWith("-")) {
                const decrement = parseFloat(value.slice(0, -1));
                targetBrightness = monitor.brightness - decrement;
            } else if (value.includes("%") || value.includes("-") || value.includes("+")) {
                return `Invalid brightness format: ${value}\nExpected: 0.1, +0.1, 0.1-, 10%, +10%, 10%-`;
            } else {
                targetBrightness = parseFloat(value);
            }

            if (isNaN(targetBrightness))
                return `Failed to parse value: ${value}\nExpected: 0.1, +0.1, 0.1-, 10%, +10%, 10%-`;

            monitor.setBrightness(targetBrightness);

            return `Set monitor ${monitor.modelData.name} brightness to ${+monitor.brightness.toFixed(2)}`;
        }

        target: "brightness"
    }

    component Monitor: QtObject {
        id: monitor

        required property ShellScreen modelData
        readonly property var ddcInfo: modelData ? root.ddcMonitorMap[modelData.name] ?? null : null
        readonly property bool isDdc: ddcInfo !== null
        readonly property string busNum: ddcInfo?.busNum ?? ""
        readonly property bool isAppleDisplay: root.appleDisplayPresent && (modelData?.model ?? "").startsWith("StudioDisplay")
        property real brightness
        property real queuedBrightness: NaN

        readonly property var output: modelData ? Monitors.output(modelData.name) : null
        readonly property bool hdr: String(output?.colorManagementPreset ?? "").toLowerCase().startsWith("hdr")
        readonly property bool internal: /^(eDP|LVDS|DSI)(-|$)/i.test(modelData?.name ?? "")
        // brightnessctl can otherwise return a keyboard LED or another output's backlight.
        readonly property string backend: isAppleDisplay ? "apple" : internal ? "backlight" : busNum
        property string probedBackend
        property int maximum: 0
        readonly property bool supported: maximum > 0 && backend === probedBackend
        readonly property bool showSlider: supported && !!output && !output.disabled && !hdr

        readonly property Process initProc: Process {
            stdout: StdioCollector { id: result }
            onExited: (code, status) => {
                if (monitor.backend !== monitor.probedBackend) {
                    monitor.initBrightness();
                    return;
                }
                if (code !== 0 || status !== 0)
                    return;
                const text = result.text.trim();
                let current, max;
                if (monitor.isAppleDisplay) {
                    current = Number(text);
                    max = 101;
                } else if (monitor.internal) {
                    const fields = text.split(",");
                    if (fields[1] !== "backlight")
                        return;
                    current = Number(fields[2]);
                    max = Number(fields[4]);
                } else {
                    const values = text.match(/^VCP\s+10\s+C\s+(\d+)\s+(\d+)$/m);
                    if (!values)
                        return;
                    current = Number(values[1]);
                    max = Number(values[2]);
                }
                if (text && Number.isFinite(current) && Number.isFinite(max) && max > 0 && current >= 0 && current <= max) {
                    monitor.brightness = current / max;
                    monitor.maximum = max;
                }
            }
        }

        readonly property Timer timer: Timer {
            interval: 500
            onTriggered: {
                if (!isNaN(monitor.queuedBrightness)) {
                    monitor.setBrightness(monitor.queuedBrightness);
                    monitor.queuedBrightness = NaN;
                }
            }
        }

        function setBrightness(value: real): void {
            if (!supported || !isFinite(value))
                return;
            value = Math.max(0, Math.min(1, value));
            const rounded = Math.round(value * maximum);

            if (isDdc && !internal && timer.running) {
                queuedBrightness = value;
                return;
            }

            if (Math.round(brightness * maximum) === rounded)
                return;
            brightness = value;

            if (isAppleDisplay)
                Quickshell.execDetached(["asdbctl", "set", String(rounded)]);
            else if (internal)
                Quickshell.execDetached(["brightnessctl", "-c", "backlight", "set", String(rounded)]);
            else {
                Quickshell.execDetached(["ddcutil", "-b", busNum, "setvcp", "10", String(rounded)]);
                timer.restart();
            }
        }

        function initBrightness(): void {
            maximum = 0;
            timer.stop();
            queuedBrightness = NaN;
            if (initProc.running || !backend)
                return;
            probedBackend = backend;
            if (isAppleDisplay)
                initProc.command = ["asdbctl", "get"];
            else if (internal)
                initProc.command = ["brightnessctl", "-c", "backlight", "-m", "info"];
            else
                initProc.command = ["ddcutil", "-b", busNum, "getvcp", "10", "--brief"];
            initProc.running = true;
        }

        onBackendChanged: Qt.callLater(initBrightness)
        Component.onCompleted: Qt.callLater(initBrightness)
    }
}
