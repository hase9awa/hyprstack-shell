#pragma once

#include <qstring.h>
#include <qvariantlist.h>

#include "settings/objectnode.hpp"
#include "common.hpp"

namespace hyprstack::config {

using Qt::StringLiterals::operator""_s;

class UtilitiesToasts : public settings::ObjectNode {
    CONFIG_NODE(UtilitiesToasts, settings::ObjectNode)

    CONFIG_PROPERTY(QString, fullscreen, u"off"_s)
    CONFIG_PROPERTY(bool, configLoaded, true)
    CONFIG_PROPERTY(bool, chargingChanged, true)
    CONFIG_PROPERTY(bool, gameModeChanged, true)
    CONFIG_PROPERTY(bool, dndChanged, true)
    CONFIG_PROPERTY(bool, audioOutputChanged, true)
    CONFIG_PROPERTY(bool, audioInputChanged, true)
    CONFIG_PROPERTY(bool, capsLockChanged, true)
    CONFIG_PROPERTY(bool, numLockChanged, true)
    CONFIG_PROPERTY(bool, kbLayoutChanged, true)
    CONFIG_PROPERTY(bool, kbLimit, true)
    CONFIG_PROPERTY(bool, vpnChanged, true)
    CONFIG_PROPERTY(bool, networkChanged, true)
    CONFIG_PROPERTY(bool, networkProgress, true)
    CONFIG_PROPERTY(bool, nowPlaying, false)
};

class UtilitiesVpnProvider : public settings::ObjectNode {
    CONFIG_NODE(UtilitiesVpnProvider, settings::ObjectNode)

    CONFIG_PROPERTY(QString, id, {})
    CONFIG_PROPERTY(QString, name, {})
    CONFIG_PROPERTY(QString, displayName, {})
    CONFIG_PROPERTY(QString, interface, {})
    CONFIG_PROPERTY(QStringList, connectCmd, {})
    CONFIG_PROPERTY(QStringList, disconnectCmd, {})
};
CONFIG_LIST_TYPE(UtilitiesVpnProvider, UtilitiesVpnProviderList)

class UtilitiesVpn : public settings::ObjectNode {
    CONFIG_NODE(UtilitiesVpn, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, false)
    CONFIG_LIST(UtilitiesVpnProviderList, provider, {})
    CONFIG_PROPERTY(QString, selectedProvider, {})
};

class UtilitiesCards : public settings::ObjectNode {
    CONFIG_NODE(UtilitiesCards, settings::ObjectNode)

    CONFIG_PROPERTY(bool, keepAwake, true)
    CONFIG_PROPERTY(bool, recorder, true)
    CONFIG_PROPERTY(bool, quickToggles, true)
};

class UtilitiesGameModeRule : public settings::ObjectNode {
    CONFIG_NODE(UtilitiesGameModeRule, settings::ObjectNode)

    CONFIG_PROPERTY(QString, pattern, {})
};
CONFIG_LIST_TYPE(UtilitiesGameModeRule, UtilitiesGameModeRuleList)

class UtilitiesGameMode : public settings::ObjectNode {
    CONFIG_NODE(UtilitiesGameMode, settings::ObjectNode)

    // What to apply while game mode is on (defaults keep the historic behaviour)
    CONFIG_PROPERTY(bool, animations, true)
    CONFIG_PROPERTY(bool, blur, true)
    CONFIG_PROPERTY(bool, shadows, true)
    CONFIG_PROPERTY(bool, gaps, true)
    CONFIG_PROPERTY(bool, rounding, true)
    CONFIG_PROPERTY(bool, wobble, true)
    CONFIG_PROPERTY(bool, motionBlur, true)
    CONFIG_PROPERTY(bool, wallpaper, true)
    CONFIG_PROPERTY(bool, tearing, true)

    // Auto-enable rules
    CONFIG_PROPERTY(bool, autoFullscreen, false)
    CONFIG_PROPERTY(bool, autoToast, false)
    CONFIG_LIST(UtilitiesGameModeRuleList, rules, {})
};

class UtilitiesPppoeProfile : public settings::ObjectNode {
    CONFIG_NODE(UtilitiesPppoeProfile, settings::ObjectNode)

    CONFIG_PROPERTY(QString, name, {})
    CONFIG_PROPERTY(bool, reconnect, true)
    CONFIG_PROPERTY(int, reconnectAttempts, 3)
    CONFIG_PROPERTY(int, reconnectInterval, 15)
};
CONFIG_LIST_TYPE(UtilitiesPppoeProfile, UtilitiesPppoeProfileList)

class UtilitiesNetwork : public settings::ObjectNode {
    CONFIG_NODE(UtilitiesNetwork, settings::ObjectNode)

    // Per-PPPoE-profile behaviour, keyed by the NetworkManager connection name.
    CONFIG_LIST(UtilitiesPppoeProfileList, pppoeProfile, {})
};

class UtilitiesConfig : public settings::ObjectNode {
    CONFIG_NODE(UtilitiesConfig, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, true)
    CONFIG_PROPERTY(int, maxToasts, 4)
    CONFIG_SUBOBJECT(UtilitiesCards, cards)
    CONFIG_SUBOBJECT(UtilitiesGameMode, gameMode)
    CONFIG_GLOBAL_SUBOBJECT(UtilitiesToasts, toasts)
    CONFIG_GLOBAL_SUBOBJECT(UtilitiesVpn, vpn)
    CONFIG_GLOBAL_SUBOBJECT(UtilitiesNetwork, network)
    CONFIG_LIST(EntryList, quickToggles,
        DEFAULT_ARG({
            LIST_ENTRY(wifi, true),
            LIST_ENTRY(bluetooth, true),
            LIST_ENTRY(mic, true),
            LIST_ENTRY(settings, true),
            LIST_ENTRY(gameMode, true),
            LIST_ENTRY(dnd, true),
            LIST_ENTRY(vpn, false),
        }))
};

} // namespace hyprstack::config
