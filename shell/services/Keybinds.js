.pragma library

function keyName(value) {
    const modifier = {super: "Super", control: "Ctrl", alt: "Alt", shift: "Shift"}[value.toLowerCase().replace(/_[lr]$/, "")];
    if (modifier && /_[lr]$/i.test(value))
        return modifier;
    var names = {Return: "Enter", Escape: "Esc",
        Space: "Space", space: "Space", Period: ".", Comma: ",", Minus: "−", Equal: "=",
        Backslash: "\\", Page_Up: "Page Up", Page_Down: "Page Down", mouse_down: "Wheel down",
        mouse_up: "Wheel up", "mouse:272": "Left mouse button", "mouse:273": "Right mouse button",
        "mouse:274": "Middle mouse button", XF86MonBrightnessUp: "Brightness up",
        XF86MonBrightnessDown: "Brightness down", XF86AudioRaiseVolume: "Volume up",
        XF86AudioLowerVolume: "Volume down", XF86AudioMute: "Mute audio", XF86AudioMicMute: "Mute microphone",
        XF86AudioPlay: "Play", XF86AudioPause: "Pause", XF86AudioNext: "Next track",
        XF86AudioPrev: "Previous track", XF86AudioStop: "Stop media"};
    return names[value] || value;
}

// Keep user-defined commands separate from built-in actions with the same label.
// Match app_identity() in config/utils/shortcuts.lua.
function appDescription(app) {
    return "AppShortcut: " + (app.id ? "id:" + app.id : "name:" + app.name);
}

const categories = ["Shell","Applications","Windows","Workspaces","Capture","Clipboard","Media","Wallpaper","Session","Custom"];

function fromHyprland(values, catalog = [], apps = []) {
    if (!Array.isArray(values)) throw new Error("Expected a list of bindings");
    var groups = new Map();
    const appIndexes = new Map();
    apps.forEach((app, index) => {
        if (app && app.name)
            appIndexes.set(appDescription(app), index);
    });
    function group(raw, submap, mouse) {
        var split = raw.indexOf(": ");
        var category = split >= 0 ? raw.slice(0, split) : "Custom";
        var action = split >= 0 ? raw.slice(split + 2) : raw;
        const appIndex = appIndexes.get(raw);
        const identity = JSON.stringify([raw, submap, mouse]);
        if (appIndex !== undefined) {
            category = "Applications";
            action = apps[appIndex].name;
        }
        if (!groups.has(identity))
            groups.set(identity, {category, action, appIndex, submap, mouse, shortcuts: [], editable: []});
        return groups.get(identity);
    }
    for (var bind of values) {
        var raw = bind.description || ((bind.dispatcher === "__lua" ? "Custom shortcut" : bind.dispatcher)
            + (bind.dispatcher === "__lua" || !bind.arg ? "" : " " + bind.arg));
        var entry = group(raw, bind.submap || "", !!bind.mouse);
        var keys = [];
        for (var pair of [[64,"Super"],[4,"Ctrl"],[8,"Alt"],[1,"Shift"],[2,"Caps Lock"],[16,"Mod2"],[32,"Mod3"],[128,"Mod5"]])
            if (bind.modmask & pair[0]) keys.push(pair[1]);
        var key = keyName(bind.key || "code:" + bind.keycode);
        if (!keys.includes(key)) keys.push(key);
        var shortcut = keys.join(" + ");
        if (!entry.shortcuts.includes(shortcut)) entry.shortcuts.push(shortcut);
    }
    for (const binding of catalog)
        group(binding.description, "", false).editable.push(binding);
    // External Lua configurations can create their own sections. Only show
    // shell sections and registered actions, but keep every bind for conflict checks.
    return Array.from(groups.values()).filter(group =>
        group.editable.length || categories.includes(group.category)).sort((a,b) => {
        var ai = categories.indexOf(a.category), bi = categories.indexOf(b.category);
        return (ai < 0 ? categories.length : ai) - (bi < 0 ? categories.length : bi)
            || a.category.localeCompare(b.category) || a.action.localeCompare(b.action, undefined, {numeric:true});
    });
}

function displayChord(chord) {
    const modifiers = {SUPER: "Super", CTRL: "Ctrl", ALT: "Alt", SHIFT: "Shift"};
    const labels = chord.split(/\s*\+\s*/).map(key => modifiers[key.toUpperCase()] || keyName(key));
    return [...new Set(labels)].join(" + ");
}

function sidedModifier(event) {
    const keys = {
        [Qt.Key_Meta]: ["Super", 134, Qt.MetaModifier],
        [Qt.Key_Control]: ["Control", 105, Qt.ControlModifier],
        [Qt.Key_Alt]: ["Alt", 108, Qt.AltModifier],
        [Qt.Key_Shift]: ["Shift", 62, Qt.ShiftModifier]
    };
    const key = keys[event.key];
    if (!key)
        return null;
    const [name, right, mask] = key;
    return { chord: name + (event.nativeScanCode === right ? "_R" : "_L"),
        scanCode: event.nativeScanCode, key: event.key, mask };
}

