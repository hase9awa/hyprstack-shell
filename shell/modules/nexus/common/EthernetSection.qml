pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Hyprstack.Config
import Hyprstack.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus
import qs.modules.nexus.common

ColumnLayout {
    id: root

    required property NexusState nState
    required property int cappedWidth

    spacing: Tokens.spacing.extraSmall / 2

    // Keep ethernet state fresh while the page is visible.
    Timer {
        running: root.visible
        repeat: true
        triggeredOnStart: true
        interval: 5000
        onTriggered: {
            Nmcli.getEthernetInterfaces(() => {});
            if (Nmcli.activeEthernet) {
                Nmcli.getEthernetDeviceDetails(Nmcli.activeEthernet.iface, () => {});
                Nmcli.getEthernetDataUsage(Nmcli.activeEthernet.iface, () => {});
                Nmcli.getEthernetSpeed(Nmcli.activeEthernet.iface);
            }
            if (Nmcli.activePppoeTunnelInterface.length > 0)
                Nmcli.getPppoeDeviceDetails(Nmcli.activePppoeTunnelInterface, () => {});
        }
    }

    ConnectedRect {
        Layout.fillWidth: true
        first: true
        implicitHeight: ethHeaderLayout.implicitHeight + Tokens.padding.medium * 2

        RowLayout {
            id: ethHeaderLayout

            anchors.fill: parent
            anchors.margins: Tokens.padding.medium
            anchors.leftMargin: Tokens.padding.largeIncreased
            anchors.rightMargin: Tokens.padding.largeIncreased
            spacing: Tokens.spacing.medium

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Ethernet")
                font: Tokens.font.body.medium
            }

            ColumnLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 0

                StyledText {
                    Layout.alignment: Qt.AlignRight
                    text: Nmcli.activeEthernet ? Tr.trCtx("Connected", "ethernet link state") : Tr.trCtx("Not connected", "ethernet link state")
                    color: Nmcli.activeEthernet ? Colours.palette.m3primary : Colours.palette.m3outline
                    font: Tokens.font.label.small
                }

                StyledText {
                    Layout.alignment: Qt.AlignRight
                    visible: Nmcli.activeEthernet && Nmcli.ethernetDataUsage.length > 0
                    // TRANSLATORS: %1 = data transferred, already formatted with a unit
                    text: Tr.tr("Data usage: %1").arg(Nmcli.ethernetDataUsage)
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                }
            }
        }
    }

    Repeater {
        model: ScriptModel {
            values: Nmcli.ethernetDevices.filter(d => d.state !== "unavailable")
        }

        delegate: ConnectedRect {
            id: ethRow

            required property Nmcli.EthernetDevice modelData

            readonly property bool isConnected: modelData.connected
            // The device row describes the NIC; PPPoE profiles activating on
            // it are listed in their own section.
            readonly property string connectionName: {
                const name = ethRow.modelData.connection;
                return name && Nmcli.pppoeConnections.indexOf(name) < 0 ? name : "";
            }
            // IP/MAC/DNS come from the parsed device details, not the basic
            // device list (which leaves those fields blank).
            readonly property var details: ethRow.isConnected ? Nmcli.ethernetDeviceDetails : null

            Layout.fillWidth: true
            last: false
            implicitHeight: ethLayout.implicitHeight + Tokens.padding.medium * 2

            // Tap opens the detail page for this interface.
            StateLayer {
                onClicked: {
                    root.nState.selectedEthernetInterface = ethRow.modelData.iface;
                    root.nState.openSubPage(1);
                }
            }

            RowLayout {
                id: ethLayout

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.medium
                spacing: Tokens.spacing.medium

                StyledRect {
                    implicitWidth: implicitHeight
                    implicitHeight: ethIcon.implicitHeight + Tokens.padding.small * 2
                    radius: Tokens.rounding.full
                    color: ethRow.isConnected ? Colours.palette.m3primaryContainer : Colours.palette.m3surfaceContainerHighest

                    MaterialIcon {
                        id: ethIcon

                        anchors.centerIn: parent
                        text: ethRow.isConnected ? "lan" : "settings_ethernet"
                        fill: text === "lan" ? 1 : 0
                        color: ethRow.isConnected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                        animate: true
                    }
                }

                // Name + interface
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: ethRow.connectionName || ethRow.modelData.iface || Tr.tr("Wired connection")
                        font: Tokens.font.body.medium
                        elide: Text.ElideRight
                        animate: true
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: ethRow.isConnected ? ethRow.modelData.iface : Tr.trCtx("Not connected • %1", "ethernet link state with interface name").arg(ethRow.modelData.iface)
                        color: ethRow.isConnected ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                        animate: true
                    }
                }

                Item {
                    Layout.rightMargin: Tokens.spacing.small
                    opacity: ethRow.isConnected && root?.cappedWidth > Tokens.sizes.nexus.networkShowEthDetailWidth ? 1 : 0
                    visible: opacity > 0

                    implicitWidth: ethRow.isConnected && root?.cappedWidth > Tokens.sizes.nexus.networkShowEthDetailWidth ? ethDetailRow.implicitWidth : 0
                    implicitHeight: ethDetailRow.implicitHeight

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }

                    RowLayout {
                        id: ethDetailRow

                        anchors.right: parent.right
                        spacing: Tokens.spacing.large

                        EthDetail {
                            label: Tr.tr("Local IP Address")
                            value: ethRow.details?.ipAddress ?? ""
                        }

                        EthDetail {
                            label: Tr.tr("Primary DNS")
                            value: ethRow.details?.dns[0] ?? ""
                        }
                    }
                }

                // Connect / disconnect
                IconButton {
                    type: IconButton.Tonal
                    isToggle: true
                    optimisticToggle: false
                    isRound: true
                    checked: ethRow.isConnected
                    icon: ethRow.isConnected ? "link_off" : "link"
                    onClicked: {
                        if (ethRow.isConnected)
                            Nmcli.disconnectEthernet(ethRow.modelData.connection);
                        else
                            Nmcli.connectEthernet(ethRow.modelData.connection, ethRow.modelData.iface);
                    }
                }

                MaterialIcon {
                    text: "chevron_right"
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.small
                }
            }
        }
    }

    // ---- PPPoE profiles --------------------------------------------------
    Repeater {
        model: ScriptModel {
            values: [...Nmcli.pppoeConnections]
        }

        delegate: ConnectedRect {
            id: pppoeRow

            required property string modelData

            readonly property bool isConnected: Nmcli.pppoeConnected(modelData)

            Layout.fillWidth: true
            last: false
            implicitHeight: pppoeLayout.implicitHeight + Tokens.padding.medium * 2

            // Tap opens the editor for this profile.
            StateLayer {
                onClicked: {
                    root.nState.selectedPppoeConnection = pppoeRow.modelData;
                    root.nState.openSubPage(7);
                }
            }

            RowLayout {
                id: pppoeLayout

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.medium
                spacing: Tokens.spacing.medium

                StyledRect {
                    implicitWidth: implicitHeight
                    implicitHeight: pppoeIcon.implicitHeight + Tokens.padding.small * 2
                    radius: Tokens.rounding.full
                    color: pppoeRow.isConnected ? Colours.palette.m3primaryContainer : Colours.palette.m3surfaceContainerHighest

                    MaterialIcon {
                        id: pppoeIcon

                        anchors.centerIn: parent
                        text: "router"
                        fill: pppoeRow.isConnected ? 1 : 0
                        color: pppoeRow.isConnected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                        animate: true
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: pppoeRow.modelData
                        font: Tokens.font.body.medium
                        elide: Text.ElideRight
                        animate: true
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: pppoeRow.isConnected ? (Nmcli.activePppoeInterface || Tr.trCtx("Connected", "ethernet link state")) : "PPPoE"
                        color: pppoeRow.isConnected ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                        animate: true
                    }
                }

                Item {
                    Layout.rightMargin: Tokens.spacing.small
                    readonly property bool showDetails: pppoeRow.isConnected && root?.cappedWidth > Tokens.sizes.nexus.networkShowEthDetailWidth
                    opacity: showDetails ? 1 : 0
                    visible: opacity > 0

                    implicitWidth: showDetails ? pppoeDetailRow.implicitWidth : 0
                    implicitHeight: pppoeDetailRow.implicitHeight

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }

                    RowLayout {
                        id: pppoeDetailRow

                        anchors.right: parent.right
                        spacing: Tokens.spacing.large

                        EthDetail {
                            label: Tr.tr("MTU")
                            value: Nmcli.pppoeDeviceDetails?.mtu ?? ""
                        }
                    }
                }

                IconButton {
                    type: IconButton.Tonal
                    isToggle: true
                    optimisticToggle: false
                    isRound: true
                    checked: pppoeRow.isConnected
                    icon: pppoeRow.isConnected ? "link_off" : "link"
                    onClicked: {
                        if (pppoeRow.isConnected)
                            Nmcli.disconnectPppoe(pppoeRow.modelData);
                        else
                            Nmcli.connectPppoe(pppoeRow.modelData);
                    }
                }

                MaterialIcon {
                    text: "chevron_right"
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.small
                }
            }
        }
    }

    RowButton {
        last: true
        icon: "add"
        objectName: "addPppoeConnection"
        text: Tr.tr("Add PPPoE connection")
        disabled: Nmcli.ethernetDevices.length === 0
        onClicked: {
            root.nState.selectedPppoeConnection = "";
            root.nState.openSubPage(7);
        }
    }

    component EthDetail: ColumnLayout {
        id: ethDetail

        required property string label
        property string value

        visible: value.length > 0
        spacing: 0

        StyledText {
            Layout.alignment: Qt.AlignRight
            text: ethDetail.label
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.small
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignRight
        }

        StyledText {
            Layout.alignment: Qt.AlignRight
            text: ethDetail.value
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignRight
        }
    }
}
