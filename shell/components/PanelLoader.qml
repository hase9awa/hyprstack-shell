pragma ComponentBehavior: Bound

import QtQuick

// Keep a prepared drawer through its closing animation and quick reopens.
// The wrapper and ScreenState own its hit area, selection and other state.
Loader {
    id: root

    required property bool available
    required property bool requested
    property bool retained: false
    property real lastWidth: 0

    asynchronous: true
    active: available && (requested || retained)
    onStatusChanged: retained = status === Loader.Ready
    onImplicitWidthChanged: if (implicitWidth > 0) lastWidth = implicitWidth

    readonly property Timer release: Timer {
        interval: 15000
        running: root.retained && !root.requested
        onTriggered: root.retained = false
    }
}
