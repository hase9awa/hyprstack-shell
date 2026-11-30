#pragma once

#include <qstring.h>

#include "settings/objectnode.hpp"
#include "common.hpp"

namespace hyprstack::config {

class DisplayConfig : public settings::ObjectNode {
    CONFIG_NODE(DisplayConfig, settings::ObjectNode)

    // Written by the Displays settings page; hypr-user.lua turns managed
    // records into hl.monitor rules when Hyprland starts.
    CONFIG_PROPERTY(bool, managed, false)
    // Persist priorities for settings the user edited in the shell.
    CONFIG_PROPERTY(QStringList, overrides, {})
    CONFIG_PROPERTY(QString, description, {})
    CONFIG_PROPERTY(bool, disabled, false)
    CONFIG_PROPERTY(QString, mode, {}) // "1920x1080@75"; empty = preferred
    CONFIG_PROPERTY(bool, autoPosition, true)
    CONFIG_PROPERTY(int, x, 0)
    CONFIG_PROPERTY(int, y, 0)
    CONFIG_PROPERTY(qreal, scale, 0) // 0 = auto
    CONFIG_PROPERTY(int, transform, 0)
    CONFIG_PROPERTY(bool, hdr, false)
    // Adaptive sync as written into the monitor rule: -1 = not set (keeps the
    // compositor default), 0 = off, 1 = always, 2 = fullscreen only.
    CONFIG_PROPERTY(int, vrr, -1)
    // Global-only: the single primary output. Sets the login cursor monitor
    // via cursor:default_monitor; empty = compositor default.
    CONFIG_GLOBAL_PROPERTY(QString, primaryMonitor, {})
    // Global-only: the blue-light filter driven by hyprsunset. Temperature in
    // Kelvin, applied by the shell whenever the filter is enabled.
    CONFIG_GLOBAL_PROPERTY(bool, nightLightEnabled, false)
    CONFIG_GLOBAL_PROPERTY(int, nightLightTemperature, 4500)
    // Optional automatic schedule: apply the filter between startTime and
    // endTime even when nightLightEnabled is off. An end time before the start
    // time means the interval crosses midnight.
    CONFIG_GLOBAL_PROPERTY(bool, nightLightScheduleEnabled, false)
    CONFIG_GLOBAL_PROPERTY(QString, nightLightStartTime, u"22:00"_s)
    CONFIG_GLOBAL_PROPERTY(QString, nightLightEndTime, u"07:00"_s)
};

} // namespace hyprstack::config
