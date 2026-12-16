import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.components.controls
import "../../../services/Keybinds.js" as Bindings

// Captures a key combination for the shortcut editors. The owner decides what
// to do with the result; the recorder only keeps the focus and inhibitor
// bookkeeping while it listens.
TextButton {
    id: root

    property bool recording
    property string chord
    property var modifierCandidate: null

    signal recorded(string chord, int scanCode)
    signal started()

    function start(): void {
        modifierCandidate = null;
        recording = true;
        started();
        forceActiveFocus();
    }

    onClicked: {
        if (!recording)
            start();
    }

    onRecordingChanged: if (!recording) modifierCandidate = null

    Keys.onPressed: event => {
        if (!root.recording)
            return;
        event.accepted = true;
        if (event.isAutoRepeat)
            return;
        const modifier = Bindings.sidedModifier(event);
        if (modifier) {
            const otherModifiers = (Qt.MetaModifier | Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier)
                & event.modifiers & ~modifier.mask;
            root.modifierCandidate = !root.modifierCandidate && !otherModifiers ? modifier : null;
            return;
        }
        root.modifierCandidate = null;
        const chord = Bindings.capture(event);
        if (chord) {
            root.chord = chord;
            root.recording = false;
            root.recorded(chord, event.nativeScanCode);
        }
    }
    Keys.onReleased: event => {
        if (!root.recording)
            return;
        event.accepted = true;
        const candidate = root.modifierCandidate;
        if (!event.isAutoRepeat && candidate?.key === event.key && candidate.scanCode === event.nativeScanCode) {
            root.chord = candidate.chord;
            root.recording = false;
            root.recorded(candidate.chord, candidate.scanCode);
        }
    }

    ShortcutInhibitor {
        window: root.QsWindow.window
        enabled: root.recording
        onCancelled: root.recording = false
    }
}
