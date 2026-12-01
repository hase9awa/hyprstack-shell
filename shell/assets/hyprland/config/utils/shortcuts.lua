local json = require("utils.json")
local settings = require("utils.settings")
local shortcuts = {}
local registered, editable = {}, {}
local on_applied

-- Keep the compositor's own handles so overrides affect only the intended
-- shortcut, even when a personal config uses the same keys or description.
function shortcuts.bind(key, action, options, make_action)
    local get_options = type(options) == "function" and options or function() return options end
    local function bind(chord)
        return hl.bind(chord, make_action and make_action(chord) or action, get_options(chord) or {})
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
