.pragma library

function keyName(value) {
    var names = {SUPER_L: "Super", SUPER_R: "Super", Alt_L: "Alt", Alt_R: "Alt", Return: "Enter", Escape: "Esc",
        Space: "Space", space: "Space", Period: ".", Comma: ",", Minus: "−", Equal: "=",
        Backslash: "\\", Page_Up: "Page Up", Page_Down: "Page Down", mouse_down: "Wheel down",
        mouse_up: "Wheel up", "mouse:272": "Left mouse button", "mouse:273": "Right mouse button",
        "mouse:274": "Middle mouse button", "mouse:275": "Back mouse button",
        "mouse:276": "Forward mouse button", XF86MonBrightnessUp: "Brightness up",
        XF86MonBrightnessDown: "Brightness down", XF86AudioRaiseVolume: "Volume up",
        XF86AudioLowerVolume: "Volume down", XF86AudioMute: "Mute audio", XF86AudioMicMute: "Mute microphone",
        XF86AudioPlay: "Play", XF86AudioPause: "Pause", XF86AudioNext: "Next track",
        XF86AudioPrev: "Previous track", XF86AudioStop: "Stop media"};
    return names[value] || value;
}

function fromHyprland(values) {
    if (!Array.isArray(values)) throw new Error("Expected a list of bindings");
    var groups = new Map();
    for (var bind of values) {
        // The shell listens on the lock keys to refresh devices; a release
        // of Caps Lock or Num Lock is state, not a shortcut.
        if (!bind.description && (bind.key === "Caps_Lock" || bind.key === "Num_Lock"))
            continue;
        // The recorder's capture submap holds a placeholder bind so the
        // submap can be entered at all; it is an implementation detail of
        // recording, not a shortcut.
        if (bind.submap === "hyprstack-keyrec")
            continue;
        var raw = bind.description || ((bind.dispatcher === "__lua" ? "Custom shortcut" : bind.dispatcher)
            + (bind.dispatcher === "__lua" || !bind.arg ? "" : " " + bind.arg));
        var split = raw.indexOf(": ");
        var category = split >= 0 ? raw.slice(0, split) : "Custom";
        var action = split >= 0 ? raw.slice(split + 2) : raw;
        var keys = [];
        // The display spelling is what the page shows; the raw one is the
        // spelling Hyprland accepts, kept for edits that write a live bind
        // back into shell.json.
        var rawKeys = [];
        for (var pair of [[64,"Super","SUPER"],[4,"Ctrl","CTRL"],[8,"Alt","ALT"],[1,"Shift","SHIFT"],
            [2,"Caps Lock","Caps_Lock"],[16,"Mod2","Mod2"],[32,"Mod3","Mod3"],[128,"Mod5","Mod5"]])
            if (bind.modmask & pair[0]) {
                keys.push(pair[1]);
                rawKeys.push(pair[2]);
            }
        var rawKey = bind.key || "code:" + bind.keycode;
        var key = keyName(rawKey);
        if (!keys.includes(key)) keys.push(key);
        if (!rawKeys.includes(rawKey)) rawKeys.push(rawKey);
        var shortcut = keys.join(" + ");
        var rawShortcut = rawKeys.join(" + ");
        // A mouse button bind carries the mouse flag while the wheel binds of
        // the same action do not, so the flag cannot split one action into
        // several rows: the row shows every combination the action has.
        var identity = category + "\n" + action + "\n" + (bind.submap || "");
        if (!groups.has(identity)) groups.set(identity, {category:category, action:action,
            shortcuts:[], rawShortcuts:[], submap:bind.submap || "", mouse:!!bind.mouse});
        var entry = groups.get(identity);
        entry.mouse = entry.mouse || !!bind.mouse;
        if (!entry.shortcuts.includes(shortcut)) entry.shortcuts.push(shortcut);
        if (!entry.rawShortcuts.includes(rawShortcut)) entry.rawShortcuts.push(rawShortcut);
    }
    var order = ["Shell","Applications","Windows","Workspaces","Capture","Clipboard","Media","Session","Custom"];
    return Array.from(groups.values()).sort((a,b) => {
        var ai = order.indexOf(a.category), bi = order.indexOf(b.category);
        return (ai < 0 ? order.length : ai) - (bi < 0 ? order.length : bi)
            || a.category.localeCompare(b.category) || a.action.localeCompare(b.action, undefined, {numeric:true});
    });
}

