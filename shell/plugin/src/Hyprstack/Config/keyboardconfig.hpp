#pragma once

#include <qstring.h>
#include <qstringlist.h>

#include "settings/objectnode.hpp"
#include "common.hpp"
#include "enums.hpp"

namespace hyprstack::config {

using Qt::StringLiterals::operator""_s;

// One re-bound shortcut: the catalogue id of the action and the combos it
// has now. An id that is not listed keeps whatever variables.lua says, and
// an id listed with no combos at all is explicitly unbound.
class KeybindOverride : public settings::ObjectNode {
    CONFIG_NODE(KeybindOverride, settings::ObjectNode)

    CONFIG_PROPERTY(QString, id, {})
    CONFIG_PROPERTY(QStringList, keys, {})
};
CONFIG_LIST_TYPE(KeybindOverride, KeybindOverrideList)

// A user defined shortcut: a combo that runs a command of their choosing.
class KeyboardShortcut : public settings::ObjectNode {
    CONFIG_NODE(KeyboardShortcut, settings::ObjectNode)

    CONFIG_PROPERTY(QStringList, keys, {})
    CONFIG_PROPERTY(QString, command, {})
    CONFIG_PROPERTY(QString, description, {})
};
CONFIG_LIST_TYPE(KeyboardShortcut, KeyboardShortcutList)

// Keyboard layouts, typing behaviour and shortcut overrides. Every default
// is a sentinel for "inherit": an untouched setting is never written to
// shell.json and never applied, so hypr-vars.lua and the Hyprland config
// keep owning it until the user moves the matching control.
class KeyboardConfig : public settings::ObjectNode {
    CONFIG_NODE(KeyboardConfig, settings::ObjectNode)

    // Layouts. kbLayout is a comma separated list ("us,ru"), kbOptions the
    // layout switching combo; the literal "none" means "explicitly no
    // switcher", which is why the empty default can stay "inherit".
    CONFIG_PROPERTY(QString, kbLayout, {})
    CONFIG_PROPERTY(QString, kbOptions, {})
    CONFIG_ENUM_PROPERTY(KeyTriState, numlock, KeyTriState::Inherit)

    // Typing. -1 means inherit, otherwise milliseconds and keys per second.
    CONFIG_PROPERTY(int, repeatDelay, -1)
    CONFIG_PROPERTY(int, repeatRate, -1)

    // Shortcuts
    CONFIG_LIST(KeybindOverrideList, binds, {})
    CONFIG_LIST(KeyboardShortcutList, shortcuts, {})
};

} // namespace hyprstack::config
