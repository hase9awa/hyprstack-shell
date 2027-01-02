import QtQuick
import Quickshell
import Hyprstack.Images
import qs.components

Image {
    id: root

    property bool hadPrevious
    property bool fadingOut
    property bool preventInit
    property int fadeOutAnim: Anim.FastEffects
    property int fadeInAnim: Anim.DefaultEffects
    property int fadeInLargeAnim: Anim.StandardLarge

    // A local file goes through the disk-backed provider, so repeated opens
    // of the settings page hit the cache instead of decoding the original.
    property string path

    // Any other source (album art URLs, icons) bypasses the provider.
    property string requestedSource

    readonly property bool usableSize: width > 0 && height > 0

    source: !usableSize ? "" : (path ? IUtils.urlForPath(path, fillMode) : requestedSource)

    function maybeStartInAnim(): void {
        if (!preventInit && !opacityInAnim.running && status === Image.Ready) {
            opacityInAnim.type = hadPrevious ? fadeInAnim : fadeInLargeAnim;
            opacityInAnim.start();
            // The animation is cosmetic. If it is throttled, for example
            // while the window is hidden, the image must still become
            // visible once it is shown.
            opacityFallback.restart();
        }
    }

    asynchronous: true
    fillMode: Image.PreserveAspectCrop

    sourceSize: {
        const dpr = (QsWindow.window as QsWindow)?.devicePixelRatio ?? 1;
        return Qt.size(width * dpr, height * dpr);
    }

    retainWhileLoading: true
    opacity: 0

    onStatusChanged: {
        maybeStartInAnim();
        if (status !== Image.Ready)
            opacityFallback.stop();
    }
    onPreventInitChanged: maybeStartInAnim()

    Anim on opacity {
        id: opacityInAnim

        running: false
        to: 1
    }

    Timer {
        id: opacityFallback

        interval: 2000
        onTriggered: if (!root.preventInit && !root.fadingOut && root.status === Image.Ready) root.opacity = 1
    }

    Behavior on source {
        SequentialAnimation {
            ScriptAction {
                script: {
                    opacityInAnim.stop();
                    opacityFallback.stop();
                }
            }
            PropertyAction {
                target: root
                property: "fadingOut"
                value: true
            }
            Anim {
                target: root
                property: "opacity"
                to: 0
                type: root.fadeOutAnim
            }
            PropertyAction {
                target: root
                property: "fadingOut"
                value: false
            }
            PropertyAction {
                target: root
                property: "hadPrevious"
                value: root.source
            }
            PropertyAction {}
            ScriptAction {
                script: root.maybeStartInAnim()
            }
        }
    }
}
