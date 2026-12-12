pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Hyprstack.Config
import Hyprstack.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common
import "../../../services/Keybinds.js" as Bindings
import "keyboard/KeyCapture.js" as KeyCapture
import "keyboard/KeybindCatalog.js" as Catalog

PageBase {
    id: root

    title: Tr.tr("Keyboard")
    objectName: "keyboardShortcutsPage"
    property string query
    readonly property var cfg: GlobalConfig.keyboard

    function translated(text: string): string {
        return Bindings.translateDescription(text, value => Tr.tr(value));
    }

    // ------------------------------------------------------------------
    // Layouts
    // ------------------------------------------------------------------
    readonly property var layoutList: Keyboard.layout.split(",").map(v => v.trim()).filter(v => v.length > 0)
    readonly property var availableLayouts: {
        const out = [];
        for (const [name, code] of Hypr.kbMap) {
            if (code.includes(",") || root.layoutList.includes(code))
                continue;
            out.push({ code: code, name: name });
        }
        out.sort((a, b) => a.name.localeCompare(b.name));
        return out;
    }

    function writeLayouts(list: var): void {
        root.cfg.kbLayout = list.join(",");
    }

    function addLayout(code: string): void {
        // XKB accepts four layouts at a time.
        if (code === "" || root.layoutList.includes(code) || root.layoutList.length >= 4)
            return;
        root.writeLayouts(root.layoutList.concat([code]));
    }

    function removeLayout(index: int): void {
        if (root.layoutList.length <= 1)
            return;
        const list = root.layoutList.slice();
        list.splice(index, 1);
        root.writeLayouts(list);
    }

    // The menu and its ~100 layout items are built on the first press
    // rather than while the page opens.
    function toggleAddMenu(): void {
        root.addMenuBuilt = true;
        if (addMenu.item)
            addMenu.item.expanded = !addMenu.item.expanded;
        else
            Qt.callLater(() => {
                if (addMenu.item)
                    addMenu.item.expanded = true;
            });
    }

    readonly property list<MenuItem> switchItems: [
        MenuItem {
            text: Tr.tr("Alt + Shift")
            value: "grp:alt_shift_toggle"
        },
        MenuItem {
            text: Tr.tr("Ctrl + Shift")
            value: "grp:ctrl_shift_toggle"
        },
        MenuItem {
            text: Tr.tr("Super + Space")
            value: "grp:win_space_toggle"
        },
        MenuItem {
            text: Tr.tr("None")
            value: "none"
        },
        MenuItem {
            text: Tr.tr("Keep the Hyprland default")
            value: ""
        }
    ]

    // ------------------------------------------------------------------
    // Shortcut overrides
    // ------------------------------------------------------------------
    function overrideIndex(id: string): int {
        const values = root.cfg.binds.values;
        for (let i = 0; i < values.length; ++i) {
            if (values[i].id === id)
                return i;
        }
        return -1;
    }

    function overrideKeys(id: string): var {
        const i = root.overrideIndex(id);
        return i >= 0 ? root.cfg.binds.at(i).keys : null;
    }

    function setOverride(id: string, keys: var): void {
        const i = root.overrideIndex(id);
        if (i >= 0)
            root.cfg.binds.at(i).keys = keys;
        else
            // The props map carries a JS array, which the list node refuses
            // for a QStringList, so the combos go on after the insert.
            root.cfg.binds.insert({ id: id }).keys = keys;
    }

    function resetOverride(id: string): void {
        const i = root.overrideIndex(id);
        if (i >= 0)
            root.cfg.binds.remove(i);
    }

    // ------------------------------------------------------------------
    // Rows: the catalogue first (editable), then the binds the catalogue
    // does not know about, shown as they are.
    // ------------------------------------------------------------------
    readonly property var rows: root.buildRows(Keybinds.bindings)

    function buildRows(groups: var): var {
        const claimed = new Set();
        const rows = [];
        // A shortcut the settings app owns is listed in its own section
        // below, so the bind it has in the compositor is claimed here
        // rather than surfacing again as an unknown, read-only row.
        for (let i = 0; i < root.cfg.shortcuts.count; i++) {
            const shortcut = root.cfg.shortcuts.at(i);
            const name = (shortcut.description ?? "").trim();
            const wanted = name !== "" ? name : (shortcut.command ?? "");
            if (wanted === "")
                continue; // no command, so keybinds.lua binds nothing
            for (const group of groups) {
                if (claimed.has(group))
                    continue;
                // keybinds.lua describes the bind with the name, or with
                // "Custom: <command>" while the name is empty, and
                // fromHyprland splits such a description back in two.
                const raw = group.category === "Custom" ? group.action
                    : group.category + ": " + group.action;
                if (raw === wanted) {
                    claimed.add(group);
                    break;
                }
            }
        }
        for (const entry of Catalog.entries) {
            const prefixes = entry.prefix === undefined ? null
                : Array.isArray(entry.prefix) ? entry.prefix : [entry.prefix];
            const matches = [];
            for (const group of groups) {
                if (claimed.has(group) || group.category !== entry.category)
                    continue;
                if (prefixes ? prefixes.some(p => group.action.startsWith(p)) : group.action === entry.action) {
                    claimed.add(group);
                    matches.push(group);
                }
            }
            rows.push({
                kind: "edit",
                id: entry.id,
                category: entry.category,
                action: entry.action,
                modifier: !!entry.modifier,
                suffixKey: entry.suffixKey ?? "",
                tail: entry.modifier ? (entry.suffixKey ? "" : " + 0–9") : "",
                group: matches[0] ?? null,
                matches: matches,
                defaults: entry.keys
            });
        }
        for (const group of groups) {
            if (claimed.has(group))
                continue;
            rows.push({
                kind: "live",
                id: "",
                category: group.category,
                action: group.action,
                shortcuts: group.shortcuts,
                submap: group.submap,
                group: group,
                matches: [group]
            });
        }
        return rows;
    }

    // A suffix row stores the whole "mods + SUPER_L" bind, so the fixed
    // suffix is dropped again for what the row shows.
    function stripSuffix(row: var, value: string): string {
        return row?.suffixKey && value.endsWith(" + " + row.suffixKey)
            ? value.slice(0, -(row.suffixKey.length + 3)) : value;
    }

    function comboLabel(row: var, value: string): string {
        return Bindings.translateShortcut(Bindings.formatCombo(root.stripSuffix(row, value)), t => Tr.tr(t));
    }

    // What the row shows: the stored override, else what the compositor
    // reports, else the variables.lua default.
    function combos(row: var): var {
        if (row.kind === "live")
            return row.shortcuts;
        const override = root.overrideKeys(row.id);
        if (override !== null) {
            if (row.modifier)
                return override.length === 1 ? [Bindings.formatCombo(root.stripSuffix(row, override[0])) + row.tail]
                    : override.map(v => Bindings.formatCombo(root.stripSuffix(row, v)));
            return override.map(v => Bindings.formatCombo(v));
        }
        const live = row.group ? row.group.shortcuts : [];
        if (row.modifier) {
            // The row stands for a modifier plus a workspace number, so a
            // mouse key cannot take the number's place.
            const keyboard = live.filter(v => !Bindings.isMouse(v));
            if (keyboard.length > 0)
                return [Bindings.formatCombo(root.stripSuffix(row,
                    row.suffixKey ? keyboard[0] : Bindings.modifierOf(keyboard[0]))) + row.tail];
            return row.defaults.filter(v => !Bindings.isMouse(v))
                .map(v => Bindings.formatCombo(root.stripSuffix(row, v)) + row.tail);
        }
        if (live.length > 0)
            return live;
        return row.defaults.map(v => Bindings.formatCombo(v));
    }

    // ------------------------------------------------------------------
    // Conflicting combinations
    // ------------------------------------------------------------------
    // A row can carry several combinations and a modifier row stands for a
    // whole family ("Super + 0–9"), so conflicts are compared on the concrete
    // combinations behind each row rather than on the text the row shows.
    readonly property var conflictMap: root.buildConflictMap()

    function rowKey(row: var): string {
        if (row.kind === "edit")
            return "row:" + row.id;
        const group = row.group;
        return group ? "live:" + group.category + "\n" + group.action + "\n" + group.submap
            : "live:" + row.action;
    }

    function expandModifierCombos(values: var, row: var): var {
        const out = [];
        for (const value of values) {
            if (row.suffixKey) {
                // A suffix row normally stores modifiers only, but a recorded
                // key combination already carries its own key.
                out.push(value.endsWith(" + " + row.suffixKey) || !Bindings.isModifierOnly(value)
                    ? value : value + " + " + row.suffixKey);
                continue;
            }
            for (let digit = 0; digit <= 9; ++digit)
                out.push(value + " + " + digit);
        }
        return out;
    }

    function liveCombos(row: var): var {
        const out = [];
        for (const group of row.matches ?? []) {
            for (const value of group.rawShortcuts ?? group.shortcuts) {
                if (!out.includes(value))
                    out.push(value);
            }
        }
        return out;
    }

    function concreteCombos(row: var): var {
        if (row.kind === "live")
            return row.group?.rawShortcuts ?? row.shortcuts;
        const override = root.overrideKeys(row.id);
        if (override !== null)
            return row.modifier ? root.expandModifierCombos(override, row) : override;
        const live = root.liveCombos(row);
        if (row.modifier)
            return live.length > 0 ? live : root.expandModifierCombos(row.defaults, row);
        return live.length > 0 ? live : row.defaults;
    }

    function buildConflictMap(): var {
        const map = new Map();
        const add = (owner, values) => {
            const seen = new Set();
            for (const value of values) {
                const combo = Bindings.canonical(value);
                if (combo === "" || seen.has(combo))
                    continue;
                seen.add(combo);
                if (!map.has(combo))
                    map.set(combo, []);
                map.get(combo).push(owner);
            }
        };
        for (const row of root.rows)
            add({ key: root.rowKey(row), row: row }, root.concreteCombos(row));
        for (let i = 0; i < root.cfg.shortcuts.count; ++i) {
            const shortcut = root.cfg.shortcuts.at(i);
            add({ key: "custom:" + i, customIndex: i, customLabel:
                (shortcut.description ?? "").trim() || (shortcut.command ?? "").trim() }, shortcut.keys ?? []);
        }
        return map;
    }

    function ownerLabel(owner: var): string {
        return owner.row ? root.translated(owner.row.action)
            : owner.customLabel || Tr.tr("Custom shortcut");
    }

    function otherLabels(selfKey: string, owners: var): var {
        const labels = [];
        for (const owner of owners ?? []) {
            if (owner.key === selfKey)
                continue;
            const label = root.ownerLabel(owner);
            if (!labels.includes(label))
                labels.push(label);
        }
        return labels;
    }

    function rowConflicts(row: var): var {
        const self = root.rowKey(row);
        const labels = [];
        for (const owners of Array.from(root.conflictMap.values())) {
            if (!owners.some(owner => owner.key === self))
                continue;
            for (const label of root.otherLabels(self, owners)) {
                if (!labels.includes(label))
                    labels.push(label);
            }
        }
        return labels;
    }

    function customConflicts(index: int): var {
        const self = "custom:" + index;
        const labels = [];
        for (const owners of Array.from(root.conflictMap.values())) {
            if (!owners.some(owner => owner.key === self))
                continue;
            for (const label of root.otherLabels(self, owners)) {
                if (!labels.includes(label))
                    labels.push(label);
            }
        }
        return labels;
    }

    function recordingOwnerKey(): string {
        return root.recordingCustom ? "custom:" + root.recordingIndex : "row:" + root.recordingId;
    }

    function comboConflicts(combo: string): var {
        return root.otherLabels(root.recordingOwnerKey(), root.conflictMap.get(Bindings.canonical(combo)) ?? []);
    }

    function rowMatches(row: var, query: string, translate): bool {
        if (query.trim() === "")
            return true;
        const entry = {
            category: row.category,
            action: row.action,
            shortcuts: root.combos(row),
            submap: row.submap ?? ""
        };
        if (Bindings.matches(entry, query, translate))
            return true;
        // The workspace number binds share one row, so their runtime
        // actions are searched as well.
        return row.matches.some(g => Bindings.matches({
            category: g.category,
            action: g.action,
            shortcuts: g.shortcuts,
            submap: g.submap
        }, query, translate));
    }

    readonly property var filtered: root.rows.filter(row => root.rowMatches(row, root.query, root.translated))

    function showCombos(row: var): string {
        return root.combos(row).map(v => Bindings.translateShortcut(v, text => Tr.tr(text))).join("   /   ");
    }

    // ------------------------------------------------------------------
    // Recording a combination
    // ------------------------------------------------------------------
    property string recordingId: ""
    // Add records into the existing list, the plain record button replaces it.
    property bool recordingAppend: false
    // The modifiers held so far while recording a modifier-only row; they
    // commit when the last one is released, so Super + Shift can be entered.
    property string modifierChord: ""
    property var heldModifierKeys: ({})
    // A recorded combination that another row already uses waits here for
    // Use anyway instead of replacing the binding silently.
    property string pendingCombo: ""
    readonly property var pendingConflicts: root.pendingCombo === "" ? []
        : root.comboConflicts(root.pendingCombo)
    property bool addMenuBuilt: false
    readonly property bool recording: recordingId !== ""
    readonly property bool recordingCustom: recordingId.startsWith("custom:")
    readonly property int recordingIndex: recordingCustom ? Number(recordingId.slice(7)) : -1
    readonly property var recordingEntry: recordingCustom ? null : Catalog.entries.find(e => e.id === recordingId) ?? null

    function startRecording(id: string, append: var): void {
        if (root.recording)
            return;
        root.recordingId = id;
        root.recordingAppend = append === true;
        root.modifierChord = "";
        root.heldModifierKeys = ({});
        root.forceActiveFocus();
        Keyboard.startCapture();
    }

    function stopRecording(): void {
        root.recordingId = "";
        root.recordingAppend = false;
        root.modifierChord = "";
        root.heldModifierKeys = ({});
        root.pendingCombo = "";
        Keyboard.endCapture();
    }

    function finishRecording(combo: string): void {
        if (root.comboConflicts(combo).length > 0) {
            root.pendingCombo = combo;
            return;
        }
        root.applyRecording(combo);
    }

    function applyRecording(combo: string): void {
        const id = root.recordingId;
        const append = root.recordingAppend;
        root.stopRecording();
        if (id.startsWith("custom:")) {
            const entry = root.cfg.shortcuts.at(Number(id.slice(7)));
            if (entry)
                entry.keys = append ? Bindings.appendCombo(entry.keys, combo) : [combo];
        } else if (append) {
            const row = root.rows.find(r => r.kind === "edit" && r.id === id);
            if (row)
                root.setOverride(id, Bindings.appendCombo(root.concreteCombos(row), combo));
        } else {
            root.setOverride(id, [combo]);
        }
        Keyboard.requestReload();
    }

    function removeRowCombo(row: var, combo: string): void {
        root.setOverride(row.id, Bindings.withoutCombo(root.concreteCombos(row), combo));
        Keyboard.requestReload();
    }

    function removeCustomCombo(index: int, combo: string): void {
        const entry = root.cfg.shortcuts.at(index);
        if (!entry)
            return;
        entry.keys = Bindings.withoutCombo(entry.keys, combo);
        Keyboard.requestReload();
    }

    function recordKey(event: var): void {
        if (!root.recording)
            return;
        event.accepted = true;
        if (event.key === Qt.Key_Escape && event.modifiers === Qt.NoModifier) {
            root.stopRecording();
            return;
        }
        root.pendingCombo = "";
        const entry = root.recordingEntry;
        if (entry?.modifier) {
            if (KeyCapture.isModifier(event.key)) {
                root.heldModifierKeys[event.key] = true;
                const mods = KeyCapture.modifierCombo(event);
                if (mods !== null)
                    root.modifierChord = mods;
                return;
            }
            // A suffix row is a full bind (launcher, dashboard), so a key
            // replaces the fixed suffix. The workspace rows keep taking
            // modifiers only: their digit is added by the row.
            if (!entry.suffixKey)
                return;
            const full = KeyCapture.combo(event);
            if (full !== null)
                root.finishRecording(full);
            return;
        }
        const combo = KeyCapture.combo(event);
        if (combo === null)
            return;
        root.finishRecording(combo);
    }

    // Mouse buttons and the wheel are part of the default binds, so the
    // recorder takes them too. The capture submap is already active, so
    // holding Super and clicking does not drag a window instead.
    function recordMouse(event: var): void {
        if (!root.recording || root.recordingEntry?.modifier)
            return;
        event.accepted = true;
        root.pendingCombo = "";
        const key = KeyCapture.mouseButton(event.button);
        if (key !== null)
            root.finishRecording(KeyCapture.pointerCombo(event.modifiers, key));
    }

    function recordWheel(event: var): void {
        if (!root.recording || root.recordingEntry?.modifier)
            return;
        event.accepted = true;
        root.pendingCombo = "";
        const key = KeyCapture.wheelKey(event.angleDelta);
        if (key !== null)
            root.finishRecording(KeyCapture.pointerCombo(event.modifiers, key));
    }

    // A modifier row commits when the last modifier is released, so the
    // whole chord can be built up first.
    function releaseKey(event: var): void {
        if (!root.recording || !root.recordingEntry?.modifier || root.modifierChord === "")
            return;
        event.accepted = true;
        delete root.heldModifierKeys[event.key];
        if (Object.keys(root.heldModifierKeys).length > 0 && event.modifiers !== Qt.NoModifier)
            return;
        const entry = root.recordingEntry;
        root.finishRecording(root.modifierChord + (entry.suffixKey ? " + " + entry.suffixKey : ""));
    }

    focus: root.recording
    Keys.onPressed: event => root.recordKey(event)
    Keys.onReleased: event => root.releaseKey(event)

    Component.onCompleted: Keybinds.reload()
    Component.onDestruction: {
        if (root.recording)
            Keyboard.endCapture();
    }

    component ComboChip: RowLayout {
        id: chip

        required property string modelData
        property string label: Bindings.translateShortcut(Bindings.formatCombo(modelData), t => Tr.tr(t))

        signal removed

        spacing: Tokens.spacing.extraSmall / 2

        StyledText {
            Layout.alignment: Qt.AlignVCenter
            text: chip.label
            color: Colours.palette.m3primary
            font: Tokens.font.body.small
        }

        IconButton {
            Layout.alignment: Qt.AlignVCenter
            icon: "close"
            type: IconButton.Text
            onClicked: chip.removed()
            Accessible.name: Tr.tr("Remove shortcut")
        }
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Layouts
        SectionHeader {
            first: true
            text: Tr.tr("Layouts")
        }

        ConnectedRect {
            objectName: "keyboardLayouts"
            first: true
            Layout.fillWidth: true
            implicitHeight: layoutRow.implicitHeight + Tokens.padding.medium * 2

            RowLayout {
                id: layoutRow

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.small

                Repeater {
                    model: root.layoutList

                    delegate: RowLayout {
                        id: chip

                        required property string modelData
                        required property int index

                        spacing: Tokens.spacing.extraSmall

                        StyledRect {
                            implicitWidth: chipLabel.implicitWidth + Tokens.padding.medium * 2
                            implicitHeight: chipLabel.implicitHeight + Tokens.padding.small * 2
                            radius: Tokens.rounding.medium
                            color: Colours.tPalette.m3secondaryContainer

                            StyledText {
                                id: chipLabel

                                anchors.centerIn: parent
                                text: chip.modelData.toUpperCase()
                                font: Tokens.font.label.large
                                color: Colours.palette.m3onSecondaryContainer
                            }
                        }

                        IconButton {
                            visible: root.layoutList.length > 1
                            icon: "close"
                            type: IconButton.Text
                            padding: Tokens.padding.extraSmall / 2
                            onClicked: root.removeLayout(chip.index)
                            Accessible.name: Tr.tr("Remove layout")
                        }
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                IconButton {
                    id: addLayoutBtn

                    objectName: "keyboardAddLayout"
                    visible: root.availableLayouts.length > 0
                    icon: "add"
                    type: IconButton.Tonal
                    onClicked: root.toggleAddMenu()
                    Accessible.name: Tr.tr("Add layout")
                }
            }

            // The menu overlay reparents itself to the window and takes the
            // window's size, so it must stay outside the row: inside it the
            // row's implicit height would follow the window and stretch the
            // box far beyond the chips. It stays inactive, together with the
            // Variants that fill it, until the button is pressed.
            Loader {
                id: addMenu

                objectName: "keyboardAddLayoutMenu"
                active: addLayoutBtn.visible && root.addMenuBuilt
                sourceComponent: Menu {
                    attachTo: addLayoutBtn
                    items: layoutVariants.instances
                    marginY: Tokens.spacing.small
                    active: null
                    onItemSelected: item => root.addLayout(item.value)
                }
            }

            Variants {
                id: layoutVariants

                model: root.addMenuBuilt ? root.availableLayouts : []

                MenuItem {
                    required property var modelData

                    text: modelData.name
                    value: modelData.code
                }
            }
        }

        SelectRow {
            objectName: "keyboardSwitchLayout"
            label: Tr.tr("Switch layout")
            subtext: Tr.tr("The combination that switches between keyboard layouts")
            menuItems: root.switchItems
            fallbackText: Tr.tr("Custom")
            active: root.switchItems.find(i => i.value === Keyboard.options) ?? null
            onSelected: item => root.cfg.kbOptions = item.value
        }

        ToggleRow {
            objectName: "keyboardNumLock"
            text: Tr.tr("Num Lock on startup")
            subtext: Tr.tr("Turn Num Lock on when the session starts")
            checked: Keyboard.numlock
            onToggled: root.cfg.numlock = checked ? KeyTriState.On : KeyTriState.Off
            last: true
        }

        // Typing
        SectionHeader {
            text: Tr.tr("Typing")
        }

        StepperRow {
            objectName: "keyboardRepeatDelay"
            first: true
            label: Tr.tr("Repeat delay")
            subtext: Tr.tr("Milliseconds before a held key starts repeating")
            value: Keyboard.repeatDelay
            from: 0
            to: 1000
            stepSize: 25
            onMoved: v => root.cfg.repeatDelay = Math.round(v)
        }

        StepperRow {
            objectName: "keyboardRepeatRate"
            last: true
            label: Tr.tr("Repeat rate")
            subtext: Tr.tr("Keystrokes per second while a key is held")
            value: Keyboard.repeatRate
            from: 1
            to: 100
            stepSize: 1
            onMoved: v => root.cfg.repeatRate = Math.round(v)
        }

        // Shortcuts
        SectionHeader {
            text: Tr.tr("Shortcuts")
        }

        StyledText {
            Layout.fillWidth: true
            text: Tr.tr("Current Hyprland shortcuts. Super is the Windows/Meta key.")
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

        Repeater {
            model: root.filtered

            ColumnLayout {
                id: entry

                required property var modelData
                required property int index
                readonly property var row: entry.modelData
                readonly property bool edit: entry.row.kind === "edit"
                readonly property bool overridden: entry.edit && root.overrideKeys(entry.row.id) !== null
                readonly property bool recordingThis: entry.edit && root.recordingId === entry.row.id
                readonly property var conflicts: root.rowConflicts(entry.row)

                Layout.fillWidth: true
                spacing: 0

                SectionHeader {
                    visible: entry.index === 0 || root.filtered[entry.index - 1].category !== entry.row.category
                    first: entry.index === 0
                    text: Tr.tr(entry.row.category)
                }

                ConnectedRect {
                    objectName: entry.edit ? "keyboardShortcut_" + entry.row.id : "keyboardShortcut_live_" + entry.index
                    Layout.fillWidth: true
                    first: entry.index === 0 || root.filtered[entry.index - 1].category !== entry.row.category
                    last: entry.index === root.filtered.length - 1 || root.filtered[entry.index + 1].category !== entry.row.category
                    implicitHeight: (entry.recordingThis ? recordingRow : normalRow).implicitHeight + Tokens.padding.medium * 2

                    // Behind the row: the text does not take mouse events,
                    // while Clear and Cancel stay clickable above it.
                    MouseArea {
                        anchors.fill: parent
                        visible: entry.recordingThis && !entry.row.modifier
                        enabled: visible
                        acceptedButtons: Qt.AllButtons
                        onPressed: event => root.recordMouse(event)
                        onWheel: event => root.recordWheel(event)
                    }

                    RowLayout {
                        id: recordingRow

                        visible: entry.recordingThis
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Tokens.padding.largeIncreased
                        anchors.rightMargin: Tokens.padding.largeIncreased
                        spacing: Tokens.spacing.medium

                        StyledText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: root.pendingCombo !== ""
                                ? Tr.tr("Already used by: %1. Press another combination or Esc.").arg(root.pendingConflicts.join(", "))
                                : entry.row.modifier ? (root.modifierChord !== ""
                                    ? Tr.tr("Held: %1. Release to apply. Esc cancels.").arg(Bindings.formatCombo(root.modifierChord))
                                    : entry.row.suffixKey ? Tr.tr("Press the modifiers or a key combination. Esc cancels.")
                                    : Tr.tr("Press the modifiers. Esc cancels."))
                                : Tr.tr("Press a key or mouse combination. Esc cancels.")
                            color: root.pendingCombo !== "" ? Colours.palette.m3error : Colours.palette.m3primary
                            font: Tokens.font.body.small
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        }

                        IconTextButton {
                            visible: root.pendingCombo !== ""
                            text: Tr.tr("Use anyway")
                            type: IconTextButton.Text
                            onClicked: root.applyRecording(root.pendingCombo)
                        }

                        IconTextButton {
                            visible: root.pendingCombo === ""
                            text: Tr.tr("Clear")
                            type: IconTextButton.Text
                            onClicked: {
                                root.setOverride(entry.row.id, []);
                                root.stopRecording();
                                Keyboard.requestReload();
                            }
                        }

                        IconTextButton {
                            text: Tr.tr("Cancel")
                            type: IconTextButton.Text
                            onClicked: root.stopRecording()
                        }
                    }

                    RowLayout {
                        id: normalRow

                        visible: !entry.recordingThis
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Tokens.padding.largeIncreased
                        anchors.rightMargin: Tokens.padding.largeIncreased
                        spacing: Tokens.spacing.medium

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 0

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: root.translated(entry.row.action)
                                textFormat: Text.PlainText
                                font: Tokens.font.body.small
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            }
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                visible: (entry.row.kind === "live" || (entry.row.modifier && !entry.row.suffixKey))
                                    && root.showCombos(entry.row) !== ""
                                text: root.showCombos(entry.row)
                                textFormat: Text.PlainText
                                color: Colours.palette.m3primary
                                font: Tokens.font.body.small
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            }
                            Flow {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: Tokens.spacing.small
                                visible: entry.edit && (!entry.row.modifier || entry.row.suffixKey)

                                Repeater {
                                    model: entry.edit && (!entry.row.modifier || entry.row.suffixKey)
                                        ? root.concreteCombos(entry.row) : []

                                    delegate: ComboChip {
                                        id: combo

                                        label: root.comboLabel(entry.row, combo.modelData)
                                        onRemoved: root.removeRowCombo(entry.row, combo.modelData)
                                    }
                                }
                            }
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                visible: entry.conflicts.length > 0
                                text: Tr.tr("Also used by: %1").arg(entry.conflicts.join(", "))
                                color: Colours.palette.m3error
                                font: Tokens.font.label.small
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            }
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                visible: entry.edit && root.showCombos(entry.row) === ""
                                text: Tr.tr("Not bound")
                                color: Colours.palette.m3outline
                                font: Tokens.font.label.small
                            }
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                visible: !entry.edit
                                text: Tr.tr("Defined in your Hyprland configuration; change it there")
                                color: Colours.palette.m3outline
                                font: Tokens.font.label.small
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            }
                        }

                        IconButton {
                            visible: entry.edit
                            icon: "keyboard"
                            type: IconButton.Tonal
                            onClicked: root.startRecording(entry.row.id)
                            Accessible.name: Tr.tr("Change shortcut")
                        }

                        IconButton {
                            visible: entry.edit && (!entry.row.modifier || entry.row.suffixKey)
                            icon: "add"
                            type: IconButton.Tonal
                            onClicked: root.startRecording(entry.row.id, true)
                            Accessible.name: Tr.tr("Add shortcut")
                        }

                        IconButton {
                            visible: entry.overridden
                            icon: "restart_alt"
                            type: IconButton.Tonal
                            onClicked: {
                                root.resetOverride(entry.row.id);
                                Keyboard.requestReload();
                            }
                            Accessible.name: Tr.tr("Restore default")
                        }
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: !!Keybinds.error || (!Keybinds.loading && !root.filtered.length)
            text: Keybinds.error ? Tr.tr(Keybinds.error) : Tr.tr("No matching shortcuts")
            color: Keybinds.error ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
        }

        // Custom shortcuts
        SectionHeader {
            text: Tr.tr("Custom shortcuts")
        }

        Repeater {
            model: root.cfg.shortcuts.values

            ColumnLayout {
                id: shortcut

                required property var modelData
                required property int index
                readonly property var comboKeys: shortcut.modelData.keys ?? []
                readonly property var conflicts: root.customConflicts(shortcut.index)

                Layout.fillWidth: true
                spacing: 0

                ConnectedRect {
                    objectName: "keyboardCustomShortcut_" + shortcut.index
                    first: true
                    Layout.fillWidth: true
                    implicitHeight: shortcutRow.implicitHeight + Tokens.padding.medium * 2

                    RowLayout {
                        id: shortcutRow

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Tokens.padding.largeIncreased
                        anchors.rightMargin: Tokens.padding.largeIncreased
                        spacing: Tokens.spacing.medium

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 0

                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: (shortcut.modelData.description ?? "") !== "" ? shortcut.modelData.description : Tr.tr("Custom shortcut")
                                textFormat: Text.PlainText
                                font: Tokens.font.body.small
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            }
                            Flow {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: Tokens.spacing.small

                                Repeater {
                                    model: shortcut.comboKeys

                                    delegate: ComboChip {
                                        id: customCombo

                                        onRemoved: root.removeCustomCombo(shortcut.index, customCombo.modelData)
                                    }
                                }
                            }
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                visible: shortcut.conflicts.length > 0
                                text: Tr.tr("Also used by: %1").arg(shortcut.conflicts.join(", "))
                                color: Colours.palette.m3error
                                font: Tokens.font.label.small
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            }
                            StyledText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                visible: shortcut.comboKeys.length === 0
                                text: Tr.tr("Not bound")
                                color: Colours.palette.m3outline
                                font: Tokens.font.label.small
                            }
                        }

                        IconButton {
                            icon: "keyboard"
                            type: IconButton.Tonal
                            onClicked: root.startRecording("custom:" + shortcut.index)
                            Accessible.name: Tr.tr("Change shortcut")
                        }

                        IconButton {
                            icon: "add"
                            type: IconButton.Tonal
                            onClicked: root.startRecording("custom:" + shortcut.index, true)
                            Accessible.name: Tr.tr("Add shortcut")
                        }

                        IconButton {
                            icon: "delete"
                            type: IconButton.Tonal
                            onClicked: {
                                root.cfg.shortcuts.remove(shortcut.index);
                                Keyboard.requestReload();
                            }
                            Accessible.name: Tr.tr("Remove shortcut")
                        }
                    }
                }

                TextFieldRow {
                    objectName: "keyboardCommand_" + shortcut.index
                    label: Tr.tr("Command")
                    subtext: Tr.tr("Run when the combination is pressed")
                    placeholderText: Tr.tr("e.g. kitty")
                    value: shortcut.modelData.command ?? ""
                    onEditingFinished: v => {
                        if (v !== (shortcut.modelData.command ?? "")) {
                            shortcut.modelData.command = v;
                            Keyboard.requestReload();
                        }
                    }
                }

                TextFieldRow {
                    objectName: "keyboardName_" + shortcut.index
                    last: true
                    label: Tr.tr("Name")
                    placeholderText: Tr.tr("e.g. Open terminal")
                    value: shortcut.modelData.description ?? ""
                    onEditingFinished: v => {
                        if (v !== (shortcut.modelData.description ?? "")) {
                            shortcut.modelData.description = v;
                            Keyboard.requestReload();
                        }
                    }
                }
            }
        }

        RowButton {
            first: root.cfg.shortcuts.count === 0
            last: true
            objectName: "keyboardAddShortcut"
            icon: "add"
            text: Tr.tr("Add shortcut")
            onClicked: {
                // keys stays on the default empty list: a JS array in the
                // props map is not accepted for a QStringList.
                root.cfg.shortcuts.insert({ command: "", description: "" });
                Keyboard.requestReload();
            }
        }

        IconTextButton {
            objectName: "keyboardRestoreDefaults"
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Tokens.spacing.small
            icon: "restore"
            text: Tr.tr("Restore defaults")
            type: IconTextButton.Text
            onClicked: {
                GlobalConfig.resetOption("keyboard");
                Keyboard.requestReload();
            }
        }
    }
}