function capture(event) {
    const key = event.key;
    if (event.isAutoRepeat || [Qt.Key_Control, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Shift, Qt.Key_Meta].includes(key))
        return "";
    const names = {
        [Qt.Key_Tab]: "Tab", [Qt.Key_Backtab]: "Tab", [Qt.Key_Return]: "Return", [Qt.Key_Enter]: "KP_Enter",
        [Qt.Key_Escape]: "Escape",
        [Qt.Key_Backspace]: "BackSpace", [Qt.Key_Delete]: "Delete", [Qt.Key_Insert]: "Insert",
        [Qt.Key_Home]: "Home", [Qt.Key_End]: "End", [Qt.Key_Left]: "Left", [Qt.Key_Right]: "Right",
        [Qt.Key_Up]: "Up", [Qt.Key_Down]: "Down", [Qt.Key_PageUp]: "Page_Up", [Qt.Key_PageDown]: "Page_Down",
        [Qt.Key_Space]: "space", [Qt.Key_Print]: "Print", [Qt.Key_Pause]: "Pause",
        [Qt.Key_VolumeUp]: "XF86AudioRaiseVolume", [Qt.Key_VolumeDown]: "XF86AudioLowerVolume",
        [Qt.Key_VolumeMute]: "XF86AudioMute", [Qt.Key_MediaPlay]: "XF86AudioPlay",
        [Qt.Key_MediaNext]: "XF86AudioNext", [Qt.Key_MediaPrevious]: "XF86AudioPrev",
        [Qt.Key_Minus]: "minus", [Qt.Key_Equal]: "equal", [Qt.Key_Comma]: "comma",
        [Qt.Key_Period]: "period", [Qt.Key_Slash]: "slash", [Qt.Key_Backslash]: "backslash",
        [Qt.Key_Semicolon]: "semicolon", [Qt.Key_Apostrophe]: "apostrophe",
        [Qt.Key_BracketLeft]: "bracketleft", [Qt.Key_BracketRight]: "bracketright", [Qt.Key_QuoteLeft]: "grave"
    };
    const shifted = {"!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8",
        "(": "9", ")": "0", "_": "minus", "+": "equal", "{": "bracketleft", "}": "bracketright",
        ":": "semicolon", '"': "apostrophe", "<": "comma", ">": "period", "?": "slash", "|": "backslash", "~": "grave"};
    const mods = [[Qt.MetaModifier, "SUPER"], [Qt.ControlModifier, "CTRL"],
        [Qt.AltModifier, "ALT"], [Qt.ShiftModifier, "SHIFT"]].filter(pair => event.modifiers & pair[0]).map(pair => pair[1]);
    let name = names[key];
    if (event.modifiers & Qt.KeypadModifier && key >= Qt.Key_0 && key <= Qt.Key_9)
        name = "KP_" + String.fromCharCode(key);
    else if (key >= Qt.Key_A && key <= Qt.Key_Z || key >= Qt.Key_0 && key <= Qt.Key_9)
        name = String.fromCharCode(key);
    else if (key >= Qt.Key_F1 && key <= Qt.Key_F35)
        name = "F" + (key - Qt.Key_F1 + 1);
    else if (!name && event.modifiers & Qt.ShiftModifier)
        name = shifted[String.fromCharCode(key)];
    if (!name && event.nativeScanCode >= 8)
        name = "code:" + event.nativeScanCode;
    return name ? [...mods, name].join(" + ") : "";
}

function conflict(chord, scanCode, entry, bindings) {
    if (!chord)
        return null;
    const parts = chord.toLowerCase().split(/\s*\+\s*/);
    const key = parts.pop();
    const modifiers = {shift: 1, caps: 2, ctrl: 4, control: 4, alt: 8, mod1: 8, mod2: 16,
        mod3: 32, super: 64, win: 64, mod4: 64, mod5: 128};
    const modifierKey = /^(shift|control|alt|super)_[lr]$/.exec(key);
    const mask = parts.reduce((value, part) => value | (modifiers[part] ?? 0),
        modifierKey ? modifiers[modifierKey[1]] : 0);
    const cycle = ["Windows: Next window", "Windows: Previous window"].includes(entry.description);
    return bindings.find(bind => {
        const boundKey = bind.key?.toLowerCase() || "code:" + bind.keycode;
        if (cycle && bind.submap === "hyprstack-switcher" && boundKey === key
            && ["left", "right", "return", "escape"].includes(key))
            return true;
        return (!bind.submap || bind.submap_universal === "true" || bind.submap_universal === true)
            && (!entry.arg || bind.arg !== entry.arg || bind.submap) && bind.modmask === mask
            && (key === boundKey || (scanCode > 0 && bind.keycode === scanCode));
    });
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
    return text.split(" + ").map(value => translate(value)).join(" + ");
}
