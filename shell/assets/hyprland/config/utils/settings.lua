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
    local ok = os.execute(quote(writer) .. " " .. quote(section) .. " " .. quote(json.encode(values)))
    if not ok then
        hl.exec_cmd("hyprstack shell toaster error 'Unable to save settings' error")
    end
end

return settings
