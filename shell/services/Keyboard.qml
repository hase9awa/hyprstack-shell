pragma Singleton

import QtQuick
import Quickshell
import Hyprstack.Config
import qs.services

Singleton {
    id: root

    readonly property var cfg: GlobalConfig.keyboard
    // The compositor's own values, shown until the shell has been told better.
    readonly property var live: Hypr.options

    // Sentinels must match KeyboardConfig: "" and -1 mean "inherit".
    readonly property string layout: cfg.kbLayout !== "" ? cfg.kbLayout : String(live["input:kb_layout"] ?? "")
    readonly property string options: cfg.kbOptions !== "" ? cfg.kbOptions : String(live["input:kb_options"] ?? "")
    readonly property bool numlock: cfg.numlock !== KeyTriState.Inherit ? cfg.numlock === KeyTriState.On
        : typeof live["input:numlock_by_default"] === "boolean" ? live["input:numlock_by_default"] : false
    readonly property int repeatDelay: cfg.repeatDelay >= 0 ? cfg.repeatDelay
        : typeof live["input:repeat_delay"] === "number" ? Math.round(live["input:repeat_delay"]) : 250
    readonly property int repeatRate: cfg.repeatRate >= 0 ? cfg.repeatRate
        : typeof live["input:repeat_rate"] === "number" ? Math.round(live["input:repeat_rate"]) : 35

    // Only the settings the user has touched are sent to the compositor.
    function optionValues(): var {
        const values = {};
        if (cfg.kbLayout !== "")
            values["input:kb_layout"] = cfg.kbLayout;
        // "none" is the settings app's spelling of "no layout switcher".
        if (cfg.kbOptions !== "")
            values["input:kb_options"] = cfg.kbOptions === "none" ? "" : cfg.kbOptions;
        if (cfg.numlock !== KeyTriState.Inherit)
            values["input:numlock_by_default"] = cfg.numlock === KeyTriState.On;
        if (cfg.repeatDelay >= 0)
            values["input:repeat_delay"] = cfg.repeatDelay;
        if (cfg.repeatRate >= 0)
            values["input:repeat_rate"] = cfg.repeatRate;
        return values;
    }

    // The Lua config spells the dashed keys with underscores.
    function luaApply(values: var): string {
        const table = {};
        for (const key of Object.keys(values)) {
            const parts = key.split(":");
            let node = table;
            for (let i = 0; i < parts.length - 1; ++i) {
                if (!(parts[i] in node))
                    node[parts[i]] = {};
                node = node[parts[i]];
            }
            node[parts[parts.length - 1].replace(/-/g, "_")] = values[key];
        }
        return `eval hl.config(${root.luaTable(table)})`;
    }

    function luaTable(table: var): string {
        const fields = [];
        for (const key of Object.keys(table)) {
            const value = table[key];
            fields.push(`${key} = ${typeof value === "object" ? root.luaTable(value) : root.luaValue(value)}`);
        }
        return `{ ${fields.join(", ")} }`;
    }

    function luaValue(value): string {
        if (typeof value === "string")
            return JSON.stringify(value);
        if (typeof value === "boolean")
            return value ? "true" : "false";
        return String(value);
    }

    function keywordValue(value): string {
        if (typeof value === "boolean")
            return value ? "true" : "false";
        return String(value);
    }

    function applyInputs(): void {
        const values = root.optionValues();
        if (Object.keys(values).length === 0)
            return;

        if (Hypr.usingLua) {
            Hypr.extras.message(root.luaApply(values));
        } else {
            const options = {};
            for (const [key, value] of Object.entries(values))
                options[key] = root.keywordValue(value);
            Hypr.extras.applyOptions(options);
            return;
        }

        // An evaluated config change emits no event, so the live values the
        // settings page shows are refreshed by hand.
        refreshTimer.restart();
    }

    // Recording a combination runs the compositor in an empty submap so no
    // configured bind fires while the keys are pressed; the timer restores
    // the normal submap if the page goes away without saying so.
    readonly property string captureSubmap: "hyprstack-keyrec"
    property bool captureActive: false
    readonly property bool capturing: captureActive

    function startCapture(): void {
        if (root.captureActive)
            return;
        root.captureActive = true;
        root.dispatchSubmap(root.captureSubmap);
        captureTimer.restart();
    }

    function endCapture(): void {
        captureTimer.stop();
        if (!root.captureActive)
            return;
        root.captureActive = false;
        root.dispatchSubmap("reset");
    }

    // With a Lua config Hyprland evaluates the dispatch request as Lua, so
    // the space-separated string form is a parse error there; the same
    // dispatcher is reachable as hl.dsp.submap.
    function dispatchSubmap(name: string): void {
        Hypr.dispatch(Hypr.usingLua ? `hl.dsp.submap(${JSON.stringify(name)})` : `submap ${name}`);
    }

    // Bind changes are written to shell.json by the settings layer, so the
    // reload waits for the save to land before Hyprland reads it back.
    property bool reloadPending: false

    function requestReload(): void {
        root.reloadPending = true;
        reloadFallback.restart();
    }

    function doReload(): void {
        if (!root.reloadPending)
            return;
        root.reloadPending = false;
        reloadFallback.stop();
        Hypr.extras.message("reload");
    }

    Connections {
        target: GlobalConfig

        function onSaved(): void {
            if (root.reloadPending)
                reloadTimer.restart();
        }
    }

    // Every touched setting feeds a stamp, so moving any control re-applies.
    readonly property var inputStamp: [cfg.kbLayout, cfg.kbOptions, cfg.numlock, cfg.repeatDelay, cfg.repeatRate]

    onInputStampChanged: inputTimer.restart()

    Component.onCompleted: inputTimer.restart()

    Connections {
        target: Hypr

        function onConfigReloaded(): void {
            inputTimer.restart();
        }
        function onUsingLuaChanged(): void {
            inputTimer.restart();
        }
    }

    Timer {
        id: inputTimer

        interval: 0
        onTriggered: root.applyInputs()
    }

    Timer {
        id: refreshTimer

        interval: 250
        onTriggered: Hypr.extras.refreshOptions()
    }

    Timer {
        id: captureTimer

        interval: 15000
        onTriggered: root.endCapture()
    }

    Timer {
        id: reloadTimer

        // Long enough to fold a burst of saves into one reload, short
        // enough that a change reaches the compositor right away.
        interval: 50
        onTriggered: root.doReload()
    }

    Timer {
        id: reloadFallback

        interval: 1500
        onTriggered: root.doReload()
    }
}
