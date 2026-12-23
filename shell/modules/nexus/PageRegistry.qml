pragma Singleton

import QtQuick
import Hyprstack.I18n

QtObject {
    id: root

    readonly property list<var> pages: [
        // Appearance
        {
            pageId: "appearance",
            label: Tr.tr("Wallpaper & style"),
            icon: "palette",
            description: Tr.tr("Wallpaper, fonts, colours"),
            category: "appearance"
        },

        // Connectivity
        {
            pageId: "displays",
            label: Tr.tr("Displays"),
            icon: "monitor",
            description: Tr.tr("Resolution, scale, arrangement"),
            category: "connectivity"
        },
        {
            pageId: "network",
            label: Tr.tr("Network"),
            icon: "wifi",
            description: Tr.tr("Wi-Fi, ethernet, VPN"),
            category: "connectivity"
        },
        {
            pageId: "bluetooth",
            label: Tr.tr("Connected devices"),
            icon: "devices_other",
            description: Tr.tr("Bluetooth, pairing"),
            category: "connectivity",
            noFill: true
        },
        {
            pageId: "audio",
            label: Tr.tr("Audio"),
            icon: "volume_up",
            description: Tr.tr("App volumes, sound devices"),
            category: "connectivity"
        },

        // Shell
        {
            pageId: "panels",
            label: Tr.tr("Panels"),
            icon: "dock_to_bottom",
            description: Tr.tr("Dashboard, taskbar, launcher, sidebar"),
            category: "shell"
        },
        {
            pageId: "apps",
            label: Tr.tr("Apps"),
            icon: "apps",
            description: Tr.tr("Default apps, favourites, hidden apps"),
            category: "shell"
        },
        {
            pageId: "services",
            label: Tr.tr("Services"),
            icon: "build",
            description: Tr.tr("Poll intervals, lyrics backend"),
            category: "shell"
        },
        {
            pageId: "language",
            label: Tr.tr("Language & region"),
            icon: "globe",
            description: Tr.tr("UI language, weather location, display units"),
            category: "shell"
        },

        {
            pageId: "keybinds",
            label: Tr.tr("Keyboard shortcuts"),
            icon: "keyboard",
            description: Tr.tr("Current key bindings and mouse gestures"),
            category: "shell"
        },
        {
            pageId: "power",
            label: Tr.tr("Power & security"),
            icon: "power",
            description: Tr.tr("Sleep, lock screen, battery"),
            category: "shell"
        },
        {
            pageId: "gamemode",
            label: Tr.tr("Game mode"),
            icon: "gamepad",
            description: Tr.tr("Effects, tearing, auto-enable"),
            category: "shell"
        },
        {
            pageId: "pointer",
            label: Tr.tr("Mouse & pointer"),
            icon: "mouse",
            description: Tr.tr("Pointer speed, scrolling, cursor"),
            category: "shell"
        },

        // About
        {
            pageId: "about",
            label: Tr.tr("About"),
            icon: "info",
            description: Tr.tr("System information, credits"),
            category: "about"
        },
        {
            pageId: "updates",
            label: Tr.tr("Updates"),
            icon: "system_update",
            description: Tr.tr("Check for releases and update Hyprstack"),
            category: "about"
        },
    ]

    function indexOf(pageId: string): int {
        for (let i = 0; i < pages.length; ++i)
            if (pages[i].pageId === pageId)
                return i;
        return -1;
    }
}
