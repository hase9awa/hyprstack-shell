pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Hyprstack.Config
import qs.components
import qs.services

Item {
    id: root
    property real flowOpacity: 1
    property bool flowClipped: false
    readonly property real visualOffsetScale: flowClipped ? 0 : offsetScale

    required property ShellScreen screen
    required property ScreenState screenState
    required property bool sidebarOrSessionVisible

    property bool hovered
    readonly property bool onLeft: Config.osd.side === OsdSide.Left
    readonly property bool shouldBeActive: screenState.osd && Config.osd.enabled && !(screenState.utilities && Config.utilities.enabled)
    property real offsetScale: shouldBeActive ? 0 : 1
    property real sidebarOffset: sidebarOrSessionVisible ? 12 : 0

    function show(): void {
        screenState.osd = true;
        timer.restart();
    }

    onHoveredChanged: if (!hovered && shouldBeActive) timer.restart()

    visible: offsetScale < 1
    // Keep side changes free of competing anchors and slide the original
    // wrapper only when the liquid mask does not own the reveal.
    x: root.onLeft
        ? (-root.implicitWidth - 5) * root.visualOffsetScale
        : (parent?.width ?? 0) - root.width + (root.implicitWidth + 5 + root.sidebarOffset) * root.visualOffsetScale
    implicitWidth: content.implicitWidth
    // Keep an edge sensor even when the asynchronous content is unloaded.
    readonly property real closedHeight: Tokens.sizes.osd.sliderHeight + Tokens.sizes.osd.sliderWidth
        + Tokens.spacing.small + Tokens.padding.large * 2
    implicitHeight: Math.max(closedHeight, content.implicitHeight)
    opacity: flowClipped ? 1 : (1 - offsetScale) * flowOpacity

    Behavior on offsetScale {
        Anim { bounded: true }
    }

    Connections {
        target: Audio
        function onMutedChanged(): void { root.show(); }
        function onVolumeChanged(): void { root.show(); }
    }

    Timer {
        id: timer

        interval: root.Config.osd.hideDelay
        onTriggered: {
            if (!root.hovered)
                root.screenState.osd = false;
        }
    }

    Loader {
        id: content

        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left

        asynchronous: true
        active: root.shouldBeActive || root.visible

        sourceComponent: Content {
            onLeft: root.onLeft
            availableHeight: root.screen.height
        }
    }
}
