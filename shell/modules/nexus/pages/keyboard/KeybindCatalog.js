.pragma library

// The shortcuts the settings app can re-bind, in the order they are shown.
// `action` and `category` must match the description the shell gives the
// bind in `hyprctl -j binds` (keybinds.lua or layouts.lua), `keys` is the
// variables.lua default shown until the compositor answers, `prefix` (a
// string or a list) claims a whole family of runtime descriptions (the
// workspace number binds) and `modifier` marks the ids that are a modifier
// only, the key being the workspace number.
const entries = [
    // Shell
    { id: "kbLauncher", category: "Shell", action: "Open launcher", keys: ["SUPER + SUPER_L"], modifier: true, suffixKey: "SUPER_L" },
    { id: "kbShowSidebar", category: "Shell", action: "Open notification centre", keys: ["SUPER + N"] },
    { id: "kbClearNotifs", category: "Shell", action: "Clear notifications", keys: ["CTRL + ALT + C"] },
    { id: "kbShowPanels", category: "Shell", action: "Show or hide panels", keys: ["SUPER + ALT + K"] },
    { id: "kbDashboard", category: "Shell", action: "Open dashboard", keys: ["SUPER + SUPER_L"], modifier: true, suffixKey: "SUPER_L" },
    { id: "kbOverview", category: "Shell", action: "Open overview", keys: ["SUPER + O"] },

    // Applications
    { id: "kbTerminal", category: "Applications", action: "Open terminal", keys: ["SUPER + Return"] },
    { id: "kbBrowser", category: "Applications", action: "Open browser", keys: ["SUPER + W"] },
    { id: "kbEditor", category: "Applications", action: "Open editor", keys: ["SUPER + C"] },
    { id: "kbFileExplorer", category: "Applications", action: "Open file manager", keys: ["SUPER + E"] },
    { id: "kbAudioSettings", category: "Applications", action: "Open audio settings", keys: ["CTRL + ALT + V"] },

    // Windows
    { id: "kbWindowCycleNext", category: "Windows", action: "Next window", keys: ["ALT + TAB"] },
    { id: "kbWindowCyclePrev", category: "Windows", action: "Previous window", keys: ["SHIFT + ALT + TAB"] },
    { id: "kbWindowGroupCycleNext", category: "Windows", action: "Next window in group", keys: ["CTRL + ALT + TAB"] },
    { id: "kbWindowGroupCyclePrev", category: "Windows", action: "Previous window in group", keys: ["CTRL + SHIFT + ALT + TAB"] },
    { id: "kbSwitcherAccept", category: "Windows", action: "Activate selected window", keys: ["Return"] },
    { id: "kbSwitcherCancel", category: "Windows", action: "Cancel window switching", keys: ["Escape"] },
    { id: "kbToggleGroup", category: "Windows", action: "Toggle window group", keys: ["SUPER + Comma"] },
    { id: "kbUngroup", category: "Windows", action: "Remove window from group", keys: ["SUPER + U"] },
    { id: "kbGroupLockActive", category: "Windows", action: "Lock window group", keys: ["SUPER + SHIFT + Comma"] },
    { id: "kbWindowDecreaseWidth", category: "Windows", action: "Decrease window width", keys: ["SUPER + Minus", "SUPER + ALT + Left"] },
    { id: "kbWindowIncreaseWidth", category: "Windows", action: "Increase window width", keys: ["SUPER + Equal", "SUPER + ALT + Right"] },
    { id: "kbWindowDecreaseHeight", category: "Windows", action: "Decrease window height", keys: ["SUPER + SHIFT + Minus", "SUPER + ALT + Up"] },
    { id: "kbWindowIncreaseHeight", category: "Windows", action: "Increase window height", keys: ["SUPER + SHIFT + Equal", "SUPER + ALT + Down"] },
    { id: "kbFocusLeft", category: "Windows", action: "Focus left", keys: ["SUPER + left"] },
    { id: "kbFocusRight", category: "Windows", action: "Focus right", keys: ["SUPER + right"] },
    { id: "kbFocusUp", category: "Windows", action: "Focus up", keys: ["SUPER + up"] },
    { id: "kbFocusDown", category: "Windows", action: "Focus down", keys: ["SUPER + down"] },
    { id: "kbMoveWinLeft", category: "Windows", action: "Move window left", keys: ["SUPER + SHIFT + left"] },
    { id: "kbMoveWinRight", category: "Windows", action: "Move window right", keys: ["SUPER + SHIFT + right"] },
    { id: "kbMoveWinUp", category: "Windows", action: "Move window up", keys: ["SUPER + SHIFT + up"] },
    { id: "kbMoveWinDown", category: "Windows", action: "Move window down", keys: ["SUPER + SHIFT + down"] },
    { id: "kbMoveWinToMonitorLeft", category: "Windows", action: "Move window to monitor left", keys: ["SUPER + SHIFT + Left"] },
    { id: "kbMoveWinToMonitorRight", category: "Windows", action: "Move window to monitor right", keys: ["SUPER + SHIFT + Right"] },
    { id: "kbMoveWinToMonitorUp", category: "Windows", action: "Move window to monitor up", keys: ["SUPER + SHIFT + Up"] },
    { id: "kbMoveWinToMonitorDown", category: "Windows", action: "Move window to monitor down", keys: ["SUPER + SHIFT + Down"] },
    { id: "kbCenterWindow", category: "Windows", action: "Centre window", keys: ["CTRL + SUPER + Backslash"] },
    { id: "kbNormalizeWindow", category: "Windows", action: "Restore window size", keys: ["CTRL + SUPER + ALT + Backslash"] },
    { id: "kbWindowPip", category: "Windows", action: "Picture in picture", keys: ["SUPER + ALT + Backslash"] },
    { id: "kbPinWindow", category: "Windows", action: "Pin window", keys: ["SUPER + P"] },
    { id: "kbWindowFullscreen", category: "Windows", action: "Toggle fullscreen", keys: ["SUPER + F"] },
    { id: "kbWindowBorderedFullscreen", category: "Windows", action: "Toggle maximized", keys: ["SUPER + ALT + F"] },
    { id: "kbToggleWindowFloating", category: "Windows", action: "Toggle floating", keys: ["SUPER + ALT + Space"] },
    { id: "kbCloseWindow", category: "Windows", action: "Close window", keys: ["SUPER + Q"] },
    { id: "kbMoveWindow", category: "Windows", action: "Drag window", keys: ["SUPER + Z"], mouse: true },
    { id: "kbResizeWindow", category: "Windows", action: "Resize window", keys: ["SUPER + X"], mouse: true },
    { id: "kbSwapColumnLeft", category: "Windows", action: "Swap column left", keys: ["SUPER + SHIFT + H"] },
    { id: "kbSwapColumnRight", category: "Windows", action: "Swap column right", keys: ["SUPER + SHIFT + L"] },
    { id: "kbToggleColumnWidth", category: "Windows", action: "Toggle column width", keys: ["SUPER + CTRL + F"] },
    { id: "kbToggleScrolling", category: "Windows", action: "Toggle scrolling or stacking", keys: ["SUPER + CTRL + SHIFT + M"] },
    { id: "kbToggleGaps", category: "Windows", action: "Toggle window gaps", keys: ["SUPER + G"] },

    // Workspaces. The four modifier ids come first so their prefix cannot
    // claim the numbered binds of the group variants.
    { id: "kbGoToWsGroup", category: "Workspaces", action: "Go to workspace group", prefix: "Go to workspace group", keys: ["CTRL + SUPER"], modifier: true },
    { id: "kbMoveWinToWsGroup", category: "Workspaces", action: "Move window to workspace group", prefix: "Move window to workspace group", keys: ["CTRL + SUPER + ALT"], modifier: true },
    { id: "kbGoToWs", category: "Workspaces", action: "Go to workspace", prefix: "Go to workspace", keys: ["SUPER"], modifier: true },
    { id: "kbMoveWinToWs", category: "Workspaces", action: "Move window to workspace", prefix: ["Move window to workspace", "Move and follow window to workspace"], keys: ["SUPER + ALT"], modifier: true },
    { id: "kbPrevWs", category: "Workspaces", action: "Previous workspace", keys: ["SUPER + mouse_up", "CTRL + SUPER + Left", "SUPER + Page_Up"] },
    { id: "kbNextWs", category: "Workspaces", action: "Next workspace", keys: ["SUPER + mouse_down", "CTRL + SUPER + Right", "SUPER + Page_Down"] },
    { id: "kbPrevWsGroup", category: "Workspaces", action: "Previous workspace group", keys: ["CTRL + SUPER + mouse_up"] },
    { id: "kbNextWsGroup", category: "Workspaces", action: "Next workspace group", keys: ["CTRL + SUPER + mouse_down"] },
    { id: "kbPrevColumn", category: "Workspaces", action: "Previous column", keys: ["SUPER + H"] },
    { id: "kbNextColumn", category: "Workspaces", action: "Next column", keys: ["SUPER + L"] },
    { id: "kbMoveWinToWsNext", category: "Workspaces", action: "Move window to next workspace", keys: ["SUPER + ALT + mouse_down", "SUPER + ALT + Page_Down", "CTRL + SUPER + SHIFT + Right"] },
    { id: "kbMoveWinToWsPrev", category: "Workspaces", action: "Move window to previous workspace", keys: ["SUPER + ALT + mouse_up", "SUPER + ALT + Page_Up", "CTRL + SUPER + SHIFT + Left"] },
    { id: "kbMoveWinToWsSpecial", category: "Workspaces", action: "Move window to special workspace", keys: ["SUPER + ALT + S", "CTRL + SUPER + SHIFT + Up"] },
    { id: "kbMoveWinFromWsSpecial", category: "Workspaces", action: "Return window from special workspace", keys: ["CTRL + SUPER + SHIFT + Down"] },
    { id: "kbSpecialWs", category: "Workspaces", action: "Toggle special workspace", keys: ["SUPER + S"] },
    { id: "kbSystemMonitorWs", category: "Workspaces", action: "Toggle system monitor workspace", keys: ["CTRL + SHIFT + Escape"] },
    { id: "kbMusicWs", category: "Workspaces", action: "Toggle music workspace", keys: ["SUPER + M"] },
    { id: "kbTodoWs", category: "Workspaces", action: "Toggle todo workspace", keys: ["SUPER + R"] },

    // Capture
    { id: "kbScreenshot", category: "Capture", action: "Screenshot current monitor", keys: ["Print"] },
    { id: "kbScreenshotFreeze", category: "Capture", action: "Screenshot frozen region", keys: ["SUPER + SHIFT + S"] },
    { id: "kbScreenshotRegion", category: "Capture", action: "Screenshot region", keys: ["SUPER + SHIFT + ALT + S"] },
    { id: "kbRecord", category: "Capture", action: "Start or stop recording", keys: ["CTRL + ALT + R"] },
    { id: "kbRecordSound", category: "Capture", action: "Record with audio", keys: ["SUPER + ALT + R"] },
    { id: "kbRecordRegion", category: "Capture", action: "Record region", keys: ["SUPER + SHIFT + ALT + R"] },
    { id: "kbColorPicker", category: "Capture", action: "Pick colour", keys: ["SUPER + SHIFT + C"] },

    // Clipboard
    { id: "kbClipboard", category: "Clipboard", action: "Open clipboard history", keys: ["SUPER + V"] },
    { id: "kbClipboardPasteLatest", category: "Clipboard", action: "Paste latest entry", keys: ["CTRL + SHIFT + ALT + V"] },
    { id: "kbEmoji", category: "Clipboard", action: "Open emoji picker", keys: ["SUPER + Period"] },

    // Media
    { id: "kbMediaToggle", category: "Media", action: "Play or pause media", keys: ["CTRL + SUPER + Space", "XF86AudioPlay", "XF86AudioPause"] },
    { id: "kbMediaNext", category: "Media", action: "Next media track", keys: ["CTRL + SUPER + Equal", "XF86AudioNext"] },
    { id: "kbMediaPrev", category: "Media", action: "Previous media track", keys: ["CTRL + SUPER + Minus", "XF86AudioPrev"] },
    { id: "kbMediaStop", category: "Media", action: "Stop media", keys: ["CTRL + SUPER + Backspace", "XF86AudioStop"] },
    { id: "kbVolumeMute", category: "Media", action: "Mute audio", keys: ["SUPER + SHIFT + M", "XF86AudioMute"] },
    { id: "kbVolumeUp", category: "Media", action: "Increase volume", keys: ["XF86AudioRaiseVolume"] },
    { id: "kbVolumeDown", category: "Media", action: "Decrease volume", keys: ["XF86AudioLowerVolume"] },
    { id: "kbMicMute", category: "Media", action: "Mute microphone", keys: ["XF86AudioMicMute"] },
    { id: "kbBrightnessUp", category: "Media", action: "Increase brightness", keys: ["XF86MonBrightnessUp"] },
    { id: "kbBrightnessDown", category: "Media", action: "Decrease brightness", keys: ["XF86MonBrightnessDown"] },

    // Session
    { id: "kbSession", category: "Session", action: "Open session menu", keys: ["CTRL + ALT + Delete"] },
    { id: "kbLock", category: "Session", action: "Lock screen", keys: ["CTRL + SUPER + L"] },
    { id: "kbRestoreLock", category: "Session", action: "Restore lock screen", keys: ["SUPER + ALT + L"] },
    { id: "kbSleep", category: "Session", action: "Suspend", keys: ["SUPER + SHIFT + L"] },
    { id: "kbShellStop", category: "Session", action: "Stop shell", keys: ["CTRL + SUPER + SHIFT + R"] },
    { id: "kbShellRestart", category: "Session", action: "Restart shell", keys: ["CTRL + SUPER + ALT + R"] },
];

// The order categories are grouped in, matching Keybinds.js.
const categoryOrder = ["Shell", "Applications", "Windows", "Workspaces", "Capture", "Clipboard", "Media", "Session", "Custom"];
