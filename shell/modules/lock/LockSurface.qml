pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell.Wayland
import Hyprstack.Config
import Hyprstack.Services
import qs.components
import qs.components.images
import qs.services

WlSessionLockSurface {
    id: root

    required property WlSessionLock lock
    required property Pam pam

    readonly property alias unlocking: unlockAnim.running
    readonly property real availableWidth: Math.max(0, (screen?.width ?? 0) - lockContent.Tokens.padding.large * 2)
    readonly property real availableHeight: Math.max(0, (screen?.height ?? 0) - lockContent.Tokens.padding.large * 2)
    readonly property real padding: lockContent.Tokens.padding.extraLargeIncreased
    readonly property real preferredHeight: Math.min(availableHeight, (screen?.height ?? 0) * lockContent.Tokens.sizes.lock.heightMult)
    readonly property real dashboardWidth: Math.min(availableWidth, preferredHeight * lockContent.Tokens.sizes.lock.ratio)
    readonly property real dashboardHeight: Math.min(availableHeight, Math.max(preferredHeight, content.implicitHeight + padding))

    contentItem.Config.screen: screen.name
    contentItem.Tokens.screen: screen.name

    // The lock is opaque from its first frame so a half-finished intro (or a
    // recreated surface after waking up) never reveals the desktop. It only
    // becomes transparent again while unlocking.
    property bool revealingDesktop: false
    color: revealingDesktop ? "transparent" : Colours.palette.m3surface

    Connections {
        function onUnlock(): void {
            if (SessionManager.preparingForSleep && GlobalConfig.general.idle.lockBeforeSleep)
                return;
            root.revealingDesktop = true;
            unlockAnim.start();
        }

        target: root.lock
    }

    SequentialAnimation {
        id: unlockAnim

        ParallelAnimation {
            Anim {
                target: lockContent
                property: "dashboardProgress"
                to: 0
                bounded: true
            }
            Anim {
                target: lockBg
                property: "radius"
                to: lockContent.radius
            }
            Anim {
                target: content
                property: "scale"
                to: 0
            }
            Anim {
                target: content
                property: "opacity"
                to: 0
                type: Anim.StandardSmall
            }
            Anim {
                target: lockIcon
                property: "opacity"
                to: 1
                type: Anim.StandardLarge
            }
            Anim {
                target: background
                property: "opacity"
                to: 0
                type: Anim.StandardLarge
            }
            SequentialAnimation {
                PauseAnimation {
                    duration: Tokens.anim.durations.small
                }
                Anim {
                    type: Anim.Standard
                    target: lockContent
                    property: "opacity"
                    to: 0
                }
            }
        }
        PropertyAction {
            target: root.lock
            property: "locked"
            value: false
        }
    }

    // Jumps the intro to its end. Used when the lock is already active (a
    // recreated surface or a shell restored while locked) and when the system
    // wakes up mid-animation, so the desktop never shows through.
    function finishIntro(): void {
        initAnim.stop();
        background.opacity = 1;
        lockContent.opacity = 1;
        lockContent.scale = 1;
        lockContent.rotation = 360;
        lockContent.dashboardProgress = 1;
        lockIcon.rotation = 360;
        lockIcon.opacity = 0;
        content.opacity = 1;
        content.scale = 1;
        lockBg.radius = lockContent.Tokens.rounding.extraLarge * 1.5;
    }

    Component.onCompleted: {
        // Restored surfaces and the sleep lock skip the intro: there is no
        // time for it before suspend and it would resume on wake. Avoid
        // starting a screen capture on a locked or suspending output.
        const immediate = lock.secure || SessionManager.preparingForSleep;
        backdrop.sourceComponent = immediate || contentItem.Config.lock.useWallpaper ? wallpaperBackground : screencopyBackground;
        if (immediate)
            finishIntro();
        else
            initAnim.start();
    }

    Connections {
        function onAboutToSleep(): void {
            // A pending PropertyAction must not unlock the session on wake.
            if (unlockAnim.running && GlobalConfig.general.idle.lockBeforeSleep) {
                unlockAnim.stop();
                root.revealingDesktop = false;
                root.finishIntro();
            }
            // The compositor can confirm the lock while this intro is still
            // playing; suspending then would freeze it and reveal the
            // desktop backdrop on wake.
            if (initAnim.running)
                root.finishIntro();
        }

        function onResumed(): void {
            if (initAnim.running)
                root.finishIntro();
        }

        target: SessionManager
    }

    ParallelAnimation {
        id: initAnim

        Anim {
            target: background
            property: "opacity"
            to: 1
            type: Anim.StandardLarge
        }
        SequentialAnimation {
            ParallelAnimation {
                Anim {
                    target: lockContent
                    property: "scale"
                    to: 1
                    type: Anim.FastSpatial
                }
                Anim {
                    target: lockContent
                    property: "rotation"
                    to: 360
                    duration: Tokens.anim.durations.expressiveFastSpatial
                    easing: Tokens.anim.standardAccel
                }
            }
            ParallelAnimation {
                Anim {
                    target: lockIcon
                    property: "rotation"
                    to: 360
                    easing: Tokens.anim.standardDecel
                }
                Anim {
                    type: Anim.DefaultEffects
                    target: lockIcon
                    property: "opacity"
                    to: 0
                }
                Anim {
                    type: Anim.DefaultEffects
                    target: content
                    property: "opacity"
                    to: 1
                }
                Anim {
                    target: content
                    property: "scale"
                    to: 1
                }
                Anim {
                    target: lockBg
                    property: "radius"
                    to: lockContent.Tokens.rounding.extraLarge * 1.5
                }
                Anim {
                    target: lockContent
                    property: "dashboardProgress"
                    to: 1
                    bounded: true
                }
            }
        }
    }

    Item {
        id: background

        anchors.fill: parent
        opacity: 0

        layer.enabled: true
        layer.effect: MultiEffect {
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1
            blurMax: 64
            blurMultiplier: 1
        }

        Loader {
            id: backdrop
            anchors.fill: parent
        }
    }

    Component {
        id: screencopyBackground

        ScreencopyView {
            captureSource: root.screen
        }
    }

    Component {
        id: wallpaperBackground

        CachingImage {
            path: Wallpapers.current
        }
    }

    Item {
        id: lockContent
        objectName: "lockDashboard"

        property real dashboardProgress: 0
        readonly property real size: Math.min(root.availableWidth, root.availableHeight, lockIcon.implicitHeight + Tokens.padding.large * 4)
        readonly property int radius: size / 4 * Tokens.rounding.scale

        anchors.centerIn: parent
        implicitWidth: size + (root.dashboardWidth - size) * dashboardProgress
        implicitHeight: size + (root.dashboardHeight - size) * dashboardProgress

        visible: Config.lock.enabled
        rotation: 180
        scale: 0

        StyledRect {
            id: lockBg

            anchors.fill: parent
            color: Colours.palette.m3surface
            radius: parent.radius
            opacity: Colours.transparency.enabled ? Colours.transparency.base : 1

            layer.enabled: Effects.uiShadowsEnabled
            layer.effect: MultiEffect {
                shadowEnabled: Effects.uiShadowsEnabled
                blurMax: Math.max(1, Math.round(Effects.shadowSize * Tokens.scale))
                shadowColor: Qt.alpha(Colours.palette.m3shadow, Effects.shadowOpacity)
            }
        }

        MaterialIcon {
            id: lockIcon

            anchors.centerIn: parent
            text: "lock"
            fontStyle: Tokens.font.icon.builders.extraLarge.scale(4).weight(Font.Bold).build()
            rotation: 180
        }

        Content {
            id: content

            anchors.centerIn: parent
            width: Math.max(0, root.dashboardWidth - root.padding)
            height: Math.max(0, root.dashboardHeight - root.padding)
            preferredHeight: Math.max(0, root.preferredHeight - root.padding)

            lock: root
            opacity: 0
            scale: 0
        }
    }
}
