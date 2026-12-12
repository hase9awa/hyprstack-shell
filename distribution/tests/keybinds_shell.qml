// Keyboard settings integration fixture: private display and D-Bus only.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Hyprstack
import Hyprstack.Components
import Hyprstack.Config
import qs.services
import qs.modules.nexus

ShellRoot {
    id: root

    settings.watchFiles: false
    Component.onCompleted: AnimationClock.activate()

    Binding {
        target: ShellState
        property: "shellRoot"
        value: root
    }

    FloatingWindow {
        id: win

        visible: false
        implicitWidth: 1000
        implicitHeight: 720
        color: "#202020"

        Nexus {
            id: nexus

            anchors.fill: parent
            nState.screen: win.screen
            nState.isWindow: true
        }
    }

    IpcHandler {
        target: "keybindsTest"

        function open(): void {
            win.visible = true;
        }

        function goto(page: int): void {
            nexus.nState.currentPageIdx = page;
        }

        function findItem(item: var, name: string): var {
            if (item.objectName === name) return item;
            for (const child of item.children ?? []) {
                const found = findItem(child, name);
                if (found) return found;
            }
            return null;
        }

        // The visible text under an item, used to tell the shortcut rows
        // apart without depending on the UI language.
        function texts(item: var): var {
            const found = [];
            const walk = node => {
                if (typeof node.text === "string" && node.visible !== false)
                    found.push(node.text);
                for (const child of node.children ?? [])
                    walk(child);
            };
            walk(item);
            return found;
        }

        function rows(prefix: string): var {
            const found = [];
            const walk = node => {
                const name = typeof node.objectName === "string" ? node.objectName : "";
                if (name.startsWith(prefix)) {
                    // The row itself is the delegate's rect; the conflict
                    // labels live on the delegate around it.
                    const conflicts = node.parent && node.parent.conflicts ? node.parent.conflicts : [];
                    found.push({ name: name, texts: texts(node), conflicts: conflicts });
                    return;
                }
                for (const child of node.children ?? [])
                    walk(child);
            };
            walk(nexus);
            return found;
        }

        function field(name: string): var {
            const row = findItem(nexus, name);
            return row ? row.field.text : null;
        }

        function setField(name: string, value: string): void {
            const row = findItem(nexus, name);
            if (!row) return;
            row.field.text = value;
            row.editingFinished(value);
        }

        function click(name: string): void {
            const item = findItem(nexus, name);
            if (item)
                item.clicked(null);
        }

        // A suffix row (the launcher) must take a full combination, not just
        // the modifier that was pressed first.
        function recordLauncher(): void {
            const page = findItem(nexus, "keyboardShortcutsPage");
            if (!page)
                return;
            page.startRecording("kbLauncher");
            page.recordKey({ key: Qt.Key_Super_L, modifiers: Qt.MetaModifier, accepted: false });
            page.recordKey({ key: Qt.Key_F7, modifiers: Qt.MetaModifier, accepted: false });
            if (page.pendingCombo !== "")
                page.applyRecording(page.pendingCombo);
        }

        function status(): string {
            const layouts = findItem(nexus, "keyboardLayouts");
            const menu = findItem(nexus, "keyboardAddLayoutMenu");
            return JSON.stringify({
                visible: win.visible,
                page: nexus.nState.currentPageIdx,
                layoutsHeight: layouts ? layouts.height : -1,
                rows: rows("keyboardShortcut_"),
                custom: rows("keyboardCustomShortcut_"),
                command: field("keyboardCommand_0"),
                name: field("keyboardName_0"),
                restore: findItem(nexus, "keyboardRestoreDefaults") !== null,
                search: (findItem(nexus, "keyboardShortcutsSearch") ?? {}).text ?? "",
                // The layout menu must not exist until its button is pressed.
                menuBuilt: !!(menu && menu.item),
                menuExpanded: !!(menu && menu.item && menu.item.expanded),
                menuItems: (menu && menu.item && menu.item.items) ? menu.item.items.length : 0
            });
        }
    }
}
