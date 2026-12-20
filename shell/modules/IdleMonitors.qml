pragma ComponentBehavior: Bound

import "lock"
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.UPower
import Hyprstack.Config
import Hyprstack.Services
import qs.services

Scope {
    id: root

    required property Lock lock
    readonly property bool hasPlayer: Players.list.some(p => p.isPlaying)
    readonly property bool isCharging: !UPower.onBattery
    readonly property bool enabled: {
        if (GlobalConfig.general.idle.inhibitWhenAudio && hasPlayer)
            return false;
        if (GlobalConfig.general.idle.inhibitWhenCharging && isCharging)
            return false;
        return true;
    }

    function handleIdleAction(action: var): void {
        // Older configurations can still contain the retired idle action.
        if (!action || action === "unlock")
            return;

        if (action === "lock")
            lock.lock.locked = true;
        else if (typeof action === "string")
            Hypr.dispatch(Hypr.usingLua && ["dpms off", "dpms on"].includes(action) ? `hl.dsp.dpms({ action = "${action === "dpms off" ? "disable" : "enable"}" })` : action);
        else if (!SessionManager.exec(action))
            Quickshell.execDetached(action);
    }

    Connections {
        function onAboutToSleep(): void {
            if (!GlobalConfig.general.idle.lockBeforeSleep) {
                SessionManager.releaseSleepInhibitor();
                return;
            }
            if (root.lock.lock.secure)
                sleepReleaseTimer.restart();
            else
                root.lock.lock.locked = true;
        }

        function onResumed(): void {
            // The release timer may have been frozen mid-wait by suspend;
            // don't let it close the inhibitor taken for the next sleep.
            sleepReleaseTimer.stop();
            // A PrepareForSleep that arrived too late must not leave the
            // session unlocked after waking up.
            if (GlobalConfig.general.idle.lockBeforeSleep && !root.lock.lock.locked)
                root.lock.lock.locked = true;
        }

        function onLockRequested(): void {
            root.lock.lock.locked = true;
        }

        function onUnlockRequested(): void {
            root.lock.lock.unlock();
        }

        target: SessionManager
    }

    Connections {
        function onSecureStateChanged(): void {
            // Only while a sleep is pending: a surface restored after resume
            // must not release the inhibitor taken for the next sleep.
            if (root.lock.lock.secure && SessionManager.preparingForSleep)
                sleepReleaseTimer.restart();
        }

        target: root.lock.lock
    }

    // Gives the compositor a frame to paint the lock before suspend proceeds.
    Timer {
        id: sleepReleaseTimer

        interval: 200
        onTriggered: SessionManager.releaseSleepInhibitor()
    }

    Variants {
        model: GlobalConfig.general.idle.timeouts.values

        IdleMonitor {
            required property var modelData

            enabled: {
                if (!root.enabled || !(modelData.enabled ?? true))
                    return false;
                if ((modelData.respectInhibitors ?? true) && IdleInhibitor.enabled)
                    return false;
                if (modelData.inhibitWhenAudio && root.hasPlayer)
                    return false;
                if (modelData.inhibitWhenCharging && root.isCharging)
                    return false;
                return true;
            }
            timeout: modelData.timeout
            respectInhibitors: modelData.respectInhibitors ?? true
            onIsIdleChanged: root.handleIdleAction(isIdle ? modelData.idleAction : modelData.returnAction)
        }
    }
}
