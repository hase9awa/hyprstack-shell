pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Hyprstack.Components
import Hyprstack.Config
import Hyprstack.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// Detail / editor sub-page for a wired PPPoE connection profile. An empty
// nState.selectedPppoeConnection means "create a new profile".
PageBase {
    id: root

    readonly property string profileName: nState.selectedPppoeConnection
    readonly property bool editing: root.profileName.length > 0
    readonly property bool connected: root.editing && Nmcli.pppoeConnected(root.profileName)
    readonly property var details: Nmcli.pppoeDeviceDetails

    property var config: null
    property bool loaded: !root.editing
    property bool saving: false
    property bool failed: false
    property bool revealPassword: false
    // Ethernet interface the PPPoE session runs on.
    property string parentInterface: ""

    function loadConfig(): void {
        if (!root.editing) {
            root.loaded = true;
            return;
        }
        Nmcli.getPppoeConfig(root.profileName, cfg => {
            if (!cfg)
                return;
            root.config = cfg;
            usernameField.text = cfg.username;
            passwordField.text = "";
            root.revealPassword = false;
            serviceField.text = cfg.service;
            mtuField.text = cfg.mtu;
            if (cfg.parent.length > 0)
                root.parentInterface = cfg.parent;
            autoconnectToggle.checked = cfg.autoconnect;
            const behaviour = Nmcli.pppoeReconnectConfig(root.profileName);
            reconnectToggle.checked = behaviour.reconnect;
            attemptsField.text = String(behaviour.attempts);
            intervalField.text = String(behaviour.interval);
            root.loaded = true;
        });
    }

    // Reconnect behaviour is stored in the shell config, not in the
    // NetworkManager profile.
    function reconnectConfig(): var {
        return {
            reconnect: reconnectToggle.checked,
            attempts: Number(attemptsField.text) || 3,
            interval: Number(intervalField.text) || 15
        };
    }

    function submit(): void {
        if (!root.loaded || root.saving)
            return;
        if (!root.editing && nameField.text.trim().length === 0) {
            nameField.isError = true;
            return;
        }
        if (usernameField.text.trim().length === 0) {
            usernameField.isError = true;
            return;
        }
        if (root.parentInterface.length === 0)
            return;
        if (mtuField.text.trim().length > 0 && !mtuField.valid) {
            mtuField.isError = true;
            return;
        }
        if (reconnectToggle.checked) {
            if (attemptsField.text.trim().length === 0 || !attemptsField.valid) {
                attemptsField.isError = true;
                return;
            }
            if (intervalField.text.trim().length === 0 || !intervalField.valid) {
                intervalField.isError = true;
                return;
            }
        }

        root.failed = false;
        root.saving = true;

        if (root.editing) {
            Nmcli.updatePppoeConnection(root.profileName, {
                username: usernameField.text.trim(),
                password: passwordField.text,
                service: serviceField.text.trim(),
                mtu: mtuField.text.trim(),
                parent: root.parentInterface,
                autoconnect: autoconnectToggle.checked
            }, result => {
                root.saving = false;
                if (result && result.success) {
                    Nmcli.savePppoeReconnectConfig(root.profileName, root.reconnectConfig());
                    root.nState.closeSubPage();
                } else {
                    root.failed = true;
                }
            });
        } else {
            Nmcli.addPppoeConnection(nameField.text.trim(), root.parentInterface, usernameField.text.trim(),
                                     passwordField.text, serviceField.text.trim(), mtuField.text.trim(),
                                     autoconnectToggle.checked, result => {
                root.saving = false;
                if (result && result.success) {
                    Nmcli.savePppoeReconnectConfig(nameField.text.trim(), root.reconnectConfig());
                    root.nState.closeSubPage();
                } else {
                    root.failed = true;
                }
            });
        }
    }

    title: root.editing ? root.profileName : Tr.tr("PPPoE connection")
    isSubPage: true

    Component.onCompleted: {
        Nmcli.getEthernetInterfaces(() => {
            if (root.parentInterface.length === 0 && Nmcli.ethernetDevices.length > 0) {
                // Prefer an interface with a carrier when one is available.
                const usable = Nmcli.ethernetDevices.find(d => d.state !== "unavailable");
                root.parentInterface = (usable ?? Nmcli.ethernetDevices[0]).iface;
            }
        });
        root.loadConfig();
        if (root.connected)
            Nmcli.getPppoeDeviceDetails("", () => {});
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // ---- Action buttons (saved profiles only) ---------------------------
        ButtonRow {
            Layout.bottomMargin: Tokens.spacing.large - parent.spacing
            Layout.alignment: Qt.AlignHCenter
            Layout.minimumWidth: Math.round(root.cappedWidth * 0.5)
            spacing: Tokens.spacing.small
            visible: root.editing

            ButtonBase {
                id: connectBtn

                fillWidth: true
                shapeMorph: true
                isRound: true
                inactiveColour: root.connected ? Colours.palette.m3primaryContainer : Colours.palette.m3secondaryContainer
                inactiveOnColour: root.connected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSecondaryContainer

                implicitWidth: connectLayout.implicitWidth + Tokens.padding.extraLarge * 2
                implicitHeight: connectLayout.implicitHeight + Tokens.padding.medium * 2

                onClicked: {
                    if (root.connected)
                        Nmcli.disconnectPppoe(root.profileName);
                    else
                        Nmcli.connectPppoe(root.profileName);
                }

                ColumnLayout {
                    id: connectLayout

                    anchors.centerIn: parent
                    spacing: 0

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.connected ? "link_off" : "link"
                        color: connectBtn.onColour
                        fontStyle: Tokens.font.icon.medium
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.connected ? Tr.tr("Disconnect") : Tr.tr("Connect")
                        color: connectBtn.onColour
                    }
                }
            }

            ButtonBase {
                id: deleteBtn

                fillWidth: true
                shapeMorph: true
                isRound: true
                inactiveColour: Colours.palette.m3errorContainer
                inactiveOnColour: Colours.palette.m3onErrorContainer

                implicitWidth: deleteLayout.implicitWidth + Tokens.padding.extraLarge * 2
                implicitHeight: deleteLayout.implicitHeight + Tokens.padding.medium * 2

                onClicked: {
                    Nmcli.deleteConnection(root.profileName);
                    root.nState.closeSubPage();
                }

                ColumnLayout {
                    id: deleteLayout

                    anchors.centerIn: parent
                    spacing: 0

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: "delete"
                        color: deleteBtn.onColour
                        fontStyle: Tokens.font.icon.medium
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Tr.tr("Delete")
                        color: deleteBtn.onColour
                    }
                }
            }
        }

        // ---- Active connection info -----------------------------------------
        SectionHeader {
            first: !root.connected
            text: Tr.tr("Connection")
            visible: root.connected
        }

        InfoRow {
            first: true
            icon: "settings_ethernet"
            label: Tr.trCtx("Interface", "network interface")
            value: Nmcli.activePppoeTunnelInterface || Nmcli.activePppoeInterface || "—"
            visible: root.connected
        }

        InfoRow {
            icon: "lan"
            label: Tr.tr("IP address")
            value: root.details?.ipAddress || "—"
            visible: root.connected
        }

        InfoRow {
            icon: "router"
            label: Tr.tr("Gateway")
            value: root.details?.gateway || "—"
            visible: root.connected
        }

        InfoRow {
            last: true
            icon: "dns"
            label: Tr.tr("DNS")
            value: (root.details?.dns ?? []).join(", ") || "—"
            visible: root.connected
        }

        // ---- Profile ---------------------------------------------------------
        SectionHeader {
            first: !root.connected
            text: Tr.tr("Profile")
        }

        StyledTextField {
            id: nameField

            Layout.fillWidth: true
            visible: !root.editing
            placeholderText: Tr.tr("Profile name")
            supportingText: Tr.tr("A name for this connection, e.g. Home PPPoE")
            leadingIcon: "label"
            errorText: Tr.tr("Profile name is required")
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
        }

        SelectRow {
            id: parentSelect

            objectName: "pppoeParentInterface"
            Layout.fillWidth: true
            first: true
            last: true
            label: Tr.tr("Parent interface")
            subtext: Tr.tr("Wired interface connected to the modem")
            fallbackText: Tr.tr("Select an interface")
            fallbackIcon: "settings_ethernet"
            updateActiveOnSelection: false
            menuItems: [...parentVariants.instances]
            active: [...parentVariants.instances].find(item => item.value === root.parentInterface) ?? null
            onSelected: item => root.parentInterface = item.value

            Variants {
                id: parentVariants

                model: [...Nmcli.ethernetDevices]

                MenuItem {
                    required property var modelData

                    icon: "settings_ethernet"
                    text: modelData.iface
                    value: modelData.iface
                }
            }
        }

        SectionHeader {
            text: Tr.tr("Account")
        }

        StyledTextField {
            id: usernameField

            Layout.fillWidth: true
            placeholderText: Tr.tr("Username")
            leadingIcon: "person"
            errorText: Tr.tr("Username is required")
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
        }

        StyledTextField {
            id: passwordField

            objectName: "pppoePassword"
            Layout.fillWidth: true
            placeholderText: Tr.tr("Password")
            supportingText: root.editing ? Tr.tr("Leave empty to keep the saved password") : ""
            leadingIcon: "key"
            echoMode: root.revealPassword ? TextInput.Normal : TextInput.Password
            trailingIcon: root.revealPassword ? "visibility_off" : "visibility"
            trailingIconInteractive: true
            trailingIconAccessibleName: root.revealPassword ? Tr.tr("Hide password") : Tr.tr("Show password")
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText

            onTrailingIconClicked: {
                root.revealPassword = !root.revealPassword;
                passwordField.forceActiveFocus();
            }
        }

        SectionHeader {
            text: Tr.tr("Advanced")
        }

        StyledTextField {
            id: serviceField

            Layout.fillWidth: true
            placeholderText: Tr.tr("Service name (optional)")
            supportingText: Tr.tr("Usually left empty")
            leadingIcon: "router"
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
        }

        StyledTextField {
            id: mtuField

            Layout.fillWidth: true
            placeholderText: Tr.tr("MTU (optional)")
            supportingText: Tr.tr("Leave empty to choose the maximum packet size automatically")
            leadingIcon: "straighten"
            errorText: Tr.tr("Enter a value between 128 and 1500")
            inputMethodHints: Qt.ImhDigitsOnly
            validate: text => /^\d+$/.test(text) && Number(text) >= 128 && Number(text) <= 1500
        }

        SectionHeader {
            text: Tr.tr("Behaviour")
        }

        ToggleRow {
            id: autoconnectToggle

            first: true
            last: true
            text: Tr.tr("Connect automatically")
            subtext: Tr.tr("Dial whenever the wired interface is available")
            checked: false
        }

        ToggleRow {
            id: reconnectToggle

            first: true
            last: true
            text: Tr.tr("Reconnect on connection loss")
            subtext: Tr.tr("Redial when the session drops unexpectedly")
            checked: true
        }

        StyledTextField {
            id: attemptsField

            Layout.fillWidth: true
            visible: reconnectToggle.checked
            text: "3"
            placeholderText: Tr.tr("Attempts")
            supportingText: Tr.tr("Retries before giving up")
            leadingIcon: "autorenew"
            errorText: Tr.tr("Enter a value between 1 and 10")
            inputMethodHints: Qt.ImhDigitsOnly
            validate: text => /^\d+$/.test(text) && Number(text) >= 1 && Number(text) <= 10
        }

        StyledTextField {
            id: intervalField

            Layout.fillWidth: true
            visible: reconnectToggle.checked
            text: "15"
            placeholderText: Tr.tr("Interval (s)")
            supportingText: Tr.tr("Seconds between retries")
            leadingIcon: "timer"
            errorText: Tr.tr("Enter a value between 5 and 300")
            inputMethodHints: Qt.ImhDigitsOnly
            validate: text => /^\d+$/.test(text) && Number(text) >= 5 && Number(text) <= 300
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.extraSmall
            Layout.topMargin: Tokens.spacing.small
            visible: root.failed
            text: Tr.tr("Could not save the PPPoE connection")
            color: Colours.palette.m3error
            font: Tokens.font.body.small
            wrapMode: Text.WordWrap
        }

        RowLayout {
            Layout.alignment: Qt.AlignRight
            Layout.topMargin: Tokens.spacing.extraSmall - parent.spacing
            spacing: Tokens.spacing.small

            TextButton {
                Layout.fillHeight: true
                isRound: true
                horizontalPadding: Tokens.padding.extraLarge
                type: TextButton.Tonal
                text: Tr.trCtx("Cancel", "button")
                onClicked: root.nState.closeSubPage()
            }

            ButtonBase {
                id: saveBtn

                shapeMorph: true
                isRound: true
                inactiveColour: Colours.palette.m3primary
                inactiveOnColour: Colours.palette.m3onPrimary
                stateLayer.disabled: !root.loaded || root.saving || root.parentInterface.length === 0

                implicitWidth: saveMetrics.width + Tokens.padding.extraLarge * 2
                implicitHeight: saveMetrics.height + Tokens.padding.medium * 2

                onClicked: root.submit()

                TextMetrics {
                    id: saveMetrics

                    text: Tr.tr("Save")
                    font: saveBtn.font
                }

                AnimLoader {
                    anchors.centerIn: parent
                    sourceComp: root.saving ? savingComp : saveTextComp
                    outAnimType: Anim.SlowEffects
                    inAnimType: Anim.SlowEffects
                }

                Component {
                    id: savingComp

                    LoadingIndicator {
                        implicitSize: Math.round(Tokens.font.body.medium.pointSize * 1.4)
                        color: saveBtn.onColour
                    }
                }

                Component {
                    id: saveTextComp

                    StyledText {
                        text: saveMetrics.text
                        font: saveBtn.font
                        color: saveBtn.onColour
                    }
                }
            }
        }
    }
}
