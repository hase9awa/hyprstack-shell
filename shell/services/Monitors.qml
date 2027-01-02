pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Hyprstack.Config

Singleton {
    id: root

    property var outputs: []
    property var manualRules: null

    property bool refreshing: false
    property bool readingRules: false

    function refresh(): void {
        if (!refreshing) {
            refreshing = true;
            Hypr.extras.request("j/monitors all", text => {
                root.refreshing = false;
                try {
                    const outputs = JSON.parse(text);
                    if (Array.isArray(outputs))
                        root.outputs = outputs;
                } catch (error) {
                    console.warn(`Unable to parse monitor list: ${error}`);
                }
            });
        }
        if (Hypr.usingLua && !readingRules) {
            readingRules = true;
            Hypr.extras.request("/repl return hyprstack_displays and hyprstack_displays.manual_info()", text => {
                root.readingRules = false;
                try {
                    const rules = JSON.parse(text);
                    root.manualRules = Array.isArray(rules) ? rules : null;
                } catch (error) {
                    root.manualRules = null;
                }
            });
        }
    }

    function output(name: string): var {
        return outputs.find(o => o.name === name) ?? null;
    }

    function canConfigure(name: string): bool {
        return output(name) !== null && (!Hypr.usingLua || manualRules !== null);
    }

    function manualRule(name: string): var {
        return manualRules?.find(rule => rule.name === name) ?? null;
    }

    function vrrPolicy(name: string): int {
        const cfg = displayFor(name);
        const manual = manualRule(name);
        return manual && !cfg.overrides.includes("vrr") ? (manual.vrr ?? -1) : cfg.vrr;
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
            vrr: vrrPolicy(o.name),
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
        if (o && !o.disabled)
            return recordFromRuntime(o);
        if (cfg?.managed)
            return {
                mode: cfg.mode || (o && o.width > 0 ? canonicalMode(o) : "preferred"),
                x: cfg.autoPosition ? (o?.x ?? null) : cfg.x,
                y: cfg.autoPosition ? (o?.y ?? null) : cfg.y,
                autoPosition: cfg.autoPosition,
                scale: cfg.scale > 0 ? cfg.scale : (o?.scale || 1),
                transform: cfg.transform,
                hdr: cfg.hdr,
                vrr: vrrPolicy(name),
                disabled: cfg.disabled
            };
        return o ? recordFromRuntime(o) : null;
    }

    function recordForEdit(name: string): var {
        const record = recordFor(name);
        const cfg = displayFor(name);
        for (const field of cfg.overrides) {
            if (field === "position")
                Object.assign(record, { x: cfg.x, y: cfg.y, autoPosition: cfg.autoPosition });
            else if (field in record)
                record[field] = field === "mode" ? cfg.mode || "preferred" : cfg[field];
        }
        return record;
    }

    function hasManualPosition(name: string): bool {
        const cfg = displayFor(name);
        if (cfg.overrides.includes("position"))
            return !cfg.autoPosition;
        return manualRule(name)?.autoPosition === false;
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
            if (current && ((pin && !hasManualPosition(rect.name)) || rect.x !== current.x || rect.y !== current.y)) {
                const r = Object.assign(recordForEdit(rect.name), {
                    x: rect.x,
                    y: rect.y,
                    autoPosition: false
                });
                saveAndApply(rect.name, r, ["position"]);
            }
        }
        return true;
    }

    function apply(name: string, change: var): void {
        if (!canConfigure(name) || (change.disabled === true && outputs.filter(o => !o.disabled).length < 2))
            return;
        const record = Object.assign(recordForEdit(name), change);
        const fields = Object.keys(change).map(key => ["x", "y", "autoPosition"].includes(key) ? "position" : key);
        // Never hand Hyprland a scale it would reject and approximate.
        if (!record.disabled && record.scale > 0 && (fields.includes("mode") || fields.includes("scale"))) {
            const scale = snapScale(record.scale, record.mode);
            if (scale !== record.scale) {
                record.scale = scale;
                fields.push("scale");
            }
        }
        if (!record.disabled && ["mode", "scale", "transform", "disabled", "x", "y"].some(k => k in change)
                && !resolveOverlaps(name, record, "x" in change || "y" in change))
            return;
        saveAndApply(name, record, fields);
        refreshTimer.restart();
    }

    function saveAndApply(name: string, r: var, fields: list<string>): void {
        const autoPos = r.autoPosition === true || r.x === null || r.x === undefined;
        const screenConfig = GlobalConfig.forScreen(name);
        const cfg = screenConfig.display;
        const overrides = [...new Set([...cfg.overrides, ...fields])];
        const mode = typeof r.mode === "string" && r.mode !== "preferred" ? r.mode : "";
        const reload = fields.includes("mode") && manualRule(name)?.modeline === true
            && (cfg.mode !== mode || !cfg.overrides.includes("mode"));
        if (reload) {
            // Hyprland retains the old DRM timing during a live rule update.
            // A config reload starts from fresh rules once this edit is saved.
            const afterSave = () => {
                screenConfig.saved.disconnect(afterSave);
                Qt.callLater(root.reloadMonitorRules);
            };
            screenConfig.saved.connect(afterSave);
        }
        cfg.managed = true;
        cfg.overrides = overrides;
        cfg.description = output(name)?.description ?? "";
        cfg.disabled = r.disabled === true;
        cfg.mode = mode;
        cfg.autoPosition = autoPos;
        cfg.x = autoPos ? 0 : Math.round(r.x);
        cfg.y = autoPos ? 0 : Math.round(r.y);
        cfg.scale = r.scale > 0 ? r.scale : 0;
        cfg.transform = r.transform ?? 0;
        cfg.hdr = r.hdr === true;
        cfg.vrr = typeof r.vrr === "number" ? Math.round(r.vrr) : -1;
        if (!reload)
            applyRuntime(name, r, overrides);
    }

    function reloadMonitorRules(): void {
        Hypr.extras.message("reload");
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
            const r = Object.assign(recordForEdit(o.name), {
                autoPosition: true,
                x: null,
                y: null
            });
            saveAndApply(o.name, r, ["position"]);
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

    function applyRuntime(name: string, r: var, fields: list<string>): void {
        if (Hypr.usingLua) {
            const keys = fields.map(key => JSON.stringify(key)).join(", ");
            Hypr.extras.message(`eval hyprstack_displays.apply(${luaTable(name, r, fields)}, { ${keys} })`);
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

    function luaTable(name: string, r: var, fields: list<string>): string {
        const vrr = typeof r.vrr === "number" ? Math.round(r.vrr) : -1;
        // supports_hdr is a Lua-only monitor field in Hyprland 0.57: -1 turns
        // HDR off for this output so render:cm_auto_hdr cannot switch it on
        // for fullscreen apps; 0 restores automatic detection.
        const supportsHdr = fields.includes("hdr") ? `, supports_hdr = ${r.hdr ? 0 : -1}` : "";
        return `{ output = ${JSON.stringify(name)}, mode = ${JSON.stringify(r.mode)}, position = ${JSON.stringify(position(r))}, scale = ${r.scale}, transform = ${r.transform ?? 0}, bitdepth = ${r.hdr ? 10 : 8}, cm = ${JSON.stringify(r.hdr ? "hdr" : "auto")}${supportsHdr}, vrr = ${vrr}, disabled = ${r.disabled === true} }`;
    }

    Timer {
        id: refreshTimer

        interval: 150
        onTriggered: root.refresh()
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            if (event.name.startsWith("monitor"))
                root.refresh();
            else if (event.name === "fullscreen")
                refreshTimer.restart();
        }

        target: Hyprland
    }

    Connections {
        function onUsingLuaChanged(): void {
            root.refresh();
        }

        function onConfigReloaded(): void {
            root.manualRules = null;
            refreshTimer.restart();
        }

        target: Hypr
    }

    Component.onCompleted: refresh()
}
