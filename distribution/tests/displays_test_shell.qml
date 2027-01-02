// Display settings integration fixture: private display and D-Bus only.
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
        target: "displaysTest"

        function open(): void {
            win.visible = true;
        }

        function goto(page: int): void {
            nexus.nState.currentPageIdx = page;
        }

        function sub(idx: int): void {
            nexus.nState.openSubPage(idx);
        }

        function select(name: string): void {
            nexus.nState.selectedMonitor = name;
        }

        function apply(name: string, change: string): void {
            Monitors.apply(name, JSON.parse(change));
        }

        function refresh(): void {
            Monitors.refresh();
        }

        function setPrimary(name: string): void {
            Monitors.setPrimary(name);
        }

        function setNightLight(forced: string, schedule: string, start: string, end: string): void {
            GlobalConfig.display.nightLightEnabled = forced === "true";
            GlobalConfig.display.nightLightScheduleEnabled = schedule === "true";
            NightLight.setStartTime(start);
            NightLight.setEndTime(end);
        }

        function scheduleAt(value: string): bool {
            return NightLight.scheduledAt(value);
        }

        function setNightTemperature(value: int): void {
            GlobalConfig.display.nightLightTemperature = value;
        }

        function nightResetState(): string {
            const button = findItem(nexus, "nightLightResetTemperature");
            return JSON.stringify({
                found: button !== null,
                visible: button !== null && button.visible,
                disabled: button === null || button.disabled
            });
        }

        function clickNightTemperatureReset(): void {
            const button = findItem(nexus, "nightLightResetTemperature");
            if (button)
                button.clicked(null);
        }

        function autoArrange(): void {
            Monitors.autoArrange();
        }

        // Exercises the same path as a mouse drag: beginDrag/updateDrag/endDrag,
        // with the pointer's modifier flags supplied explicitly. dx/dy are in
        // logical pixels so the test does not depend on the canvas zoom level.
        function dragMonitor(name: string, dx: string, dy: string, precise: string): void {
            const layout = findItem(nexus, "monitorLayout");
            if (!layout) return;
            const p = layout.positionOf(name);
            layout.beginDrag(name, p.x, p.y);
            layout.updateDrag(Qt.point(parseFloat(dx) * layout.k, parseFloat(dy) * layout.k), precise === "true" ? Qt.ShiftModifier : 0);
            layout.endDrag();
        }

        function findItem(item: var, name: string): var {
            if (item.objectName === name) return item;
            for (const child of item.children ?? []) {
                const found = findItem(child, name);
                if (found) return found;
            }
            return null;
        }

        function backVisible(): bool {
            const button = findItem(nexus, "subPageBackButton");
            return button !== null && button.visible;
        }

        function nightSliderVisible(): bool {
            const slider = findItem(nexus, "nightLightTemperatureRow");
            return slider !== null && slider.visible;
        }

        function layoutRects(): string {
            const found = [];
            const walk = item => {
                if (item.objectName === "monitorLayoutRect")
                    found.push({name: item.monitorName ?? item.modelData?.name ?? item.modelData, x: item.x, y: item.y, width: item.width, height: item.height, visible: item.visible, primary: item.primary === true});
                for (const child of item.children ?? [])
                    walk(child);
            };
            walk(nexus);
            return JSON.stringify(found);
        }

        function layoutPrimaryBadge(): string {
            const badges = [];
            const walk = item => {
                if (item.objectName === "monitorPrimaryBadge")
                    badges.push(item);
                for (const child of item.children ?? [])
                    walk(child);
            };
            walk(nexus);
            const badge = badges.find(b => b.visible);
            return JSON.stringify({
                count: badges.length,
                visible: badge !== undefined,
                text: badge?.text ?? ""
            });
        }

        function back(): void {
            nexus.nState.closeSubPage();
        }

        function modeControlsEnabled(): bool {
            return ["displayResolution", "displayRefreshRate", "displayScale"].every(name => {
                const control = findItem(nexus, name);
                return control && control.enabled;
            });
        }

        function brightness(name: string): string {
            const monitor = Brightness.getMonitor(name);
            return JSON.stringify({ supported: monitor?.supported, visible: monitor?.showSlider, value: monitor?.brightness });
        }

        function status(): string {
            return JSON.stringify({
                visible: win.visible,
                page: nexus.nState.currentPageIdx,
                subpages: nexus.nState.subPageIdxStack,
                manualOutputs: Monitors.manualRules?.map(rule => rule.name) ?? null,
                outputs: Monitors.outputs.map(o => ({
                            name: o.name,
                            width: o.width,
                            height: o.height,
                            refreshRate: o.refreshRate,
                            scale: o.scale,
                            x: o.x,
                            y: o.y,
                            transform: o.transform,
                            disabled: o.disabled,
                            hdr: o.hardwareDetails?.hdr === true,
                            colour: o.colorManagementPreset,
                            format: o.currentFormat,
                            white: o.sdrMaxLuminance,
                            vrrPolicy: Monitors.vrrPolicy(o.name)
                        })),
                parsedMode: Monitors.parseMode(Monitors.recordFor("WAYLAND-1")?.mode ?? ""),
                nightLight: {
                    available: NightLight.available,
                    enabled: NightLight.enabled,
                    temperature: NightLight.temperature,
                    defaultTemperature: NightLight.defaultTemperature,
                    scheduleEnabled: NightLight.scheduleEnabled,
                    startTime: NightLight.startTime,
                    endTime: NightLight.endTime,
                    inSchedule: NightLight.inSchedule,
                    active: NightLight.active
                },
                lua: Hypr.usingLua
            });
        }
    }
}