// A combination that ends on a mouse button or the wheel. Modifier-only
// rows keep them out: their key is the workspace number, which a mouse
// cannot stand in for.
function isMouse(value) {
    return value.includes("mouse") || value.includes("Wheel") || value.includes("wheel");
}

// The spelling the settings app shows for a stored combination: variables.lua
// writes SUPER/CTRL/ALT/SHIFT, hyprctl reports Super/Ctrl/Alt/Shift.
function formatCombo(value) {
    var mods = {SUPER: "Super", SUPER_L: "Super", SUPER_R: "Super", CTRL: "Ctrl", ALT: "Alt", SHIFT: "Shift",
        Control_L: "Ctrl", Control_R: "Ctrl", Alt_L: "Alt", Alt_R: "Alt", Shift_L: "Shift", Shift_R: "Shift"};
    return value.split(" + ").map(token => mods[token] || keyName(token)).join(" + ");
}

var modifierOrder = ["Ctrl", "Super", "Alt", "Shift"];

// A comparable spelling of a combination. The config and hyprctl write the
// modifiers in different orders, and a mouse key has a raw and a friendly
// name, so "CTRL + SUPER + mouse_up" and "Super + Ctrl + Wheel up" both
// become "Ctrl + Super + Wheel up".
function canonical(value) {
    var modifiers = [];
    var keys = [];
    for (var token of value.split(" + ")) {
        var name = formatCombo(token.trim());
        if (name === "")
            continue;
        if (modifierOrder.includes(name))
            modifiers.push(name);
        else
            keys.push(name);
    }
    modifiers = Array.from(new Set(modifiers)).sort((a, b) => modifierOrder.indexOf(a) - modifierOrder.indexOf(b));
    return modifiers.concat(keys).join(" + ");
}

function isModifierOnly(value) {
    var tokens = value.split(" + ").filter(token => token.trim() !== "");
    return tokens.length > 0
        && tokens.every(token => modifierOrder.includes(formatCombo(token.trim())));
}

// The editable lists keep the spelling the user recorded, but compare by the
// canonical one so the same shortcut is never added or kept twice.
function appendCombo(values, combo) {
    var out = Array.from(values || []);
    var name = canonical(combo);
    if (!out.some(value => canonical(value) === name))
        out.push(combo);
    return out;
}

function withoutCombo(values, combo) {
    var name = canonical(combo);
    return Array.from(values || []).filter(value => canonical(value) !== name);
}

// The modifier of a "mod + key" combination, for the binds that take the
// workspace number as their key.
function modifierOf(value) {
    var tokens = value.split(" + ");
    return tokens.length > 1 ? tokens.slice(0, -1).join(" + ") : value;
}

function matches(entry, query, translate) {
    if (query.includes("+")) {
        var chord = query.toLowerCase().replace(/\s+/g, "");
        return [...entry.shortcuts, ...entry.shortcuts.map(value => translateShortcut(value, translate))].some(value => {
            var candidate = value.toLowerCase().replace(/\s+/g, "");
            return chord.endsWith("+") ? candidate.startsWith(chord) : candidate === chord;
        });
    }
    var text = [entry.category, entry.action, translate(entry.category), translate(entry.action),
        entry.submap, ...entry.shortcuts, ...entry.shortcuts.map(value => translateShortcut(value, translate))]
        .join(" ").toLowerCase().replace(/ё/g,"е");
    return query.trim().toLowerCase().replace(/ё/g,"е").split(/\s+/).every(token => text.includes(token));
}

// Compositor descriptions append workspace numbers and directions at runtime.
function translateDescription(text, translate) {
    var match = text.match(/^(.*) (\d+|left|right|up|down|l|r|u|d)$/);
    if (match) {
        var key = match[1] + " %1";
        var translated = translate(key);
        if (translated !== key) return translated.replace("%1", translate(match[2]));
    }
    return translate(text);
}

function translateShortcut(text, translate) {
    // Single letters are key names here ("K"), not words: the catalogue has
    // unrelated translations for them, while direction letters are only ever
    // translated as descriptions (translateDescription).
    return text.split(" + ").map(value => value.length > 1 ? translate(value) : value).join(" + ");
}
