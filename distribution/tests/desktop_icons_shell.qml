// Disposable desktop-icons test display; never used by the desktop session.
//@ pragma IconTheme Adwaita
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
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
    function view(): var {
        const parts = root.components();
        return parts?.background ? parts.find("desktopIcons", parts.background.contentItem) : null;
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
        const parts = root.components();
        return parts?.background ? parts.findMatching("^desktopIcon_", parts.background.contentItem) : [];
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
                clipboard: DesktopIcons.clipboard,
                width: v?.width ?? 0, height: v?.height ?? 0,
                columns: v?.columns ?? 0, rows: v?.rows ?? 0,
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
