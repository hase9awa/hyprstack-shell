// Workspace bar integration fixture: private display and D-Bus only.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Hyprstack
import Hyprstack.Components
import qs.services
import qs.modules.drawers

ShellRoot {
    id: root
    settings.watchFiles: false
    Component.onCompleted: AnimationClock.activate()
    Binding { target: ShellState; property: "shellRoot"; value: root }
    Drawers {}
    Loader {
        id: switcher
        active: Hypr.layoutSwitching
        source: "modules/switcher/WindowSwitcher.qml"
    }
    FloatingWindow { id: client; title: "Workspace test client"; implicitWidth: 500; implicitHeight: 400; color: "#234567"; visible: true }
    property int snapshots: 0
    Connections {
        target: Hypr.extras
        function onClientsChanged(): void { root.snapshots++; }
    }
    function findItem(item: var, name: string): var {
        if (item.objectName === name) return item;
        for (const child of item.children ?? []) { const found = findItem(child, name); if (found) return found; }
        return null;
    }
    IpcHandler {
        target: "workspaceTest"
        function allowStacking(enabled: bool): void { Hypr.setLayoutSwitching(enabled); }
        function previewState(): string {
            const win = ShellState.componentsFor(Quickshell.screens[0]).rootWindow;
            const task = root.findItem(win.contentItem, "taskWithWindows");
            const controls = root.findItem(win.contentItem, "taskPreviewControls");
            const image = root.findItem(win.contentItem, "taskPreviewImage");
            const center = item => item.mapToItem(win.contentItem, item.width / 2, item.height / 2);
            return JSON.stringify({ task: task && center(task), open: task?.previewOpen,
                hovered: controls?.children[1]?.hovered, controls: controls?.visible && center(controls), count: controls?.children.length,
                above: !!controls && !!image && controls.mapToItem(image, 0, controls.height).y <= 0 });
        }
        function layoutState(): string {
            const bar = ShellState.componentsFor(Quickshell.screens[0])?.bar?.content;
            return JSON.stringify({ mode: Hypr.layoutMode, switching: Hypr.layoutSwitching,
                switcher: !!switcher.item, tasks: !!bar && !!root.findItem(bar, "taskbarTasks"),
                states: Object.keys(Hypr.windowStates).length });
        }
        function rename(title: string): void { client.title = title; }
        function titleState(): string {
            const window = Hypr.toplevels.values.find(t => t.title.startsWith("Workspace test client"));
            return JSON.stringify({ live: window?.title, snapshot: Hypr.clientData(window)?.title, count: root.snapshots });
        }
        function status(): string {
            return JSON.stringify(Quickshell.screens.map(screen => {
                const win = ShellState.componentsFor(screen)?.rootWindow;
                const bar = win?.bar?.content;
                const item = bar ? root.findItem(bar, "taskbarWorkspaces") : null;
                return {screen:screen.name, lua:Hypr.usingLua, layout:Hypr.layoutMode,
                    monitor:Hypr.monitorFor(screen)?.name, active:item?.activeWsId,
                    special:item?.onSpecial, raw:Hypr.monitorFor(screen)?.lastIpcObject.specialWorkspace,
                    fullscreen:win?.hasFullscreen, size:item ? [item.width,item.height] : [],
                    workspaceIds:item?.wsIds, entries:item?.workspaces.map(w => {
                        const pos = w.mapToItem(win.contentItem, w.width/2,w.LazyListView.visibleHeight/2);
                        return {id:w.ws,x:pos.x,y:pos.y,width:w.width,height:w.height};
                    })};
            }));
        }
    }
}
