.pragma library

// Qt key codes for the keys Hyprland spells as xkb keysyms. Letters, digits
// and function keys are ranges and are handled by fromKey().
const keyNames = {
    [Qt.Key_Return]: "Return",
    [Qt.Key_Enter]: "KP_Enter",
    [Qt.Key_Escape]: "Escape",
    [Qt.Key_Tab]: "Tab",
    [Qt.Key_Backspace]: "Backspace",
    [Qt.Key_Delete]: "Delete",
    [Qt.Key_Insert]: "Insert",
    [Qt.Key_Home]: "Home",
    [Qt.Key_End]: "End",
    [Qt.Key_PageUp]: "Page_Up",
    [Qt.Key_PageDown]: "Page_Down",
    [Qt.Key_Left]: "left",
    [Qt.Key_Right]: "right",
    [Qt.Key_Up]: "up",
    [Qt.Key_Down]: "down",
    [Qt.Key_Space]: "space",
    [Qt.Key_Menu]: "Menu",
    [Qt.Key_CapsLock]: "Caps_Lock",
    [Qt.Key_NumLock]: "Num_Lock",
    [Qt.Key_Minus]: "Minus",
    [Qt.Key_Equal]: "Equal",
    [Qt.Key_Comma]: "Comma",
    [Qt.Key_Period]: "Period",
    [Qt.Key_Slash]: "Slash",
    [Qt.Key_Semicolon]: "Semicolon",
    [Qt.Key_Apostrophe]: "Apostrophe",
    [Qt.Key_QuoteLeft]: "grave",
    [Qt.Key_BracketLeft]: "bracketleft",
    [Qt.Key_BracketRight]: "bracketright",
    [Qt.Key_Backslash]: "Backslash",
    [Qt.Key_MediaPlay]: "XF86AudioPlay",
    [Qt.Key_MediaStop]: "XF86AudioStop",
    [Qt.Key_MediaNext]: "XF86AudioNext",
    [Qt.Key_MediaPrevious]: "XF86AudioPrev",
    [Qt.Key_MediaTogglePlayPause]: "XF86AudioPlay",
    [Qt.Key_VolumeUp]: "XF86AudioRaiseVolume",
    [Qt.Key_VolumeDown]: "XF86AudioLowerVolume",
    [Qt.Key_VolumeMute]: "XF86AudioMute",
    [Qt.Key_MicMute]: "XF86AudioMicMute",
    [Qt.Key_BrightnessUp]: "XF86MonBrightnessUp",
    [Qt.Key_BrightnessDown]: "XF86MonBrightnessDown",
};

// A press of one of these only ever holds a modifier down, so it never
// finishes a recording on its own.
const modifierKeys = [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta, Qt.Key_AltGr,
    Qt.Key_Super_L, Qt.Key_Super_R];

function isModifier(key) {
    return modifierKeys.includes(key);
}

// Hyprland names mouse keys after the evdev codes: 272 is the left button,
// 273 the right and 274 the middle.
const mouseButtons = {
    [Qt.LeftButton]: "mouse:272",
    [Qt.RightButton]: "mouse:273",
    [Qt.MiddleButton]: "mouse:274",
    [Qt.BackButton]: "mouse:275",
    [Qt.ForwardButton]: "mouse:276",
};

function mouseButton(button) {
    return mouseButtons[button] ?? null;
}

// Hyprland binds the vertical wheel as the mouse_up/mouse_down keys.
function wheelKey(delta) {
    if (delta.y > 0)
        return "mouse_up";
    if (delta.y < 0)
        return "mouse_down";
    return null;
}

// The modifier order matches how the variables.lua defaults are written.
function modifiers(mask) {
    const out = [];
    if (mask & Qt.ControlModifier)
        out.push("CTRL");
    if (mask & Qt.MetaModifier)
        out.push("SUPER");
    if (mask & Qt.AltModifier)
        out.push("ALT");
    if (mask & Qt.ShiftModifier)
        out.push("SHIFT");
    return out;
}

function fromKey(key, mask) {
    // Qt reports the keypad digits as their plain keys, the keypad itself
    // only arrives as a modifier; Hyprland binds them as KP_<digit>.
    if ((mask & Qt.KeypadModifier) && key >= Qt.Key_0 && key <= Qt.Key_9)
        return "KP_" + String.fromCharCode(key);
    if (key >= Qt.Key_A && key <= Qt.Key_Z)
        return String.fromCharCode(key);
    if (key >= Qt.Key_0 && key <= Qt.Key_9)
        return String.fromCharCode(key);
    if (key >= Qt.Key_F1 && key <= Qt.Key_F24)
        return "F" + (key - Qt.Key_F1 + 1);
    return keyNames[key] ?? null;
}

// The recorded combination in Hyprland's own spelling, or null while only
// modifiers are held or the key has no keysym the shell knows.
function combo(event) {
    if (modifierKeys.includes(event.key))
        return null;
    const key = fromKey(event.key, event.modifiers);
    if (key === null)
        return null;
    return modifiers(event.modifiers).concat([key]).join(" + ");
}

// A mouse button or wheel tick in Hyprland's spelling, with the modifiers
// held at the time.
function pointerCombo(mask, key) {
    return modifiers(mask).concat([key]).join(" + ");
}

// The held modifiers on their own, for the binds that are a modifier plus
// the workspace number keys. Null when no modifier is held.
function modifierCombo(event) {
    return modifiers(event.modifiers).join(" + ") || null;
}
