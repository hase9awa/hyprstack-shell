pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Hyprstack.Config
import Hyprstack.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common
import "../../../services/Keybinds.js" as Bindings

PageBase {
    id: root

    title: Tr.tr("Keyboard shortcuts")
    objectName: "keyboardShortcutsPage"
    property string query
    function translated(text: string): string { return Bindings.translateDescription(text, value => Tr.tr(value)); }
    function chordLabel(chord: string): string {
        return Bindings.translateShortcut(Bindings.displayChord(chord), value => Tr.tr(value));
    }
    readonly property var filtered: Keybinds.bindings.filter(b => Bindings.matches(b, query, translated))

    function removeAppShortcut(index: int): void {
        const app = GlobalConfig.general.apps.shortcuts.at(index);
        if (!app)
            return;
        const description = Bindings.appDescription(app);
        const bindings = Object.assign({}, GlobalConfig.keybinds);
        if (bindings[description] !== undefined) {
            delete bindings[description];
            GlobalConfig.keybinds = bindings;
        }
        GlobalConfig.general.apps.shortcuts.remove(index);
        Keybinds.requestApply();
    }

    Component.onCompleted: Keybinds.reload()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall

        StyledText {
            Layout.fillWidth: true
            text: Tr.tr("Edit Hyprstack shortcuts with the pencil button. Super is the Windows/Meta key.")
            wrapMode: Text.WordWrap
            color: Colours.palette.m3onSurfaceVariant
        }

        RowLayout {
            Layout.fillWidth: true
            StyledTextField {
                objectName: "keyboardShortcutsSearch"
                Layout.fillWidth: true
                placeholderText: Tr.tr("Search keyboard shortcuts")
                onTextChanged: root.query = text
            }
            IconButton {
                icon: "refresh"
                disabled: Keybinds.loading
                onClicked: Keybinds.reload()
                Accessible.name: Tr.tr("Refresh")
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: !!Keybinds.error || (!Keybinds.loading && !root.filtered.length)
            text: Keybinds.error ? Tr.tr(Keybinds.error) : Tr.tr("No matching shortcuts")
            color: Keybinds.error ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
            wrapMode: Text.WordWrap
        }

        Repeater {
            model: root.filtered
            ColumnLayout {
                id: entry
                required property var modelData
                required property int index
                readonly property bool lastInCategory: entry.index === root.filtered.length - 1
                    || root.filtered[entry.index + 1].category !== entry.modelData.category
                readonly property bool showAddApplication: entry.modelData.category === "Applications"
                    && entry.lastInCategory && Keybinds.usingLua
                Layout.fillWidth: true
                spacing: 0

                SectionHeader {
                    visible: entry.index === 0 || root.filtered[entry.index - 1].category !== entry.modelData.category
                    first: entry.index === 0
                    text: Tr.tr(entry.modelData.category)
                }
                ConnectedRect {
                    objectName: "keyboardShortcut_" + entry.index
                    Layout.fillWidth: true
                    first: entry.index === 0 || root.filtered[entry.index - 1].category !== entry.modelData.category
                    last: entry.lastInCategory && !entry.showAddApplication
                    implicitHeight: content.implicitHeight + Tokens.padding.medium * 2

                    RowLayout {
                        id: content
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Tokens.padding.medium
                        spacing: Tokens.spacing.extraSmall

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.extraSmall

                            StyledText {
                                Layout.fillWidth: true
                                text: entry.modelData.appIndex !== undefined ? entry.modelData.action : root.translated(entry.modelData.action)
                                textFormat: Text.PlainText
                                wrapMode: Text.WordWrap
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: (entry.modelData.shortcuts.map(value => Bindings.translateShortcut(value, text => Tr.tr(text))).join("   /   ")
                                    || Tr.tr("No shortcut assigned"))
                                    + (entry.modelData.submap ? " · " + (entry.modelData.submap === "hyprstack-switcher"
                                        ? Tr.tr("Window switcher") : entry.modelData.submap) : "")
                                textFormat: Text.PlainText
                                color: Colours.palette.m3primary
                                font: Tokens.font.body.small
                                wrapMode: Text.WordWrap
                            }

                            Repeater {
                                model: entry.modelData.editable.filter(item => item.targetId)
                                RowLayout {
                                    id: launcher

                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: Tokens.spacing.small

                                    StyledText {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        text: (entry.modelData.editable.length > 1
                                            ? root.chordLabel(launcher.modelData.key || launcher.modelData.default) + " · " : "")
                                            + (GlobalConfig.general.apps.shortcutTargets[launcher.modelData.targetId]?.name
                                                || Tr.tr("Default application (%1)").arg(launcher.modelData.targetName))
                                        textFormat: Text.PlainText
                                        font: Tokens.font.body.small
                                        color: Colours.palette.m3onSurfaceVariant
                                        elide: Text.ElideRight
                                    }

                                    IconButton {
                                        objectName: "editShortcutTarget"
                                        type: IconButton.Text
                                        icon: "tune"
                                        disabled: Keybinds.loading || !!Keybinds.pendingEdit
                                        Accessible.name: Tr.tr("Edit application")
                                        onClicked: {
                                            appDialog.editTarget(launcher.modelData.targetId);
                                            appDialog.open();
                                        }
                                    }
                                }
                            }
                        }

                        IconButton {
                            objectName: "editKeyboardShortcut"
                            icon: "edit"
                            visible: entry.modelData.editable.length > 0
                            disabled: Keybinds.loading || !!Keybinds.pendingEdit
                            Accessible.name: Tr.tr("Edit shortcut")
                            onClicked: {
                                editor.choices = entry.modelData.editable;
                                editor.action = entry.modelData.appIndex !== undefined ? entry.modelData.action : root.translated(entry.modelData.action);
                                editor.select(0);
                                editor.open();
                            }
                        }

                        IconButton {
                            objectName: "editApplicationShortcut"
                            icon: "tune"
                            visible: entry.modelData.appIndex !== undefined
                            disabled: Keybinds.loading || !!Keybinds.pendingEdit
                            Accessible.name: Tr.tr("Edit application")
                            onClicked: {
                                appDialog.edit(entry.modelData.appIndex);
                                appDialog.open();
                            }
                        }

                        IconButton {
                            objectName: "removeApplicationShortcut"
                            icon: "delete"
                            visible: entry.modelData.appIndex !== undefined
                            disabled: Keybinds.loading || !!Keybinds.pendingEdit
                            Accessible.name: Tr.tr("Remove application")
                            onClicked: root.removeAppShortcut(entry.modelData.appIndex)
                        }
                    }
                }

                RowButton {
                    Layout.fillWidth: true
                    visible: entry.showAddApplication
                    first: false
                    last: true
                    icon: "add"
                    text: Tr.tr("Add application")
                    onClicked: {
                        appDialog.add();
                        appDialog.open();
                    }
                }
            }
        }

    }

    readonly property Dialog appDialog: AppShortcutDialog {
        id: appEditor
        screen: root.Tokens.screen
        onSaveRequested: (index, values) => {
            if (appEditor.targetId) {
                const targets = Object.assign({}, GlobalConfig.general.apps.shortcutTargets);
                if (values)
                    targets[appEditor.targetId] = values;
                else
                    delete targets[appEditor.targetId];
                GlobalConfig.general.apps.shortcutTargets = targets;
                Keybinds.requestApply();
                return;
            }
            const shortcuts = GlobalConfig.general.apps.shortcuts;
            if (index >= 0) {
                const entry = shortcuts.at(index);
                if (!entry)
                    return;
                const oldKey = Bindings.appDescription(entry);
                const newKey = Bindings.appDescription(values);
                entry.id = values.id;
                entry.name = values.name;
                entry.command = values.command;
                entry.arguments = values.arguments;
                entry.workingDirectory = values.workingDirectory;
                if (oldKey !== newKey) {
                    const bindings = Object.assign({}, GlobalConfig.keybinds);
                    const overrides = bindings[oldKey];
                    if (overrides !== undefined) {
                        delete bindings[oldKey];
                        bindings[newKey] = overrides;
                        GlobalConfig.keybinds = bindings;
                    }
                }
            } else {
                shortcuts.insert(values);
            }
            Keybinds.requestApply();
        }
    }

    readonly property Dialog shortcutEditor: Dialog {
        id: editor
        objectName: "shortcutEditor"

        property var choices: []
        property int index: 0
        readonly property var entry: choices[index]
        property string action
        property string chord
        property int scanCode
        property bool resetting
        readonly property var conflict: entry && Bindings.conflict(resetting ? entry.default : chord,
            scanCode, entry, Keybinds.compositorBindings)
        readonly property bool overridden: !!entry && GlobalConfig.keybinds[entry.description]?.[entry.default] !== undefined

        function select(index: int): void {
            editor.index = index;
            chord = "";
            scanCode = 0;
            recorder.recording = false;
            resetting = false;
        }

        function update(value: var): void {
            if (Keybinds.update(entry, value, scanCode))
                close();
        }

        function recorded(value: string, scan: int): void {
            chord = value;
            scanCode = scan;
        }

        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(root.width - root.Tokens.padding.large * 2, 510 * root.Tokens.scale)
        implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
        modal: true
        focus: true
        closePolicy: recorder.recording ? Popup.CloseOnPressOutside : Popup.CloseOnEscape | Popup.CloseOnPressOutside
        padding: root.Tokens.padding.large
        header: null
        footer: null
        onClosed: recorder.recording = false

        background: StyledRect {
            color: Colours.palette.m3surfaceContainerHigh
            radius: root.Tokens.rounding.large
        }

        contentItem: ColumnLayout {
            spacing: root.Tokens.spacing.medium

            StyledText {
                Layout.fillWidth: true
                text: editor.action
                textFormat: Text.PlainText
                font: root.Tokens.font.title.medium
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            }

            Flow {
                Layout.fillWidth: true
                visible: editor.choices.length > 1
                spacing: root.Tokens.spacing.extraSmall

                Repeater {
                    model: editor.choices
                    TextButton {
                        required property var modelData
                        required property int index
                        Tokens.screen: root.Tokens.screen
                        text: root.chordLabel(modelData.key || modelData.default)
                        type: index === editor.index ? TextButton.Filled : TextButton.Tonal
                        onClicked: editor.select(index)
                    }
                }
            }

            ShortcutRecorder {
                id: recorder
                objectName: "shortcutRecorder"
                Layout.fillWidth: true
                Tokens.screen: root.Tokens.screen
                type: TextButton.Tonal
                text: recorder.recording ? Tr.tr("Press a key or key combination")
                    : editor.chord ? root.chordLabel(editor.chord)
                    : editor.entry?.key ? root.chordLabel(editor.entry.key) : Tr.tr("Record shortcut")
                Accessible.name: Tr.tr("Record shortcut")
                onStarted: editor.resetting = false
                onRecorded: (chord, scanCode) => editor.recorded(chord, scanCode)
            }

            StyledText {
                Layout.fillWidth: true
                visible: !!editor.conflict
                text: Tr.tr("Already assigned to %1").replace("%1",
                    root.translated(editor.conflict?.description?.split(": ").pop() || Tr.tr("Custom shortcut")))
                textFormat: Text.PlainText
                color: Colours.palette.m3error
                wrapMode: Text.WordWrap
            }

            Flow {
                Layout.fillWidth: true
                spacing: root.Tokens.spacing.extraSmall

                TextButton {
                    Tokens.screen: root.Tokens.screen
                    type: TextButton.Text
                    text: Tr.tr("Remove shortcut")
                    disabled: recorder.recording || !editor.entry?.key
                    onClicked: editor.update(false)
                }
                TextButton {
                    Tokens.screen: root.Tokens.screen
                    type: TextButton.Text
                    text: Tr.tr("Restore default shortcut")
                    disabled: recorder.recording || !editor.overridden
                    onClicked: {
                        editor.resetting = true;
                        editor.scanCode = 0;
                        if (!editor.conflict)
                            editor.update(null);
                    }
                }
                TextButton {
                    Tokens.screen: root.Tokens.screen
                    type: TextButton.Text
                    text: Tr.trCtx("Cancel", "button")
                    onClicked: editor.close()
                }
                TextButton {
                    objectName: "saveKeyboardShortcut"
                    Tokens.screen: root.Tokens.screen
                    text: Tr.tr("Save")
                    disabled: recorder.recording || !editor.chord || !!editor.conflict || editor.resetting
                    onClicked: editor.update(editor.chord)
                }
            }
        }
    }
}
