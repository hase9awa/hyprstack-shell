import QtQuick
import Quickshell.Io
import Hyprstack.Config
import qs.utils

Item {
    id: root

    required property string section
    readonly property var stored: GlobalConfig.preferences[section]
    readonly property bool legacy: stored === undefined && GlobalConfig.schemaVersion === 0
    property string content
    property bool completed: false
    signal loaded

    function text(): string {
        return content;
    }

    function setText(value: string): void {
        const preferences = Object.assign({}, GlobalConfig.preferences);
        preferences[section] = JSON.parse(value);
        GlobalConfig.preferences = preferences;
    }

    function publish(value: string): void {
        if (value !== content) {
            content = value;
            loaded();
        }
    }

    function loadProfile(): void {
        if (completed && !legacy)
            publish(JSON.stringify(stored ?? {}));
    }

    onStoredChanged: loadProfile()
    onLegacyChanged: loadProfile()
    Component.onCompleted: {
        completed = true;
        loadProfile();
    }

    FileView {
        path: root.legacy ? `${Paths.config}/${root.section}.json` : ""
        printErrors: false
        watchChanges: root.legacy
        onFileChanged: reload()
        onLoaded: if (root.legacy) root.publish(text())
        onLoadFailed: if (root.legacy) root.publish("{}")
    }
}
