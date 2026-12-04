local vars = require("variables")
local fn   = require("utils.functions")


local descriptions = {
    kbLauncher = "Shell: Open launcher",
    kbSession = "Session: Open session menu",
    kbShowSidebar = "Shell: Open notification centre",
    kbClearNotifs = "Shell: Clear notifications",
    kbShowPanels = "Shell: Show or hide panels",
    kbLock = "Session: Lock screen",
    kbRestoreLock = "Session: Restore lock screen",
    kbPrevWs = "Workspaces: Previous workspace",
    kbNextWs = "Workspaces: Next workspace",
    kbPrevWsGroup = "Workspaces: Previous workspace group",
    kbNextWsGroup = "Workspaces: Next workspace group",
    kbMoveWinToWsNext = "Workspaces: Move window to next workspace",
    kbMoveWinToWsPrev = "Workspaces: Move window to previous workspace",
    kbMoveWinToWsSpecial = "Workspaces: Move window to special workspace",
    kbMoveWinFromWsSpecial = "Workspaces: Return window from special workspace",
    kbWindowCycleNext = "Windows: Next window",
    kbWindowCyclePrev = "Windows: Previous window",
    kbWindowGroupCycleNext = "Windows: Next window in group",
    kbWindowGroupCyclePrev = "Windows: Previous window in group",
    kbToggleGroup = "Windows: Toggle window group",
    kbUngroup = "Windows: Remove window from group",
    kbGroupLockActive = "Windows: Lock window group",
    kbWindowDecreaseWidth = "Windows: Decrease window width",
    kbWindowIncreaseWidth = "Windows: Increase window width",
    kbWindowDecreaseHeight = "Windows: Decrease window height",
    kbWindowIncreaseHeight = "Windows: Increase window height",
    kbFocusLeft = "Windows: Focus left",
    kbFocusRight = "Windows: Focus right",
    kbFocusUp = "Windows: Focus up",
    kbFocusDown = "Windows: Focus down",
    kbMoveWinLeft = "Windows: Move window left",
    kbMoveWinRight = "Windows: Move window right",
    kbMoveWinUp = "Windows: Move window up",
    kbMoveWinDown = "Windows: Move window down",
    kbMoveWindow = "Windows: Drag window",
    kbResizeWindow = "Windows: Resize window",
    kbCenterWindow = "Windows: Centre window",
    kbNormalizeWindow = "Windows: Restore window size",
    kbWindowPip = "Windows: Picture in picture",
    kbPinWindow = "Windows: Pin window",
    kbWindowFullscreen = "Windows: Toggle fullscreen",
    kbWindowBorderedFullscreen = "Windows: Toggle maximized",
    kbToggleWindowFloating = "Windows: Toggle floating",
    kbCloseWindow = "Windows: Close window",
    kbSpecialWs = "Workspaces: Toggle special workspace",
    kbSystemMonitorWs = "Workspaces: Toggle system monitor workspace",
    kbMusicWs = "Workspaces: Toggle music workspace",
    kbTodoWs = "Workspaces: Toggle todo workspace",
    kbTerminal = "Applications: Open terminal",
    kbBrowser = "Applications: Open browser",
    kbEditor = "Applications: Open editor",
    kbFileExplorer = "Applications: Open file manager",
    kbAudioSettings = "Applications: Open audio settings",
    kbScreenshot = "Capture: Screenshot current monitor",
    kbScreenshotFreeze = "Capture: Screenshot frozen region",
    kbScreenshotRegion = "Capture: Screenshot region",
    kbRecord = "Capture: Start or stop recording",
    kbRecordSound = "Capture: Record with audio",
    kbRecordRegion = "Capture: Record region",
    kbColorPicker = "Capture: Pick colour",
    kbShellStop = "Session: Stop shell",
    kbShellRestart = "Session: Restart shell",
    kbSleep = "Session: Suspend",
    kbClipboard = "Clipboard: Open clipboard history",
    kbClipboardPasteLatest = "Clipboard: Paste latest entry",
    kbEmoji = "Clipboard: Open emoji picker",
    kbMediaToggle = "Media: Play or pause media",
    kbMediaNext = "Media: Next media track",
    kbMediaPrev = "Media: Previous media track",
    kbMediaStop = "Media: Stop media",
    kbVolumeMute = "Media: Mute audio",
    kbVolumeUp = "Media: Increase volume",
    kbVolumeDown = "Media: Decrease volume",
    kbMicMute = "Media: Mute microphone",
    kbBrightnessUp = "Media: Increase brightness",
    kbBrightnessDown = "Media: Decrease brightness",
}

