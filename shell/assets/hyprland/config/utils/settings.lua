local json = require("utils.json")
local settings = {}
local directory = (os.getenv("XDG_CONFIG_HOME") or os.getenv("HOME") .. "/.config") .. "/hyprstack"

local function read(path)
    local file = io.open(path, "r")
    if not file then return {} end
    local ok, value = pcall(json.decode, file:read("*a"))
    file:close()
    return ok and type(value) == "table" and value or {}
end

function settings.profile()
    return read(directory .. "/shell.json")
end

function settings.preferences(section)
    local profile = settings.profile()
    local value = type(profile.preferences) == "table" and profile.preferences[section]
    if type(value) == "table" then return value end
    if (tonumber(profile.schemaVersion) or 0) < 1 then
        return read(directory .. "/" .. section .. ".json")
    end
    return {}
end

local function quote(value)
    return "'" .. value:gsub("'", "'\\''") .. "'"
end

function settings.write(writer, section, values)
    -- Hyprland can reap the child before Lua gets its exit status (ECHILD).
    -- Have the child shell acknowledge the write only if the writer succeeded.
    local command = quote(writer) .. " " .. quote(section) .. " " .. quote(json.encode(values))
    local child = io.popen(command .. " && printf ok", "r")
    local saved = child and child:read("*a") == "ok"
    if child then child:close() end
    if not saved then
        hl.exec_cmd("hyprstack shell toaster error 'Unable to save settings' error")
    end
end

return settings
