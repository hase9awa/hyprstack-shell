local json = require("utils.json")
local settings = require("utils.settings")
local shortcuts = {}
local registered, editable = {}, {}
local on_applied

local modifier_codes = {
    shift_l = 50, shift_r = 62, control_l = 37, control_r = 105,
    alt_l = 64, alt_r = 108, super_l = 133, super_r = 134,
}
local pressed_keys = {}
local solo_key, released_solo_key, keyboard_listener

local function track_solo_key()
    if keyboard_listener then return end
    keyboard_listener = hl.on("input.keyboard.key", function(code, _, state)
        released_solo_key = nil
        if state == 1 then
            solo_key = next(pressed_keys) == nil and code or nil
            pressed_keys[code] = true
        else
            pressed_keys[code] = nil
            if solo_key == code then
                released_solo_key, solo_key = code, nil
            end
        end
    end)
end

local function modifier_binding(code, callback, options)
    track_solo_key()
    local flags = {}
    for name, value in pairs(options) do flags[name] = value end
    flags.release, flags.repeating, flags.non_consuming = true, false, true
    return function()
        if released_solo_key ~= code then return end
        local bars = hl.plugin.hyprbars
        if (code == 133 or code == 134) and bars and bars.solo_super and not bars.solo_super() then return end
        if type(callback) == "function" then return callback() end
        return hl.dispatch(callback)
    end, flags
end

-- Keep the compositor's own handles so overrides affect only the intended
-- shortcut, even when a personal config uses the same keys or description.
function shortcuts.bind_action(chord, callback, options)
    local code = modifier_codes[chord:lower()]
    if code then callback, options = modifier_binding(code, callback, options) end
    return hl.bind(chord, callback, options)
end

function shortcuts.bind(key, action, options, make_action)
    local get_options = type(options) == "function" and options or function() return options end
    local function bind(chord)
        local callback = make_action and make_action(chord) or action
        local flags = get_options(chord) or {}
        return shortcuts.bind_action(chord, callback, flags)
    end
    local handle = bind(key)
    local opts = get_options(key) or {}
    if handle and opts.description and not opts.mouse and not key:lower():find("mouse[_:]") then
        registered[#registered + 1] = {
            description = opts.description, default = key, key = key, handle = handle,
            bind = bind,
        }
    end
    return handle
end

function shortcuts.keys(description)
    local keys = {}
    for _, entry in ipairs(editable) do
        if entry.description == description and entry.handle and entry.handle.arg then
            keys[#keys + 1] = entry.key
        end
    end
    return keys
end

function shortcuts.on_applied(callback)
    on_applied = callback
end

function shortcuts.catalog()
    local result = {}
    for _, entry in ipairs(editable) do
        result[#result + 1] = {
            description = entry.description, default = entry.default,
            key = entry.key or "", arg = entry.handle and entry.handle.arg or "",
        }
    end
    return json.encode(result)
end

function shortcuts.apply()
    local overrides = settings.profile().keybinds
    local uses_solo_modifier = false
    for _, entry in ipairs(editable) do
        local choices = type(overrides) == "table" and overrides[entry.description]
        local key
        if type(choices) == "table" then key = choices[entry.default] end
        if key ~= false and (type(key) ~= "string" or not key:match("^[%w_:+ ]+$") or #key > 128) then
            key = entry.default
        end
        if key ~= entry.key then
            local replacement = key and entry.bind(key)
            if replacement or key == false then
                if entry.handle then entry.handle:remove() end
                entry.handle, entry.key = replacement, key
            end
        end
        uses_solo_modifier = uses_solo_modifier or (entry.key and modifier_codes[entry.key:lower()] ~= nil)
    end
    if keyboard_listener and not uses_solo_modifier then
        keyboard_listener:remove()
        keyboard_listener, solo_key, released_solo_key = nil, nil, nil
        pressed_keys = {}
    end
    if on_applied then on_applied() end
    return shortcuts.catalog()
end

function shortcuts.finish()
    -- Layout policies and the user's Lua can replace the default bindings.
    for _, entry in ipairs(registered) do
        if entry.handle.description then editable[#editable + 1] = entry end
    end
    registered = {}
    shortcuts.apply()
end

hyprstack_shortcuts = shortcuts
return shortcuts
