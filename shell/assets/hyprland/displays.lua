-- Applies per-monitor display settings written by the shell
-- (Settings > Displays): one monitors/<name>/shell.json per output.
-- Sourced before monitors.lua/local.lua so manual rules keep priority.
pcall(function()
    local home = os.getenv("HOME")
    local config = os.getenv("XDG_CONFIG_HOME") or home .. "/.config"
    local json = require("utils.json")
    local dir = config .. "/hyprstack/monitors"
    local ls = io.popen('ls -1 "' .. dir .. '" 2>/dev/null')
    if not ls then return end
    for name in ls:lines() do
        local file = io.open(dir .. "/" .. name .. "/shell.json")
        if file then
            local ok, data = pcall(json.decode, file:read("*a"))
            file:close()
            local d = ok and type(data) == "table" and type(data.display) == "table" and data.display or nil
            if d and d.managed == true then
                if d.disabled == true then
                    hl.monitor({ output = name, disabled = true })
                else
                    local position = "auto"
                    if d.autoPosition == false and type(d.x) == "number" and type(d.y) == "number" then
                        position = string.format("%d", math.floor(d.x)) .. "x" .. string.format("%d", math.floor(d.y))
                    end
                    local rule = {
                        output = name,
                        mode = type(d.mode) == "string" and d.mode ~= "" and d.mode or "preferred",
                        position = position,
                        scale = type(d.scale) == "number" and d.scale > 0 and d.scale or "auto",
                        transform = type(d.transform) == "number" and d.transform or 0,
                        bitdepth = d.hdr == true and 10 or 8,
                        cm = d.hdr == true and "hdr" or "auto",
                    }
                    -- -1 means "no opinion": the rule stays silent and misc:vrr wins.
                    if type(d.vrr) == "number" and d.vrr >= 0 then
                        rule.vrr = math.floor(d.vrr)
                    end
                    hl.monitor(rule)
                end
            end
        end
    end
    ls:close()
end)

-- The primary display owns the cursor at session start.
pcall(function()
    local home = os.getenv("HOME")
    local config = os.getenv("XDG_CONFIG_HOME") or home .. "/.config"
    local file = io.open(config .. "/hyprstack/shell.json")
    if not file then return end
    local ok, data = pcall(require("utils.json").decode, file:read("*a"))
    file:close()
    local primary = ok and type(data) == "table" and type(data.display) == "table"
        and data.display.primaryMonitor or nil
    if type(primary) == "string" and primary ~= "" then
        hl.config({ cursor = { default_monitor = primary } })
    end
end)
