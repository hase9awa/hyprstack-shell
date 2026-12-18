// Disposable desktop-icons test display; never used by the desktop session.
//@ pragma IconTheme Adwaita
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Hyprstack
import qs.services
import qs.modules.background

ShellRoot {
    id: root
    settings.watchFiles: false
    Component.onCompleted: AnimationClock.activate()

    Binding {
        target: ShellState
        property: "shellRoot"
        value: root
    }

    Background {}

    function components(): var {
        return ShellState.componentsFor(Screens.screens[0]);
    }
    function viewFor(index: int): var {
        const parts = ShellState.componentsFor(Screens.screens[index]);
        return parts?.background ? parts.find("desktopIcons", parts.background.contentItem) : null;
    }
    function iconsFor(index: int): var {
        const parts = ShellState.componentsFor(Screens.screens[index]);
        return parts?.background ? parts.findMatching("^desktopIcon_", parts.background.contentItem) : [];
    }
    function view(): var {
        return root.viewFor(0);
    }
    function menu(): var {
        const parts = root.components();
        return parts?.background ? parts.find("desktopIconsMenu", parts.background.contentItem) : null;
    }
    function field(): var {
        const parts = root.components();
        return parts?.background ? parts.find("desktopIconsRenameField", parts.background.contentItem) : null;
    }
    function icons(): var {
        return root.iconsFor(0);
    }
    function picker(): var {
        const parts = root.components();
        return parts?.background ? parts.find("desktopIconsAppPicker", parts.background.contentItem) : null;
    }
    function appSearchField(): var {
        const parts = root.components();
        return parts?.background ? parts.find("desktopIconsAppSearch", parts.background.contentItem) : null;
    }
    function menuPanel(): var {
        const parts = root.components();
        return parts?.background ? parts.find("menuPanel", parts.background.contentItem) : null;
    }
    function sizeSlider(): var {
        const parts = root.components();
        return parts?.background ? parts.find("desktopIconSizeSlider", parts.background.contentItem) : null;
    }
    IpcHandler {
        target: "desktopIconsTest"

        function status(): string {
            const v = root.view();
            const m = root.menu();
            return JSON.stringify({
                view: !!v, enabled: DesktopIcons.enabled, visible: DesktopIcons.visible,
                stacking: Hypr.stacking, selection: v?.selection ?? [],
                layout: v?.layout ?? {}, menu: m?.expanded ?? false, menuPath: v?.menuPath ?? "",
                menuActions: (v?.menuItems ?? []).map(i => i.value),
                editing: v?.editing ?? false, editText: root.field()?.text ?? "",
                picker: root.picker()?.opened ?? false,
                appSearch: root.appSearchField()?.text ?? "",
                appChoices: (root.picker()?.choices ?? []).map(entry => entry.id),
                clipboard: DesktopIcons.clipboard,
                width: v?.width ?? 0, height: v?.height ?? 0,
                columns: v?.columns ?? 0, rows: v?.rows ?? 0,
                size: DesktopIcons.iconSize, sizeSlider: !!root.sizeSlider(),
                wantsKeyboard: v?.wantsKeyboard ?? false, hovered: v?.hovered ?? false,
                cell: {width: v?.cellWidth ?? 0, height: v?.cellHeight ?? 0,
                    left: v?.marginLeft ?? 0, top: v?.marginTop ?? 0},
                primary: DesktopIcons.primaryScreen,
                screens: Screens.screens.map((item, index) => ({name: item?.name ?? "null", view: !!root.viewFor(index),
                    icons: root.iconsFor(index).filter(icon => icon.visible).length})),
                icons: root.icons().map(i => ({name: i.objectName, path: i.path, label: i.displayName,
                    icon: i.iconUrl.toString(), x: i.x, y: i.y}))
            });
        }
        function rect(name: string): string {
            const item = root.icons().find(i => i.objectName === name);
            if (!item) return "null";
            const pos = item.mapToItem(null, item.width / 2, item.height / 2);
            return JSON.stringify({x: pos.x, y: pos.y});
        }
        function menuRect(): string {
            const panel = root.menuPanel();
            if (!panel) return "null";
            const pos = panel.mapToItem(null, 0, 0);
            return JSON.stringify({x: pos.x, y: pos.y, w: panel.width, h: panel.height});
        }
        function sliderRect(): string {
            const slider = root.sizeSlider();
            if (!slider) return "null";
            const pos = slider.mapToItem(null, 0, 0);
            return JSON.stringify({x: pos.x, y: pos.y, w: slider.width, h: slider.height});
        }
        function rename(path: string, name: string): void {
            const v = root.view();
            const editor = root.field();
            if (!v || !editor) return;
            v.startRename(path);
            editor.text = name;
            v.commitEdit();
        }
        function menuAt(path: string): void {
            const v = root.view();
            const item = root.icons().find(i => i.path === path);
            if (!v || !item) return;
            v.openMenu(item.x + item.width / 2, item.y + item.height / 2, path);
        }
        function closeMenu(): void {
            const menu = root.menu();
            if (menu) menu.expanded = false;
        }
        function emptyMenu(): void {
            const v = root.view();
            if (v) v.openMenu(v.width - 20, v.height - 20, "");
        }
        function action(value: string): void {
            root.view()?.runAction(value);
        }
        function setEditText(text: string): void {
            const editor = root.field();
            if (editor) editor.text = text;
        }
        function copy(): void {
            root.view()?.copySelection(false);
        }
        function paste(): void {
            root.view()?.pasteSelection();
        }
        function selectAll(): void {
            root.view()?.selectAll();
        }
        function clearSelection(): void {
            root.view()?.clearSelection();
        }
        function setIconSize(value: int): void {
            DesktopIcons.setSize(value);
        }
        function commit(): void {
            root.view()?.commitEdit();
        }
        function cancel(): void {
            root.view()?.cancelEdit();
        }
        function select(paths: string): void {
            const v = root.view();
            if (v) v.selection = paths ? paths.split("\n") : [];
        }
        function assign(screen: string, path: string, column: int, row: int): void {
            DesktopIcons.relocate(Screens.screens[0].name, screen, path, [column, row]);
        }
        function screenFor(path: string): string {
            return JSON.stringify({assigned: DesktopIcons.assignedScreen(path), saved: DesktopIcons.savedScreen(path)});
        }
        function clearPositions(): void {
            DesktopIcons.positions = {};
        }
        function moveInto(folder: string, paths: string): void {
            root.view()?.moveInto(folder, paths.split("\n"));
        }
        function openWith(path: string): void {
            root.view()?.startOpenWith(path, 120, 120);
        }
        function setAppSearch(text: string): void {
            const field = root.appSearchField();
            if (field) field.text = text;
        }
        function chooseApp(id: string): void {
            const picker = root.picker();
            if (!picker) return;
            const index = picker.choices.findIndex(entry => entry.id === id);
            if (index >= 0) picker.choose(index);
        }
        function launchApp(id: string): void {
            const entry = DesktopEntries.applications.values.find(item => item.id === id);
            if (entry) ThemeSync.launchEntry(entry);
        }
        function dropCell(screen: string, x: real, y: real): string {
            const monitor = Hypr.monitors.values.find(item => item.name === screen);
            const v = root.view();
            if (!monitor || !v) return "null";
            return JSON.stringify(v.cellOn(monitor, x, y));
        }
        function move(path: string, column: int, row: int): void {
            const v = root.view();
            const displaced = Object.keys(v?.layout ?? {}).find(p => p !== path
                && v.layout[p][0] === column && v.layout[p][1] === row) ?? "";
            DesktopIcons.moveTo(Screens.screens[0].name, path, [column, row],
                displaced, v?.layout[path]);
        }
        function trash(paths: string): void {
            root.view()?.trash(paths ? paths.split("\n") : []);
        }
        function toggle(value: bool): void {
            DesktopIcons.setEnabled(value);
        }
    }
}
