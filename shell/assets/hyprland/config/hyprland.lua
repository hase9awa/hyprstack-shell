local home   = os.getenv("HOME")
local config = os.getenv("XDG_CONFIG_HOME") or home .. "/.config"
local hypr = config .. "/hypr"
package.path = package.path .. ";" .. hypr .. "/?.lua;" .. config .. "/hyprstack/?.lua"

-- Create a file if it doesn't exist, optionally with initial content
local function maybe_create(file, content)
    local f = io.open(file)

    if f then
        f:close()
        return
    end

    f = io.open(file, "w")
    if f then
        if content then f:write(content) end
        f:close()
    end
end

-- Copy src to dst, but only if dst doesn't already exist
local function maybe_copy(src, dst)
    local out = io.open(dst)
    if out then
        out:close()
        return
    end

    local input = io.open(src, "r")
    if not input then return end

    out = io.open(dst, "w")
    if out then
        out:write(input:read("*a"))
        out:close()
    end
    input:close()
end

-- Maybe set current colours to defaults
maybe_copy(hypr .. "/scheme/default.lua", hypr .. "/scheme/current.lua")

-- User variables
maybe_create(config .. "/hyprstack/hypr-vars.lua", "return {}\n")
local overrides = require("hypr-vars")
local vars = require("variables")
if type(overrides) == "table" then
    for k, v in pairs(overrides) do
        vars[k] = v
    end
end

-- The shell's own settings beat hypr-vars.lua, which beats the file
-- defaults, so a keyboard choice made in the settings app survives both
-- (hyprland/env.lua reads shell.json for the cursor the same way).
local function shell_keyboard()
    local file = io.open(config .. "/hyprstack/shell.json", "r")
    if not file then return nil end
    local ok, data = pcall(require("utils.json").decode, file:read("*a"))
    file:close()
    if not ok or type(data) ~= "table" or type(data.keyboard) ~= "table" then return nil end
    return data.keyboard
end

local keyboard = shell_keyboard()
if keyboard then
    if type(keyboard.kbLayout) == "string" and keyboard.kbLayout:match("%S") then
        vars.kbLayout = keyboard.kbLayout
    end
    -- An untouched option is absent from shell.json; "none" is how the
    -- settings app spells "no layout switcher", anything else is an xkb
    -- options string.
    if type(keyboard.kbOptions) == "string" and keyboard.kbOptions ~= "" then
        vars.kbOptions = keyboard.kbOptions
    end
    if keyboard.numlock == "On" then
        vars.kbNumlock = true
    elseif keyboard.numlock == "Off" then
        vars.kbNumlock = false
    end
    if type(keyboard.repeatDelay) == "number" and keyboard.repeatDelay >= 0 then
        vars.kbRepeatDelay = keyboard.repeatDelay
    end
    if type(keyboard.repeatRate) == "number" and keyboard.repeatRate >= 0 then
        vars.kbRepeatRate = keyboard.repeatRate
    end

    -- A stored combo list replaces the default for that id, an empty one
    -- unbinds it; an id that is not listed keeps its default.
    if type(keyboard.binds) == "table" then
        for _, override in ipairs(keyboard.binds) do
            if type(override) == "table" and type(override.id) == "string" and override.id:match("%S") then
                local keys = override.keys
                if type(keys) == "table" then
                    vars[override.id] = keys
                elseif type(keys) == "string" then
                    vars[override.id] = keys:match("%S") and keys or {}
                end
            end
        end
    end

    if type(keyboard.shortcuts) == "table" then
        vars.kbCustom = keyboard.shortcuts
    end
end

-- Let Hyprland choose the mode, position and scale for each connected output.
hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})

-- Configs
require("hyprland.env")
require("hyprland.general")
require("hyprland.input")
require("hyprland.misc")
require("hyprland.animations")
require("hyprland.decoration")
require("hyprland.group")
require("hyprland.execs")
require("hyprland.rules")
require("hyprland.gestures")
require("hyprland.keybinds")

-- User configs
maybe_create(config .. "/hyprstack/hypr-user.lua")
require("hypr-user")