-- Flags
local locked           = { locked = true }
local mouse            = { mouse = true }
local release          = { release = true }
local repeating        = { repeating = true }
local locked_repeating = { locked = true, repeating = true }

local function normalise_keybind(key)
    return key:gsub("%s+", ""):lower()
end

local function valid_keybind(key)
    return type(key) == "string" and key:match("%S") ~= nil
end

local function repeating_unless_mouse(key)
    return not normalise_keybind(key):find("mouse", 1, true) and repeating or nil
end

local function flatten_keybinds(keybinds, keys)
    keys = keys or {}

    if type(keybinds) == "table" then
        for _, keybind in pairs(keybinds) do
            flatten_keybinds(keybind, keys)
        end
    elseif valid_keybind(keybinds) then
        keys[#keys + 1] = keybinds
    end

    return keys
end

local function create_bind(keybinds, action, flags, description)
    local get_flags = type(flags) == "function" and flags or function()
        return flags
    end

    for _, key in ipairs(flatten_keybinds(keybinds)) do
        local options = {}
        for name, value in pairs(get_flags(key) or {}) do options[name] = value end
        options.description = description
        hl.bind(key, action, options)
    end
end

local function bind_variable(name, action, flags)
    create_bind(vars[name], action, flags, descriptions[name])
end

-- The settings app stores a combination as a list, so a modifier-only
-- variable can arrive as a string or as a list of them; every entry grows
-- the workspace digit.
local function extend_keybind(base, suffix)
    local keys = {}
    for _, key in ipairs(flatten_keybinds(base)) do
        keys[#keys + 1] = key .. " + " .. suffix
    end
    return keys
end

-- The settings app records a combination with the compositor in a capture
-- submap, so no configured bind fires on the pressed keys. A Lua config only
-- switches to submaps that hold at least one bind, and that bind has to let
-- the pressed key through so the page still sees it.
hl.define_submap("hyprstack-keyrec", function()
    hl.bind("F13", hl.dsp.no_op(), { non_consuming = true,
        description = "Shell: Shortcut recording" })
end)

-- Launcher
local launcher_default = normalise_keybind("SUPER + SUPER_L")
bind_variable("kbLauncher",
    hl.dsp.global("hyprstack:launcher"),
    function(key)
        return normalise_keybind(key) == launcher_default and release or nil
    end
)

-- Misc
bind_variable("kbSession", hl.dsp.global("hyprstack:session"))
bind_variable("kbShowSidebar", hl.dsp.global("hyprstack:sidebar"))
bind_variable("kbClearNotifs", hl.dsp.global("hyprstack:clearNotifs"), locked)
bind_variable("kbShowPanels", hl.dsp.global("hyprstack:showall"))
bind_variable("kbLock", hl.dsp.global("hyprstack:lock"))

-- Restore lock
bind_variable("kbRestoreLock", function()
    hl.dispatch(hl.dsp.exec_cmd("hyprstack shell -d"))
    hl.dispatch(hl.dsp.global("hyprstack:lock"))
end)

-- Kill/restart
bind_variable("kbShellStop", hl.dsp.exec_cmd("hyprstack-session stop"), release)
bind_variable("kbShellRestart", hl.dsp.exec_cmd("hyprstack-session restart"), release)

for i = 1, 10 do
    local key = i % 10 -- 10 maps to key 0
    create_bind(extend_keybind(vars.kbGoToWs, key), fn.wsaction("focus", "", i), nil, "Workspaces: Go to workspace " .. i)
    create_bind(extend_keybind(vars.kbMoveWinToWs, key), fn.wsaction("move", "", i), nil, "Workspaces: Move window to workspace " .. i)
    create_bind(extend_keybind(vars.kbGoToWsGroup, key), fn.wsaction("focus", "group", i), nil, "Workspaces: Go to workspace group " .. i)
    create_bind(extend_keybind(vars.kbMoveWinToWsGroup, key), fn.wsaction("move", "group", i), nil, "Workspaces: Move window to workspace group " .. i)
end

-- Go to workspace -1/+1
bind_variable("kbPrevWs", hl.dsp.focus({ workspace = "-1" }), repeating_unless_mouse)
bind_variable("kbNextWs", hl.dsp.focus({ workspace = "+1" }), repeating_unless_mouse)

-- Go to workspace group -1/+1
bind_variable("kbPrevWsGroup", hl.dsp.focus({ workspace = "-10" }), repeating_unless_mouse)
bind_variable("kbNextWsGroup", hl.dsp.focus({ workspace = "+10" }), repeating_unless_mouse)

-- Move window to workspace -1/+1
bind_variable("kbMoveWinToWsNext", hl.dsp.window.move({ workspace = "+1" }), repeating_unless_mouse)
bind_variable("kbMoveWinToWsPrev", hl.dsp.window.move({ workspace = "-1" }), repeating_unless_mouse)

-- Move window to/from special workspace
bind_variable("kbMoveWinToWsSpecial", hl.dsp.window.move({ workspace = "special:special" }))
bind_variable("kbMoveWinFromWsSpecial", hl.dsp.window.move({ workspace = "e+0" }))

-- Window groups
bind_variable("kbWindowCycleNext", hl.dsp.window.cycle_next(), repeating)
bind_variable("kbWindowCyclePrev", hl.dsp.window.cycle_next({ next = false }), repeating)
bind_variable("kbWindowGroupCycleNext", hl.dsp.group.next(), repeating)
bind_variable("kbWindowGroupCyclePrev", hl.dsp.group.prev(), repeating)
bind_variable("kbToggleGroup", hl.dsp.group.toggle())
bind_variable("kbUngroup", hl.dsp.window.move({ out_of_group = true }))
bind_variable("kbGroupLockActive", hl.dsp.group.lock())

-- Window actions
for _, dir in ipairs({ { "left", "Left" }, { "right", "Right" }, { "up", "Up" }, { "down", "Down" } }) do
    bind_variable("kbFocus" .. dir[2], hl.dsp.focus({ direction = dir[1] }))
    bind_variable("kbMoveWin" .. dir[2], hl.dsp.window.move({ direction = dir[1] }))
end

bind_variable("kbWindowDecreaseWidth", fn.resize_active_window(-10, 0), repeating)
bind_variable("kbWindowIncreaseWidth", fn.resize_active_window(10, 0), repeating)
bind_variable("kbWindowDecreaseHeight", fn.resize_active_window(0, -10), repeating)
bind_variable("kbWindowIncreaseHeight", fn.resize_active_window(0, 10), repeating)

create_bind({ vars.kbMoveWindow, "SUPER + mouse:272" }, hl.dsp.window.drag(), mouse, "Windows: Drag window")
create_bind({ vars.kbResizeWindow, "SUPER + mouse:273" }, hl.dsp.window.resize(), mouse, "Windows: Resize window")
bind_variable("kbCenterWindow", hl.dsp.window.center())
bind_variable("kbNormalizeWindow", function()
    hl.dispatch(hl.dsp.window.resize(fn.resize_by_screen(55, 70)))
    hl.dispatch(hl.dsp.window.center())
end)
bind_variable("kbWindowPip", function()
    local a = hl.get_active_window()
    if a then
        local pip = fn.move_actions(a) or {}
        if not a.floating then table.insert(pip, 1, hl.dsp.window.float()) end
        table.insert(pip, hl.dsp.window.pin({ action = "on", window = "address:" .. a.address }))

        for _, x in ipairs(pip) do
            hl.dispatch(x)
        end
    end
end)
bind_variable("kbPinWindow", hl.dsp.window.pin())
bind_variable("kbWindowFullscreen", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
bind_variable("kbWindowBorderedFullscreen", hl.dsp.window.fullscreen({ mode = "maximized" }))
bind_variable("kbToggleWindowFloating", hl.dsp.window.float())
-- The shell draws its own dialogs and menus as layer surfaces, which the
-- compositor does not count as windows and so cannot close. The shell leaves
-- a mark while it has one up; without it the key closes a window as it always
-- has, whether or not the shell is running.
local dialog_flag = os.getenv("XDG_RUNTIME_DIR") and os.getenv("HYPRLAND_INSTANCE_SIGNATURE")
    and (os.getenv("XDG_RUNTIME_DIR") .. "/hyprstack-dialogs-" .. os.getenv("HYPRLAND_INSTANCE_SIGNATURE"))

local function shell_dialog_open()
    if not dialog_flag then return false end
    local file = io.open(dialog_flag, "r")
    if not file then return false end
    local mark = file:read("*l")
    file:close()
    return mark == "1"
end

local function close_window_action()
    local dialog_release = false
    return function()
        -- A global shortcut asks Hyprland to invoke this callback again on
        -- release. Keep that release with the dialog even if it has already
        -- disappeared; checking the flag again would close the app underneath.
        if dialog_release then
            dialog_release = false
            hl.dispatch(hl.dsp.global("hyprstack:closeDialog"))
        elseif shell_dialog_open() then
            dialog_release = true
            hl.dispatch(hl.dsp.global("hyprstack:closeDialog"))
        else
            hl.dispatch(hl.dsp.window.close())
        end
    end
end

-- Each configured chord owns its press/release pair independently.
for _, key in ipairs(flatten_keybinds(vars.kbCloseWindow)) do
    create_bind(key, close_window_action(), nil, descriptions.kbCloseWindow)
end

-- Special workspace toggles
bind_variable("kbSpecialWs", fn.toggle("specialws"))
bind_variable("kbSystemMonitorWs", fn.toggle("sysmon"))
bind_variable("kbMusicWs", fn.toggle("music"))
bind_variable("kbTodoWs", fn.toggle("todo"))

-- Apps
bind_variable("kbTerminal", hl.dsp.exec_cmd(vars.terminal))
bind_variable("kbBrowser", hl.dsp.exec_cmd(vars.browser))
bind_variable("kbEditor", hl.dsp.exec_cmd(vars.editor))
bind_variable("kbFileExplorer", hl.dsp.exec_cmd(vars.fileExplorer))
bind_variable("kbAudioSettings", hl.dsp.exec_cmd(vars.audioSettings))

-- Utilities
bind_variable("kbScreenshot", hl.dsp.exec_cmd("hyprstack screenshot"), locked)
bind_variable("kbScreenshotFreeze", hl.dsp.global("hyprstack:screenshotFreeze"))
bind_variable("kbScreenshotRegion", hl.dsp.global("hyprstack:screenshot"))
bind_variable("kbRecord", hl.dsp.exec_cmd("hyprstack record"))
bind_variable("kbRecordSound", hl.dsp.exec_cmd("hyprstack record -s"))
bind_variable("kbRecordRegion", hl.dsp.exec_cmd("hyprstack record -r"))
bind_variable("kbColorPicker", hl.dsp.exec_cmd("hyprpicker -a"))

-- Brightness
bind_variable("kbBrightnessUp", hl.dsp.global("hyprstack:brightnessUp"), locked)
bind_variable("kbBrightnessDown", hl.dsp.global("hyprstack:brightnessDown"), locked)

-- Media
bind_variable("kbMediaToggle", hl.dsp.global("hyprstack:mediaToggle"), locked)
bind_variable("kbMediaNext", hl.dsp.global("hyprstack:mediaNext"), locked)
bind_variable("kbMediaPrev", hl.dsp.global("hyprstack:mediaPrev"), locked)
bind_variable("kbMediaStop", hl.dsp.global("hyprstack:mediaStop"), locked)

-- Volume
bind_variable("kbVolumeMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), locked)
bind_variable("kbMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), locked)
bind_variable("kbVolumeUp",
    hl.dsp.exec_cmd(
        "wpctl set-mute @DEFAULT_AUDIO_SINK@ 0; wpctl set-volume -l " ..
        (vars.volumeMax / 100) .. " @DEFAULT_AUDIO_SINK@ " .. vars.volumeStep .. "%+"
    ),
    locked_repeating
)
bind_variable("kbVolumeDown",
    hl.dsp.exec_cmd(
        "wpctl set-mute @DEFAULT_AUDIO_SINK@ 0; wpctl set-volume @DEFAULT_AUDIO_SINK@ " .. vars.volumeStep .. "%-"
    ),
    locked_repeating
)

-- Sleep
bind_variable("kbSleep", hl.dsp.exec_cmd(vars.sleepGestureCmd), locked)

-- Clipboard and emoji picker
bind_variable("kbClipboard", hl.dsp.exec_cmd("hyprstack clipboard"))
bind_variable("kbEmoji", hl.dsp.exec_cmd("hyprstack emoji"))
bind_variable("kbClipboardPasteLatest",
    hl.dsp.exec_cmd('sleep 0.5s && ydotool type -d 1 "$(cliphist list | head -1 | cliphist decode)"'),
    locked
)

-- Shortcuts the user added in the settings app. An entry with no command
-- is still being edited and binds nothing.
for _, shortcut in ipairs(type(vars.kbCustom) == "table" and vars.kbCustom or {}) do
    if type(shortcut) == "table" then
        local command = type(shortcut.command) == "string" and shortcut.command or ""
        if command:match("%S") then
            local description = type(shortcut.description) == "string" and shortcut.description:match("%S")
                and shortcut.description or "Custom: " .. command
            create_bind(shortcut.keys, hl.dsp.exec_cmd(command), nil, description)
        end
    end
end
