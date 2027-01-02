local json = require("utils.json")
local settings = require("utils.settings")
local shortcuts = {}
local registered, editable = {}, {}
local app_entries = {}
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

function shortcuts.bind(key, action, options, make_action, available, launcher)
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
            bind = bind, available = available, launcher = launcher,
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
        if not entry.available or entry.available() then
            result[#result + 1] = {
                description = entry.description, default = entry.default,
                key = entry.key or "", arg = entry.handle and entry.handle.arg or "",
                targetId = entry.launcher and entry.launcher.id,
                targetName = entry.launcher and entry.launcher.name,
            }
        end
    end
    return json.encode(result)
end

-- Per-app shortcuts live in shell.json (general.apps.shortcuts). They join the
-- same editable list as the built-in binds so the settings page can edit them
-- through the usual keybinds overrides.
local function quote(value)
    return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

local function app_identity(app)
    local id = type(app.id) == "string" and app.id or ""
    if id ~= "" then return "id:" .. id end
    return "name:" .. (type(app.name) == "string" and app.name or "")
end

local function app_signature(app)
    return table.concat({
        type(app.name) == "string" and app.name or "",
        type(app.command) == "string" and app.command or "",
        type(app.arguments) == "string" and app.arguments or "",
        type(app.workingDirectory) == "string" and app.workingDirectory or "",
        type(app.shortcut) == "string" and app.shortcut or "",
    }, "\n")
end

local function app_command(app)
    local command = type(app.command) == "string" and app.command or ""
    local arguments = type(app.arguments) == "string" and app.arguments or ""
    if arguments ~= "" then command = command .. " " .. arguments end
    local directory = type(app.workingDirectory) == "string" and app.workingDirectory or ""
    if directory ~= "" and command ~= "" then
        command = "sh -c " .. quote("cd " .. quote(directory) .. " && exec " .. command)
    end
    return command
end

-- Keep the target tied to the original chord, including while it is disabled
-- or remapped. Updating the command does not need a new compositor binding.
function shortcuts.bind_launcher(key, description, role, fallback)
    local launcher = { id = role .. ":" .. key, role = role, fallback = fallback, command = fallback }
    shortcuts.bind(key, function() hl.exec_cmd(launcher.command) end,
        { description = description }, nil, nil, launcher)
end

local function resolve_launcher(launcher, apps)
    local targets = type(apps.shortcutTargets) == "table" and apps.shortcutTargets or {}
    local target = targets[launcher.id]
    if type(target) == "table" and type(target.command) == "string" and target.command:match("%S") then
        return app_command(target), target.name
    end

    local argv = apps[launcher.role]
    if type(argv) ~= "table" or type(argv[1]) ~= "string" or not argv[1]:match("%S") then
        return launcher.fallback, launcher.fallback
    end
    local args = {}
    for _, arg in ipairs(argv) do
        if type(arg) ~= "string" then return launcher.fallback, launcher.fallback end
        args[#args + 1] = quote(arg)
    end
    -- Terminal defaults can include an execution separator for console apps.
    if launcher.role == "terminal" and (argv[#argv] == "-e" or argv[#argv] == "--") then
        table.remove(args)
    elseif launcher.role == "explorer" and argv[1] == "xdg-open" and #args == 1 then
        args[2] = '"$HOME"'
    end
    return table.concat(args, " "), argv[1]
end

local function create_app_entry(app, identity)
    local description = "AppShortcut: " .. identity
    local default = type(app.shortcut) == "string" and app.shortcut or ""
    local command = app_command(app)
    local action = command ~= "" and hl.dsp.exec_cmd(command) or nil
    local function bind(chord)
        if not action then return nil end
        return shortcuts.bind_action(chord, action, { description = description })
    end
    return {
        description = description,
        default = default,
        key = "",
        bind = bind,
        app_identity = identity,
        app_signature = app_signature(app),
    }
end

local function sync_apps(profile)
    local general = type(profile.general) == "table" and profile.general or {}
    local apps = type(general.apps) == "table" and general.apps or {}
    local configured = type(apps.shortcuts) == "table" and apps.shortcuts or {}

    local wanted, order = {}, {}
    for _, app in ipairs(configured) do
        if type(app) == "table" then
            local identity = app_identity(app)
            if not wanted[identity] then
                wanted[identity] = app
                order[#order + 1] = identity
            end
        end
    end

    for identity, entry in pairs(app_entries) do
        if not wanted[identity] then
            if entry.handle then entry.handle:remove() end
            app_entries[identity] = nil
        end
    end

    local app_list = {}
    for _, identity in ipairs(order) do
        local app = wanted[identity]
        local entry = app_entries[identity]
        local signature = app_signature(app)
        if entry and entry.app_signature ~= signature then
            if entry.handle then entry.handle:remove() end
            app_entries[identity] = nil
            entry = nil
        end
        if not entry then
            entry = create_app_entry(app, identity)
            app_entries[identity] = entry
        end
        app_list[#app_list + 1] = entry
    end

    local kept = {}
    for _, entry in ipairs(editable) do
        if entry.launcher then
            entry.launcher.command, entry.launcher.name = resolve_launcher(entry.launcher, apps)
        end
        if not entry.app_identity then kept[#kept + 1] = entry end
    end
    for _, entry in ipairs(app_list) do kept[#kept + 1] = entry end
    editable = kept
end

function shortcuts.apply()
    local profile = settings.profile()
    sync_apps(profile)
    local overrides = profile.keybinds
    local uses_solo_modifier = false
    for _, entry in ipairs(editable) do
        local choices = type(overrides) == "table" and overrides[entry.description]
        local key
        if type(choices) == "table" then key = choices[entry.default] end
        if key ~= false and (type(key) ~= "string" or not key:match("^[%w_:+ ]+$") or #key > 128) then
            key = entry.default
        end
        -- Temporarily remove the live binding without changing the saved chord.
        if entry.available and not entry.available() then key = false end
        if key ~= entry.key then
            local replacement = key and key ~= "" and entry.bind(key) or nil
            if replacement or key == false or key == "" then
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
