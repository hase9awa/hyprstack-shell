local scheme = require("scheme.current")
local outline = scheme.outline or "808080"
local grey = math.floor((tonumber(outline:sub(1, 2), 16) or 128) * 0.2126
    + (tonumber(outline:sub(3, 4), 16) or 128) * 0.7152
    + (tonumber(outline:sub(5, 6), 16) or 128) * 0.0722 + 0.5)

return {
    ------------------
    ---- HYPRLAND ----
    ------------------

    -- Apps
    terminal                   = "kitty",
    browser                    = "firefox",
    editor                     = "xdg-open",
    fileExplorer               = 'xdg-open "$HOME"',
    audioSettings              = "pavucontrol",

    -- Touchpad
    touchpadDisableTyping      = true,
    touchpadScrollFactor       = 0.3,
    gestureFingers             = 3,
    workspaceSwipeFingers      = 3,
    gestureFingersMore         = 4,
    -- The shell flips these when the user disables a gesture, so
    -- layouts.lua and gestures.lua skip its unset/add instead of erroring
    -- on a registration that no longer exists.
    gestureScrollEnabled       = true,
    gestureWorkspaceEnabled    = true,

    -- Blur
    blurEnabled                = false,
    blurSpecialWs              = false,
    blurPopups                 = true,
    blurInputMethods           = true,
    blurSize                   = 8,
    blurPasses                 = 2,
    blurXray                   = false,

    -- Shadow
    shadowEnabled              = true,
    shadowRange                = 18,
    shadowRenderPower          = 3,
    shadowColour               = "rgba(00000059)",
    shadowInactiveColour       = "rgba(00000059)",

    -- Gaps
    workspaceGaps              = 20,
    windowGapsIn               = 5,
    windowGapsOut              = 10,

    -- Window styling
    windowOpacity              = 1,
    windowRounding             = 15,
    windowRoundingPower        = 2,
    windowBorderSize           = 1,
    activeWindowBorderColour   = "rgba(" .. scheme.primary .. "e6)",
    inactiveWindowBorderColour = string.format("rgba(%02x%02x%02xff)", grey, grey, grey),

    -- Misc
    volumeStep                 = 10,
    volumeMax                  = 100,
    cursorTheme                = "Adwaita",
    cursorSize                 = 24,
    sleepGestureCmd            = "systemctl suspend",

    ------------------
    ---- KEYBINDS ----
    ------------------

    -- Layouts and typing (hyprland/input.lua). kbOptions uses the literal
    -- "none" for "no layout switcher" so an unset value can stay empty.
    kbLayout                     = "us,ru",
    kbOptions                    = "grp:alt_shift_toggle",
    kbNumlock                    = false,
    kbRepeatDelay                = 250,
    kbRepeatRate                 = 35,

    -- Modifier only, the actual binds will be mod + 0-9. These should be strings and not arrays.
    kbGoToWs                   = "SUPER",
    kbGoToWsGroup              = "CTRL + SUPER",
    kbMoveWinToWs              = "SUPER + ALT",
    kbMoveWinToWsGroup         = "CTRL + SUPER + ALT",

    -- All the following binds can be either an array of binds to bind multiple keys, or a single string.

    -- Workspaces
    kbMoveWinToWsSpecial       = { "SUPER + ALT + S", "CTRL + SUPER + SHIFT + Up" },
    kbMoveWinFromWsSpecial     = "CTRL + SUPER + SHIFT + Down",
    kbMoveWinToWsNext          = { "SUPER + ALT + mouse_down", "SUPER + ALT + Page_Down", "CTRL + SUPER + SHIFT + Right" },
    kbMoveWinToWsPrev          = { "SUPER + ALT + mouse_up", "SUPER + ALT + Page_Up", "CTRL + SUPER + SHIFT + Left" },
    kbNextWs                   = { "SUPER + mouse_down", "CTRL + SUPER + Right", "SUPER + Page_Down" },
    kbPrevWs                   = { "SUPER + mouse_up", "CTRL + SUPER + Left", "SUPER + Page_Up" },
    kbNextWsGroup              = "CTRL + SUPER + mouse_down",
    kbPrevWsGroup              = "CTRL + SUPER + mouse_up",

    -- Window Group
    kbWindowCycleNext          = "ALT + TAB",
    kbWindowCyclePrev          = "SHIFT + ALT + TAB",
    kbWindowGroupCycleNext     = "CTRL + ALT + TAB",
    kbWindowGroupCyclePrev     = "CTRL + SHIFT + ALT + TAB",
    kbUngroup                  = "SUPER + U",
    kbToggleGroup              = "SUPER + Comma",
    kbGroupLockActive          = "SUPER + SHIFT + Comma",

    -- Window Actions
    kbWindowDecreaseWidth      = { "SUPER + Minus", "SUPER + ALT + Left" },
    kbWindowIncreaseWidth      = { "SUPER + Equal", "SUPER + ALT + Right" },
    kbWindowDecreaseHeight     = { "SUPER + SHIFT + Minus", "SUPER + ALT + Up" },
    kbWindowIncreaseHeight     = { "SUPER + SHIFT + Equal", "SUPER + ALT + Down" },

    kbMoveWindow               = "SUPER + Z",
    kbResizeWindow             = "SUPER + X",

    -- Focus and move in a direction
    kbFocusLeft                = "SUPER + left",
    kbFocusRight               = "SUPER + right",
    kbFocusUp                  = "SUPER + up",
    kbFocusDown                = "SUPER + down",
    kbMoveWinLeft              = "SUPER + SHIFT + left",
    kbMoveWinRight             = "SUPER + SHIFT + right",
    kbMoveWinUp                = "SUPER + SHIFT + up",
    kbMoveWinDown              = "SUPER + SHIFT + down",

    kbCenterWindow             = "CTRL + SUPER + Backslash",
    kbNormalizeWindow          = "CTRL + SUPER + ALT + Backslash",
    kbWindowPip                = "SUPER + ALT + Backslash",
    kbPinWindow                = "SUPER + P",
    kbWindowFullscreen         = "SUPER + F",
    kbWindowBorderedFullscreen = "SUPER + ALT + F",
    kbToggleWindowFloating     = "SUPER + ALT + Space",
    kbCloseWindow              = "SUPER + Q",

    -- Special workspaces toggles
    kbSpecialWs                = "SUPER + S",
    kbSystemMonitorWs          = "CTRL + SHIFT + Escape",
    kbMusicWs                  = "SUPER + M",
    kbTodoWs                   = "SUPER + R",

    -- Apps
    kbTerminal                 = "SUPER + Return",
    kbBrowser                  = "SUPER + W",
    kbEditor                   = "SUPER + C",
    kbFileExplorer             = "SUPER + E",
    kbAudioSettings            = "CTRL + ALT + V",

    -- Utilities
    kbScreenshot               = "Print",
    kbScreenshotFreeze         = "SUPER + SHIFT + S",
    kbScreenshotRegion         = "SUPER + SHIFT + ALT + S",
    kbRecord                   = "CTRL + ALT + R",
    kbRecordSound              = "SUPER + ALT + R",
    kbRecordRegion             = "SUPER + SHIFT + ALT + R",
    kbColorPicker              = "SUPER + SHIFT + C",

    -- Media. The XF86 keys ride along with the regular combos so an override
    -- of the variable decides both.
    kbMediaToggle              = { "CTRL + SUPER + Space", "XF86AudioPlay", "XF86AudioPause" },
    kbMediaNext                = { "CTRL + SUPER + Equal", "XF86AudioNext" },
    kbMediaPrev                = { "CTRL + SUPER + Minus", "XF86AudioPrev" },
    kbMediaStop                = { "CTRL + SUPER + Backspace", "XF86AudioStop" },
    kbVolumeMute               = { "SUPER + SHIFT + M", "XF86AudioMute" },
    kbVolumeUp                 = "XF86AudioRaiseVolume",
    kbVolumeDown               = "XF86AudioLowerVolume",
    kbMicMute                  = "XF86AudioMicMute",
    kbBrightnessUp             = "XF86MonBrightnessUp",
    kbBrightnessDown           = "XF86MonBrightnessDown",

    -- Shell lifecycle
    kbShellStop                = "CTRL + SUPER + SHIFT + R",
    kbShellRestart             = "CTRL + SUPER + ALT + R",

    -- Shortcuts that layouts.lua binds directly. They used to be hardcoded
    -- there, which made them read-only in the settings app.
    kbDashboard                = "SUPER + SUPER_L",
    kbOverview                 = "SUPER + O",
    kbToggleGaps               = "SUPER + G",
    kbToggleColumnWidth        = "SUPER + CTRL + F",
    kbToggleScrolling          = "SUPER + CTRL + SHIFT + M",
    kbSwapColumnLeft           = "SUPER + SHIFT + H",
    kbSwapColumnRight          = "SUPER + SHIFT + L",
    kbPrevColumn               = "SUPER + H",
    kbNextColumn               = "SUPER + L",
    kbMoveWinToMonitorLeft     = "SUPER + SHIFT + Left",
    kbMoveWinToMonitorRight    = "SUPER + SHIFT + Right",
    kbMoveWinToMonitorUp       = "SUPER + SHIFT + Up",
    kbMoveWinToMonitorDown     = "SUPER + SHIFT + Down",
    kbSwitcherAccept           = "Return",
    kbSwitcherCancel           = "Escape",

    -- Misc
    kbLauncher                 = "SUPER + SUPER_L",
    kbSession                  = "CTRL + ALT + Delete",
    kbShowSidebar              = "SUPER + N",
    kbClearNotifs              = "CTRL + ALT + C",
    kbShowPanels               = "SUPER + ALT + K",
    kbLock                     = "CTRL + SUPER + L",
    kbRestoreLock              = "SUPER + ALT + L",
    kbSleep                    = "SUPER + SHIFT + L",

    -- Clipboard and emoji picker
    kbClipboard                = "SUPER + V",
    kbClipboardPasteLatest     = "CTRL + SHIFT + ALT + V",
    kbEmoji                    = "SUPER + Period",

    -- Shortcuts the user adds in the settings app: a list of
    -- { keys = {...}, command = "...", description = "..." } entries.
    kbCustom                   = {},
}
