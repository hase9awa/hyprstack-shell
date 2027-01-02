pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Hyprstack.Config
import Hyprstack.I18n
import qs.components
import qs.components.controls
import qs.components.containers
import qs.services
import "../../../services/Keybinds.js" as Bindings

// One dialog for both adding and editing an application shortcut. Editing the
// key combination itself stays with the pencil in the keyboard shortcuts page;
// this dialog owns the command, its arguments and the name.
Dialog {
    id: root

    property int editIndex: -1
    property string targetId
    readonly property bool editing: editIndex >= 0 || !!targetId
    property string screen

    property string mode: "app"
    property DesktopEntry selectedApp
    property string search
    property string command
    property string name
    property string arguments
    property string workingDirectory
    property int scanCode

    signal saveRequested(int index, var values)

    readonly property var existingNames: targetId ? [] : GlobalConfig.general.apps.shortcuts.values
        .filter((value, index) => index !== editIndex).map(value => value.name)
    readonly property var availableApps: [...DesktopEntries.applications.values]
        .filter(entry => entry.command.length > 0 && (targetId || !taken(entry)))
        .sort((a, b) => a.name.localeCompare(b.name))
    readonly property var shownApps: availableApps.filter(entry => matches(entry))
    readonly property var conflict: recorder.chord
        ? Bindings.conflict(recorder.chord, scanCode, { description: "", arg: "" }, Keybinds.compositorBindings)
        : null
    readonly property bool canSave: {
        if (!name.trim() || existingNames.includes(name.trim()))
            return false;
        if (mode === "app" && (!selectedApp || selectedApp.command.length === 0))
            return false;
        if (mode === "command" && !command.trim())
            return false;
        if (!editing && (!recorder.chord || conflict))
            return false;
        return true;
    }

    function taken(entry: DesktopEntry): bool {
        return GlobalConfig.general.apps.shortcuts.values.some((value, index) => index !== editIndex
            && (value.id === entry.id || value.name === entry.name));
    }

    function matches(entry: DesktopEntry): bool {
        const query = search.trim().toLowerCase();
        return !query || entry.name.toLowerCase().includes(query) || (entry.id ?? "").toLowerCase().includes(query);
    }

    function shellQuote(value: string): string {
        return "'" + String(value).replace(/'/g, "'\\''") + "'";
    }

    function launchCommand(entry: DesktopEntry): string {
        const argv = entry.runInTerminal
            ? [...GlobalConfig.general.apps.terminal, `${Quickshell.shellDir}/assets/wrap_term_launch.sh`, ...entry.command]
            : [...entry.command];
        return argv.map(shellQuote).join(" ");
    }

    function resetFields(): void {
        searchField.text = "";
        commandField.text = "";
        nameField.text = "";
        argumentsField.text = "";
        recorder.chord = "";
        recorder.recording = false;
        scanCode = 0;
        search = "";
        command = "";
        name = "";
        root.arguments = "";
        directoryField.text = "";
    }

    function add(): void {
        targetId = "";
        editIndex = -1;
        mode = "app";
        selectedApp = null;
        resetFields();
    }

    function edit(index: int): void {
        const entry = GlobalConfig.general.apps.shortcuts.at(index);
        if (!entry)
            return;
        targetId = "";
        editIndex = index;
        loadEntry(entry);
    }

    function editTarget(id: string): void {
        add();
        targetId = id;
        const entry = GlobalConfig.general.apps.shortcutTargets[id];
        if (entry)
            loadEntry(entry);
    }

    function loadEntry(entry: var): void {
        const app = entry.id ? [...DesktopEntries.applications.values].find(value => value.id === entry.id) : undefined;
        selectedApp = app ?? null;
        mode = app ? "app" : "command";
        directoryField.text = entry.workingDirectory ?? "";
        recorder.chord = "";
        recorder.recording = false;
        scanCode = 0;
        search = "";
        searchField.text = "";
        command = entry.command ?? "";
        commandField.text = command;
        name = entry.name ?? "";
        nameField.text = name;
        root.arguments = entry.arguments ?? "";
        argumentsField.text = root.arguments;
    }

    function save(): void {
        const values = {
            id: mode === "app" && selectedApp ? selectedApp.id : "",
            name: name.trim(),
            command: mode === "app" && selectedApp ? launchCommand(selectedApp) : command.trim(),
            arguments: root.arguments.trim(),
            workingDirectory: mode === "app" && selectedApp
                ? (selectedApp.workingDirectory ?? "") : workingDirectory.trim(),
            shortcut: editing ? "" : recorder.chord,
        };
        if (!values.command)
            return;
        saveRequested(editIndex, values);
        close();
    }

    parent: Overlay.overlay
    anchors.centerIn: parent
    Tokens.screen: root.screen
    width: Math.min((parent ? parent.width : 600) - Tokens.padding.large * 2, 560 * Tokens.scale)
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    modal: true
    focus: true
    closePolicy: recorder.recording ? Popup.CloseOnPressOutside : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    padding: Tokens.padding.large
    header: null
    footer: null
    onClosed: recorder.recording = false

    background: StyledRect {
        color: Colours.palette.m3surfaceContainerHigh
        radius: Tokens.rounding.large
    }

    contentItem: ColumnLayout {
        spacing: Tokens.spacing.medium

        StyledText {
            Layout.fillWidth: true
            text: root.editing ? Tr.tr("Edit application shortcut") : Tr.tr("Add application shortcut")
            font: Tokens.font.title.medium
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall

            TextButton {
                text: Tr.tr("Application")
                type: root.mode === "app" ? TextButton.Filled : TextButton.Tonal
                onClicked: root.mode = "app"
            }
            TextButton {
                text: Tr.tr("Command")
                type: root.mode === "command" ? TextButton.Filled : TextButton.Tonal
                onClicked: {
                    root.mode = "command";
                    if (root.selectedApp && !commandField.text) {
                        root.command = root.launchCommand(root.selectedApp);
                        commandField.text = root.command;
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall
            visible: root.mode === "app"

            ConnectedRect {
                Layout.fillWidth: true
                first: true
                last: true
                visible: !!root.selectedApp
                implicitHeight: selectedRow.implicitHeight + Tokens.padding.medium * 2

                RowLayout {
                    id: selectedRow
                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    spacing: Tokens.spacing.medium

                    IconImage {
                        asynchronous: true
                        implicitSize: Math.round(Tokens.font.icon.medium.pointSize * 1.6)
                        source: Quickshell.iconPath(root.selectedApp?.icon, "image-missing")
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.selectedApp?.name ?? ""
                        elide: Text.ElideRight
                    }

                    TextButton {
                        text: Tr.tr("Change")
                        onClicked: {
                            root.selectedApp = null;
                            root.search = "";
                            searchField.text = "";
                        }
                    }
                }
            }

            StyledTextField {
                id: searchField
                Layout.fillWidth: true
                visible: !root.selectedApp
                placeholderText: Tr.tr("Search applications")
                onTextChanged: root.search = text
            }

            StyledText {
                Layout.fillWidth: true
                visible: !root.selectedApp && root.shownApps.length === 0
                text: Tr.tr("No matching applications")
                color: Colours.palette.m3outline
                font: Tokens.font.body.small
                wrapMode: Text.WordWrap
            }

            VerticalFadeListView {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(contentHeight, 180 * Tokens.scale)
                visible: !root.selectedApp && count > 0
                clip: true
                model: root.shownApps

                delegate: Item {
                    id: appRow
                    required property DesktopEntry modelData
                    required property int index
                    width: ListView.view.width
                    implicitHeight: appRowLayout.implicitHeight + Tokens.padding.medium * 2
                    height: implicitHeight

                    StateLayer {
                        anchors.fill: parent
                        onClicked: {
                            root.selectedApp = appRow.modelData;
                            root.name = appRow.modelData.name;
                            nameField.text = root.name;
                        }
                    }

                    RowLayout {
                        id: appRowLayout
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Tokens.padding.medium
                        anchors.rightMargin: Tokens.padding.medium
                        spacing: Tokens.spacing.medium
                        opacity: root.selectedApp === appRow.modelData ? 0.5 : 1

                        IconImage {
                            asynchronous: true
                            implicitSize: Math.round(Tokens.font.icon.medium.pointSize * 1.4)
                            source: Quickshell.iconPath(appRow.modelData.icon, "image-missing")
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: appRow.modelData.name
                            font: Tokens.font.body.small
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        StyledTextField {
            id: commandField
            Layout.fillWidth: true
            visible: root.mode === "command"
            placeholderText: Tr.tr("Command")
            onTextChanged: {
                root.command = text;
                if (!nameField.text && root.mode === "command" && text.trim()) {
                    root.name = text.trim().split(/\s+/)[0];
                    nameField.text = root.name;
                }
            }
        }

        StyledTextField {
            id: nameField
            Layout.fillWidth: true
            visible: root.mode === "command"
            placeholderText: Tr.tr("Name")
            onTextChanged: root.name = text
        }

        StyledTextField {
            id: directoryField
            Layout.fillWidth: true
            visible: root.mode === "command"
            placeholderText: Tr.tr("Working directory (optional)")
            onTextChanged: root.workingDirectory = text
        }

        StyledTextField {
            id: argumentsField
            Layout.fillWidth: true
            placeholderText: Tr.tr("Launch arguments")
            onTextChanged: root.arguments = text
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall
            visible: !root.editing

            ShortcutRecorder {
                id: recorder
                Layout.fillWidth: true
                type: TextButton.Tonal
                text: recorder.recording ? Tr.tr("Press a key or key combination")
                    : recorder.chord ? Bindings.translateShortcut(Bindings.displayChord(recorder.chord), value => Tr.tr(value))
                    : Tr.tr("Record shortcut")
                Accessible.name: Tr.tr("Record shortcut")
                onRecorded: (chord, scanCode) => root.scanCode = scanCode
            }

            StyledText {
                Layout.fillWidth: true
                visible: !!root.conflict
                text: Tr.tr("Already assigned to %1").replace("%1",
                    Bindings.translateDescription(root.conflict?.description?.split(": ").pop() || Tr.tr("Custom shortcut"),
                        value => Tr.tr(value)))
                textFormat: Text.PlainText
                color: Colours.palette.m3error
                wrapMode: Text.WordWrap
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: !!root.name.trim() && root.existingNames.includes(root.name.trim())
            text: Tr.tr("An application with this name already exists")
            color: Colours.palette.m3error
            font: Tokens.font.body.small
            wrapMode: Text.WordWrap
        }

        Flow {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall

            TextButton {
                visible: !!root.targetId && !!GlobalConfig.general.apps.shortcutTargets[root.targetId]
                text: Tr.tr("Use default application")
                type: TextButton.Text
                onClicked: {
                    root.saveRequested(-1, null);
                    root.close();
                }
            }
            TextButton {
                text: Tr.trCtx("Cancel", "button")
                onClicked: root.close()
            }
            TextButton {
                objectName: "saveApplicationShortcut"
                text: root.editing ? Tr.tr("Save") : Tr.trCtx("Add", "button")
                disabled: !root.canSave
                onClicked: root.save()
            }
        }
    }
}
