pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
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
                    last: entry.index === root.filtered.length - 1 || root.filtered[entry.index + 1].category !== entry.modelData.category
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
                                text: root.translated(entry.modelData.action)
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
                        }

                        IconButton {
                            objectName: "editKeyboardShortcut"
                            icon: "edit"
                            visible: entry.modelData.editable.length > 0
                            disabled: Keybinds.loading || !!Keybinds.pendingEdit
                            Accessible.name: Tr.tr("Edit shortcut")
                            onClicked: {
                                editor.choices = entry.modelData.editable;
                                editor.action = root.translated(entry.modelData.action);
                                editor.select(0);
                                editor.open();
                            }
                        }
                    }
                }
            }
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
        property bool recording
        property var modifierCandidate: null
        property bool resetting
        readonly property var conflict: entry && Bindings.conflict(resetting ? entry.default : chord,
            scanCode, entry, Keybinds.compositorBindings)
        readonly property bool overridden: !!entry && GlobalConfig.keybinds[entry.description]?.[entry.default] !== undefined

        function select(index: int): void {
            editor.index = index;
            chord = "";
            scanCode = 0;
            recording = false;
            resetting = false;
        }

        function update(value: var): void {
            if (Keybinds.update(entry, value, scanCode))
                close();
        }

        function recorded(value: string, scan: int): void {
            chord = value;
            scanCode = scan;
            recording = false;
        }

        onRecordingChanged: if (!recording) modifierCandidate = null

        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(root.width - root.Tokens.padding.large * 2, 510 * root.Tokens.scale)
        implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
        modal: true
        focus: true
        closePolicy: recording ? Popup.CloseOnPressOutside : Popup.CloseOnEscape | Popup.CloseOnPressOutside
        padding: root.Tokens.padding.large
        header: null
        footer: null
        onClosed: recording = false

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

            TextButton {
                id: recorder
                objectName: "shortcutRecorder"
                Layout.fillWidth: true
                Tokens.screen: root.Tokens.screen
                type: TextButton.Tonal
                text: editor.recording ? Tr.tr("Press a key or key combination")
                    : editor.chord ? root.chordLabel(editor.chord)
                    : editor.entry?.key ? root.chordLabel(editor.entry.key) : Tr.tr("Record shortcut")
                Accessible.name: Tr.tr("Record shortcut")
                onClicked: {
                    editor.resetting = false;
                    editor.modifierCandidate = null;
                    editor.recording = true;
                    forceActiveFocus();
                }
                Keys.onPressed: event => {
                    if (!editor.recording)
                        return;
                    event.accepted = true;
                    if (event.isAutoRepeat)
                        return;
                    const modifier = Bindings.sidedModifier(event);
                    if (modifier) {
                        const otherModifiers = (Qt.MetaModifier | Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier)
                            & event.modifiers & ~modifier.mask;
                        editor.modifierCandidate = !editor.modifierCandidate && !otherModifiers ? modifier : null;
                        return;
                    }
                    editor.modifierCandidate = null;
                    const chord = Bindings.capture(event);
                    if (chord)
                        editor.recorded(chord, event.nativeScanCode);
                }
                Keys.onReleased: event => {
                    if (!editor.recording)
                        return;
                    event.accepted = true;
                    const candidate = editor.modifierCandidate;
                    if (!event.isAutoRepeat && candidate?.key === event.key && candidate.scanCode === event.nativeScanCode)
                        editor.recorded(candidate.chord, candidate.scanCode);
                }
            }

            ShortcutInhibitor {
                window: root.QsWindow.window
                enabled: editor.opened
                onCancelled: editor.recording = false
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
                    disabled: editor.recording || !editor.entry?.key
                    onClicked: editor.update(false)
                }
                TextButton {
                    Tokens.screen: root.Tokens.screen
                    type: TextButton.Text
                    text: Tr.tr("Restore default shortcut")
                    disabled: editor.recording || !editor.overridden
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
                    disabled: editor.recording || !editor.chord || !!editor.conflict || editor.resetting
                    onClicked: editor.update(editor.chord)
                }
            }
        }
    }
}
