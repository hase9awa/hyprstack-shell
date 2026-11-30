pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Hyprstack.Config

Singleton {
    id: root

    property var outputs: []
    property var manualOutputs: null

    function refresh(): void {
        if (!query.running)
            query.running = true;
        if (Hypr.usingLua && !manualQuery.running)
            manualQuery.running = true;
    }

    function output(name: string): var {
        return outputs.find(o => o.name === name) ?? null;
    }

    function canConfigure(name: string): bool {
        return output(name) !== null && (!Hypr.usingLua || (manualOutputs !== null && !manualOutputs.includes(name)));
    }

    function parseMode(mode: string): var {
        // Accepts both availableModes entries ("1920x1080@60.00Hz") and stored modes ("1920x1080@60").
        const m = /^(\d+)x(\d+)@([\d.]+)(?:Hz)?$/.exec(mode);
        return m ? {
            width: +m[1],
            height: +m[2],
            rate: +m[3]
        } : null;
    }

    // Scales Hyprland accepts without substituting its own suggestion.
    // It validates pixelSize / scale against whole logical pixels and
    // searches for replacements on a 1/120 grid (see CMonitor::applyMonitorRule),
    // so only k/120 values that divide both dimensions qualify.
    // k = 120 (scale 1) always qualifies, so the list is never empty.
    function cleanScalesFor(width: int, height: int): list<var> {
        const scales = [];
        for (let k = 60; k <= 360; k++) {
            if ((width * 120) % k === 0 && (height * 120) % k === 0)
                scales.push(k / 120);
        }
        return scales;
    }

    function snapScale(scale: real, mode: string): real {
        const p = parseMode(mode);
        if (!p)
            return scale;
        const clean = cleanScalesFor(p.width, p.height);
        if (clean.length === 0)
            return scale;
        return clean.reduce((best, s) => Math.abs(s - scale) < Math.abs(best - scale) ? s : best, clean[0]);
    }

    function canonicalMode(o: var): string {
        for (const mode of o.availableModes ?? []) {
            const p = parseMode(mode);
            if (p && p.width === o.width && p.height === o.height && Math.abs(p.rate - o.refreshRate) < 0.02)
                return `${p.width}x${p.height}@${p.rate}`;
        }
        return `${o.width}x${o.height}@${Number((o.refreshRate ?? 60).toFixed(2))}`;
    }

    function recordFromRuntime(o: var): var {
        return {
            mode: o.width > 0 ? canonicalMode(o) : "preferred",
            x: o.width > 0 ? o.x : null,
            y: o.width > 0 ? o.y : null,
            autoPosition: false,
            scale: o.scale || 1,
            transform: o.transform ?? 0,
            hdr: String(o.colorManagementPreset ?? "").startsWith("hdr"),
            // hyprctl only reports whether adaptive sync is *active*, never the
            // configured policy, so the stored value is carried over untouched.
            vrr: displayFor(o.name).vrr,
            disabled: o.disabled === true
        };
    }

    function displayFor(name: string): var {
        return GlobalConfig.forScreen(name).display;
    }

    // Live state wins while an output is enabled; the stored record in
    // monitors/<name>/shell.json remembers the settings of disabled outputs.
    function recordFor(name: string): var {
        const o = output(name);
        const cfg = displayFor(name);
        if (o && !o.disabled) {
            const live = recordFromRuntime(o);
            live.vrr = cfg.vrr;
            return live;
        }
        if (cfg?.managed)
            return {
                mode: cfg.mode || (o && o.width > 0 ? canonicalMode(o) : "preferred"),
                x: cfg.autoPosition ? (o?.x ?? null) : cfg.x,
                y: cfg.autoPosition ? (o?.y ?? null) : cfg.y,
                autoPosition: cfg.autoPosition,
                scale: cfg.scale > 0 ? cfg.scale : (o?.scale || 1),
                transform: cfg.transform,
                hdr: cfg.hdr,
                vrr: cfg.vrr,
                disabled: cfg.disabled
            };
        return o ? recordFromRuntime(o) : null;
    }

    function logicalRect(name: string, r: var): var {
        const p = parseMode(r.mode);
        if (!p || r.autoPosition === true || r.x === null || r.x === undefined)
            return null;
        const scale = r.scale > 0 ? r.scale : 1;
        const swapped = (r.transform ?? 0) % 2 === 1;
        return {
            name: name,
            x: r.x,
            y: r.y,
            w: (swapped ? p.height : p.width) / scale,
            h: (swapped ? p.width : p.height) / scale
        };
    }

    function intersects(a: var, b: var): bool {
        return a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y;
    }

    // Hyprland flags intersecting logical monitor boxes as a broken layout.
    // Push neighbours out of the way before the changed monitor grows into
    // them, so the compositor never sees an overlap. With `pin`, every
    // neighbour is also given an explicit rule at its current position:
    // auto-positioned outputs get re-arranged by the compositor on every
    // rule change, which reads as "snapping somewhere on its own".
    function resolveOverlaps(changedName: string, record: var, pin: bool): bool {
        const changed = logicalRect(changedName, record);
        if (!changed)
            return true;
        const others = outputs.filter(o => o.name !== changedName && !o.disabled && o.width > 0).map(o => logicalRect(o.name, recordFromRuntime(o))).filter(r => r !== null).sort((a, b) => a.x - b.x || a.y - b.y);
        const fixed = others.filter(r => !canConfigure(r.name));
        if (fixed.some(r => intersects(r, changed)))
            return false;
        const placed = [changed, ...fixed];
        const movable = others.filter(r => canConfigure(r.name));
        for (const rect of movable) {
            for (let guard = 0; guard < 10; guard++) {
                const hit = placed.find(p => intersects(rect, p));
                if (!hit)
                    break;
                const dx = hit.x + hit.w - rect.x;
                const dy = hit.y + hit.h - rect.y;
                if (dx <= dy)
                    rect.x = Math.round(hit.x + hit.w);
                else
                    rect.y = Math.round(hit.y + hit.h);
            }
            if (placed.some(r => intersects(r, rect)))
                return false;
            placed.push(rect);
        }
        for (const rect of movable) {
            const current = output(rect.name);
            if (current && (pin || rect.x !== current.x || rect.y !== current.y)) {
                const r = Object.assign(recordFromRuntime(current), {
                    x: rect.x,
                    y: rect.y,
                    autoPosition: false
                });
                writeRecord(rect.name, r);
                applyRuntime(rect.name, r);
            }
        }
        return true;
    }

    function apply(name: string, change: var): void {
        if (!canConfigure(name) || (change.disabled === true && outputs.filter(o => !o.disabled).length < 2))
            return;
        const base = recordFor(name) ?? {
            mode: "preferred",
            x: null,
            y: null,
            autoPosition: true,
            scale: 1,
            transform: 0,
            hdr: false,
            vrr: -1,
            disabled: false
        };
        const record = Object.assign({}, base, change);
        // Never hand Hyprland a scale it would reject and approximate.
        if (!record.disabled && record.scale > 0)
            record.scale = snapScale(record.scale, record.mode);
        if (!record.disabled && ["mode", "scale", "transform", "disabled", "x", "y"].some(k => k in change)
                && !resolveOverlaps(name, record, "x" in change || "y" in change))
            return;
        writeRecord(name, record);
        applyRuntime(name, record);
        refreshTimer.restart();
    }

    function writeRecord(name: string, r: var): void {
        const autoPos = r.autoPosition === true || r.x === null || r.x === undefined;
        const cfg = displayFor(name);
        cfg.managed = true;
        cfg.disabled = r.disabled === true;
        cfg.mode = typeof r.mode === "string" && r.mode !== "preferred" ? r.mode : "";
        cfg.autoPosition = autoPos;
        cfg.x = autoPos ? 0 : Math.round(r.x);
        cfg.y = autoPos ? 0 : Math.round(r.y);
        cfg.scale = r.scale > 0 ? r.scale : 0;
        cfg.transform = r.transform ?? 0;
        cfg.hdr = r.hdr === true;
        // -1 keeps the rule silent about adaptive sync, so the compositor
        // default (misc:vrr) stays in charge until the user picks a policy.
        cfg.vrr = typeof r.vrr === "number" ? Math.round(r.vrr) : -1;
    }

    // Hand every enabled output back to the compositor's auto-arranger:
    // the escape hatch from scattered or unreachable manual layouts.
    readonly property bool canAutoArrange: outputs.some(o => !o.disabled && o.width > 0)
        && outputs.every(o => o.disabled || o.width <= 0 || canConfigure(o.name))

    function autoArrange(): void {
        if (!canAutoArrange)
            return;
        for (const o of outputs) {
            if (o.disabled || o.width <= 0)
                continue;
            const r = Object.assign(recordFromRuntime(o), {
                autoPosition: true,
                x: null,
                y: null
            });
            writeRecord(o.name, r);
            applyRuntime(o.name, r);
        }
        refreshTimer.restart();
    }

    function primaryName(): string {
        return GlobalConfig.display.primaryMonitor;
    }

    function setPrimary(name: string): void {
        GlobalConfig.display.primaryMonitor = name;
        if (Hypr.usingLua)
            Hypr.extras.message(`eval hl.config({ cursor = { default_monitor = ${JSON.stringify(name)} } })`);
        else
            Hypr.extras.message(`keyword cursor:default_monitor ${name}`);
    }

    function applyRuntime(name: string, r: var): void {
        if (Hypr.usingLua) {
            Hypr.extras.message(`eval hyprstack_displays.apply(${luaTable(name, r)})`);
        } else if (r.disabled) {
            Hypr.extras.message(`keyword monitor ${name},disable`);
        } else {
            Hypr.extras.message(`keyword monitor ${name},${r.mode},${position(r)},${r.scale},transform,${r.transform ?? 0},bitdepth,${r.hdr ? 10 : 8},cm,${r.hdr ? "hdr" : "auto"}${vrrArg(r)}`);
        }
    }

    // Only an explicit policy is spelled out; -1 leaves misc:vrr alone.
    function vrrArg(r: var): string {
        return typeof r.vrr === "number" && r.vrr >= 0 ? `,vrr,${Math.round(r.vrr)}` : "";
    }

    function position(r: var): string {
        return r.autoPosition === true || r.x === null || r.x === undefined ? "auto" : `${Math.round(r.x)}x${Math.round(r.y)}`;
    }

    function luaTable(name: string, r: var): string {
        if (r.disabled)
            return `{ output = ${JSON.stringify(name)}, disabled = true }`;
        // An output disabled earlier stays off unless the rule says otherwise.
        const vrr = typeof r.vrr === "number" ? Math.round(r.vrr) : -1;
        return `{ output = ${JSON.stringify(name)}, mode = ${JSON.stringify(r.mode)}, position = ${JSON.stringify(position(r))}, scale = ${r.scale}, transform = ${r.transform ?? 0}, bitdepth = ${r.hdr ? 10 : 8}, cm = ${JSON.stringify(r.hdr ? "hdr" : "auto")}, vrr = ${vrr}, disabled = false }`;
    }

    Timer {
        id: refreshTimer

        interval: 150
        onTriggered: root.refresh()
    }

    Process {
        id: manualQuery

        command: ["hyprctl", "repl", "return hyprstack_displays and hyprstack_displays.manual_outputs()"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const names = JSON.parse(text);
                    root.manualOutputs = Array.isArray(names) ? names : null;
                } catch (error) {
                    root.manualOutputs = null;
                }
            }
        }
    }

    Process {
        id: query

        command: ["hyprctl", "-j", "monitors", "all"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.outputs = JSON.parse(text);
                } catch (error) {
                    console.warn(`Unable to parse monitor list: ${error}`);
                }
            }
        }
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            if (event.name.startsWith("monitor"))
                root.refresh();
        }

        target: Hyprland
    }

    Connections {
        function onUsingLuaChanged(): void {
            root.refresh();
        }

        function onConfigReloaded(): void {
            root.manualOutputs = null;
            refreshTimer.restart();
        }

        target: Hypr
    }

    Component.onCompleted: refresh()
}
