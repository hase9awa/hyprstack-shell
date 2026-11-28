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

    function probe(): void {
        if (!probeProcess.running)
            probeProcess.running = true;
    }

    // Pushes the current config state to hyprsunset. Safe to call often:
    // commands are queued only while a run is in flight.
    function sync(): void {
        if (!available)
            return;
        if (enabled) {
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

    Component.onCompleted: probe()

    // Both properties are bindings onto the config node, so writing the
    // config from the settings page re-runs these handlers.
    onEnabledChanged: sync()
    onTemperatureChanged: {
        if (enabled)
            sync();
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
