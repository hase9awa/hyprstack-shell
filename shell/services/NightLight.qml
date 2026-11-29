pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Hyprstack.Config

// Blue-light filter driven by hyprsunset. The compositor has no built-in
// support, so the daemon is started on demand and controlled over its IPC;
// when the binary is missing the settings page only shows a hint.
Singleton {
    id: root

    // Whether hyprsunset is on PATH. Probed once at startup.
    property bool available: false
    property bool probed: false

    readonly property bool enabled: GlobalConfig.display.nightLightEnabled
    readonly property int temperature: GlobalConfig.display.nightLightTemperature
    readonly property int defaultTemperature: 4500

    readonly property bool scheduleEnabled: GlobalConfig.display.nightLightScheduleEnabled
    readonly property string startTime: GlobalConfig.display.nightLightStartTime
    readonly property string endTime: GlobalConfig.display.nightLightEndTime
    property bool inSchedule: false

    // The user's switch remains a manual override; the schedule is additive,
    // and an interval that crosses midnight (22:00-07:00) is supported.
    readonly property bool active: enabled || (scheduleEnabled && inSchedule)

    function normalizeTime(value: var): string {
        const match = /^\s*([01]?\d|2[0-3]):([0-5]\d)\s*$/.exec(String(value ?? ""));
        if (!match)
            return "";
        return (Number(match[1]) < 10 ? "0" : "") + Number(match[1]) + ":" + match[2];
    }

    function minutesOf(value: var): int {
        const normal = normalizeTime(value);
        if (!normal)
            return -1;
        const parts = normal.split(":");
        return Number(parts[0]) * 60 + Number(parts[1]);
    }

    function setStartTime(value: var): void {
        const normal = normalizeTime(value);
        if (normal)
            GlobalConfig.display.nightLightStartTime = normal;
    }

    function setEndTime(value: var): void {
        const normal = normalizeTime(value);
        if (normal)
            GlobalConfig.display.nightLightEndTime = normal;
    }

    function resetTemperature(): void {
        GlobalConfig.display.nightLightTemperature = defaultTemperature;
    }

    // Exposed for the integration test: the boundary rules do not depend on
    // the clock at the moment the test happens to run.
    function scheduledAt(date: var): bool {
        const start = minutesOf(startTime);
        const end = minutesOf(endTime);
        if (start < 0 || end < 0)
            return false;
        const d = date instanceof Date ? date : new Date(date);
        if (isNaN(d.getTime()))
            return false;
        const now = d.getHours() * 60 + d.getMinutes();
        if (start === end)
            return true;
        return start < end
            ? now >= start && now < end
            : now >= start || now < end;
    }

    function updateSchedule(): void {
        const scheduled = root.scheduledAt(new Date());
        if (root.inSchedule !== scheduled)
            root.inSchedule = scheduled;
    }

    function probe(): void {
        if (!probeProcess.running)
            probeProcess.running = true;
    }

    // Pushes the current config state to hyprsunset. Safe to call often:
    // commands are queued only while a run is in flight.
    function sync(): void {
        if (!available)
            return;
        if (active) {
            if (!daemon.running) {
                pendingSync = true;
                daemon.running = true;
                return;
            }
            sendTemperature();
        } else if (daemon.running && !reset.running) {
            reset.running = true;
        }
    }

    property bool pendingSync: false

    function sendTemperature(): void {
        if (temperatureProcess.running)
            return;
        temperatureProcess.command = ["hyprctl", "hyprsunset", "temperature", String(temperature)];
        temperatureProcess.running = true;
    }

    Component.onCompleted: {
        root.updateSchedule();
        root.probe();
    }

    // Bindings onto the config node re-run these handlers when settings are
    // written from the page; the timer covers crossing a boundary while idle.
    onActiveChanged: sync()
    onTemperatureChanged: {
        if (active)
            sync();
    }
    onScheduleEnabledChanged: root.updateSchedule()
    onStartTimeChanged: root.updateSchedule()
    onEndTimeChanged: root.updateSchedule()

    Timer {
        interval: 30000
        running: true
        repeat: true
        onTriggered: root.updateSchedule()
    }

    Process {
        id: probeProcess

        command: ["sh", "-c", "command -v hyprsunset >/dev/null 2>&1"]
        onExited: exitCode => {
            root.available = exitCode === 0;
            root.probed = true;
            if (root.available)
                root.sync();
        }
    }

    Process {
        id: daemon

        command: ["hyprsunset"]
        onExited: root.pendingSync = false
        onStarted: if (root.pendingSync) {
            root.pendingSync = false;
            Qt.callLater(root.sendTemperature);
        }
    }

    Process {
        id: temperatureProcess

        onExited: root.pendingSync = false
    }

    Process {
        id: reset

        command: ["hyprctl", "hyprsunset", "identity"]
    }
}
