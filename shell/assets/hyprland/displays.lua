-- Restore shell settings while retaining the fields from each manual monitor rule.
local json = require("utils.json")
local settings = require("utils.settings")
local displays = {}
local monitor = hl.monitor
local manual_rules = {}
local saved = {}
local config = os.getenv("XDG_CONFIG_HOME") or os.getenv("HOME") .. "/.config"

local function is_modeline(mode)
    return type(mode) == "string" and mode:lower():match("^modeline%s") ~= nil
end

local function remember_rule(rule)
    if type(rule) ~= "table" or type(rule.output) ~= "string" then return end
    local captured = {}
    for i = #manual_rules, 1, -1 do
        if manual_rules[i].output == rule.output then
            captured = table.remove(manual_rules, i)
            break
        end
    end
    for key, value in pairs(rule) do captured[key] = value end
    -- Hyprland merges rules with the same selector and uses the last match.
    manual_rules[#manual_rules + 1] = captured
end

function displays.load_user_config(path)
    hl.monitor = function(rule)
        remember_rule(rule)
        local replacement = type(rule) == "table" and saved[rule.output]
        if replacement and is_modeline(rule.mode) then
            for _, field in ipairs(replacement.overrides) do
                if field == "mode" then
                    -- A standard mode cannot clear a modeline under the
                    -- same selector. Install the other fields first.
                    local base = {}
                    for key, value in pairs(rule) do
                        if key ~= "mode" then base[key] = value end
                    end
                    return monitor(base)
                end
            end
        end
        return monitor(rule)
    end
    local ok, err = pcall(dofile, path)
    hl.monitor = monitor
    if not ok then error(err, 0) end
end

local function manual_rule(name, description)
    local fallback
    description = type(description) == "string" and description or ""
    for i = #manual_rules, 1, -1 do
        local rule = manual_rules[i]
        local prefix = rule.output:match("^desc:%s*(.-)%s*$")
        if rule.output == name or (prefix and description:sub(1, #prefix) == prefix) then return rule end
        if rule.output == "" then fallback = rule end
    end
    return fallback
end

local function manual_info()
    local info = {}
    for _, output in ipairs(hl.get_monitors({ all = true })) do
        local rule = manual_rule(output.name, output.description)
        if rule then
            info[#info + 1] = {
                name = output.name,
                vrr = tonumber(rule.vrr),
                autoPosition = type(rule.position) ~= "string" or rule.position:match("^auto") ~= nil,
                modeline = is_modeline(rule.mode),
            }
        end
    end
    return info
end

function displays.manual_info()
    return json.encode(manual_info())
end

function displays.manual_outputs()
    local names = {}
    for _, info in ipairs(manual_info()) do names[#names + 1] = info.name end
    return json.encode(names)
end

local function apply_rule(rule, description, overrides)
    local base = manual_rule(rule.output, description)
    if base then
        -- An exact connector rule keeps edits local to this output even when
        -- the original description also matches other connected monitors.
        local selected = { output = true }
        for _, field in ipairs(overrides) do selected[field] = true end
        if selected.hdr then selected.cm, selected.bitdepth, selected.supports_hdr = true, true, true end
        -- supports_hdr follows HDR only when HDR itself was edited; otherwise
        -- the user's manual rule keeps it.
        if not selected.supports_hdr then rule.supports_hdr = nil end
        for key, value in pairs(base) do
            if not selected[key] then rule[key] = value end
        end
    end
    monitor(rule)
end

function displays.apply(rule, overrides)
    for _, output in ipairs(hl.get_monitors({ all = true })) do
        if output.name == rule.output then
            if type(overrides) == "table" and #overrides > 0 then
                apply_rule(rule, output.description, overrides)
            elseif not manual_rule(output.name, output.description) then
                monitor(rule)
            end
            return
        end
    end
end

local function read_display(path)
    local file = io.open(path)
    if not file then return nil end
    local ok, data = pcall(json.decode, file:read("*a"))
    file:close()
    if ok and type(data) == "table" and type(data.display) == "table" then return data.display end
end

local function hdr_explicit(d)
    if type(d.overrides) ~= "table" or #d.overrides == 0 then return true end
    for _, field in ipairs(d.overrides) do
        if field == "hdr" then return true end
    end
    return false
end

local function saved_rule(name, d)
    local position = "auto"
    if d.autoPosition == false and type(d.x) == "number" and type(d.y) == "number" then
        position = string.format("%dx%d", math.floor(d.x), math.floor(d.y))
    end
    local rule = {
        output = name,
        disabled = d.disabled == true,
        mode = type(d.mode) == "string" and d.mode ~= "" and d.mode or "preferred",
        position = position,
        scale = type(d.scale) == "number" and d.scale > 0 and d.scale or "auto",
        transform = type(d.transform) == "number" and d.transform or 0,
        bitdepth = d.hdr == true and 10 or 8,
        cm = d.hdr == true and "hdr" or "auto",
        vrr = type(d.vrr) == "number" and math.floor(d.vrr) or -1,
    }
    -- HDR off must also turn the output's HDR support off: otherwise
    -- Hyprland's render:cm_auto_hdr switches it to HDR for fullscreen apps.
    if hdr_explicit(d) then rule.supports_hdr = d.hdr == true and 0 or -1 end
    return rule
end

local function restore_saved(name, d)
    if type(d) == "table" and d.managed == true then
        if type(d.overrides) == "table" and #d.overrides > 0 then
            saved[name] = d
        elseif d.disabled == true then
            monitor({ output = name, disabled = true })
        else
            -- Older records were loaded before any personal config.
            monitor(saved_rule(name, d))
        end
    end
end

local profile = settings.profile()
local outputs = type(profile.monitors) == "table" and profile.monitors or {}
for name, data in pairs(outputs) do
    if type(data) == "table" then restore_saved(name, data.display) end
end
if (tonumber(profile.schemaVersion) or 0) < 1 then
    local dir = config .. "/hyprstack/monitors"
    local escaped = "'" .. dir:gsub("'", "'\\''") .. "'"
    local entries = io.popen("ls -1 -- " .. escaped .. " 2>/dev/null")
    if entries then
        for name in entries:lines() do
            if not outputs[name] then restore_saved(name, read_display(dir .. "/" .. name .. "/shell.json")) end
        end
        entries:close()
    end
end

local global = type(profile.display) == "table" and profile.display
local primary = global and global.primaryMonitor
if type(primary) == "string" and primary ~= "" then
    hl.config({ cursor = { default_monitor = primary } })
end

function displays.restore_overrides()
    for name, d in pairs(saved) do
        apply_rule(saved_rule(name, d), d.description, d.overrides)
    end
end

hyprstack_displays = displays
return displays
