pragma ComponentBehavior: Bound

import QtQuick
import Hyprstack.Config
import Hyprstack.I18n
import qs.components
import qs.services

// Arrangement canvas: drag screens with the mouse, nudge them with the arrow
// keys. Placement is free in both axes; edges magnetise to their neighbours
// within snapPx of canvas pixels (GNOME/KDE style), so screens end up in a
// row or column without ever overlapping. Holding Shift while dragging turns
// the magnetism off and places the screen exactly under the cursor. A drag is
// clamped to the visible field so the layout can never disappear off-screen.
StyledRect {
    id: root

    objectName: "monitorLayout"

    // Selection lives on the canvas, not on a delegate: the repeater only
    // rebuilds when outputs appear or disappear, and focus must survive that.
    property string focusedName: ""

    // Positions committed by a drop but not confirmed by the compositor yet.
    // They keep the rect where the user left it until hyprctl reports the
    // same coordinates, instead of letting it jump back mid-flight.
    property var pendingMoves: ({})

    // { name, sx, sy } while a drag is in flight: the preview is derived from
    // the pointer delta, so a refresh of the monitor list cannot move the rect.
    property var drag: null
    property point dragTarget: Qt.point(0, 0)
    readonly property bool dragging: drag !== null

    // Stable model: only membership changes recreate the delegates. Positions
    // are read reactively, so applying a move never rebuilds a rect.
    property list<string> monitorNames: []

    // Canvas transform. Refitted only when the view cannot show the content,
    // never animated: an animated refit slides the base under the cursor and
    // reads as the screen being dragged out of the hand.
    property real k: 0.1
    property real offsetX: 0
    property real offsetY: 0

    readonly property real padding: Tokens.padding.large
    // Magnetic threshold in canvas pixels; converted to logical pixels with k
    // so it feels the same at every zoom level.
    readonly property real snapPx: 10

    onMonitorNamesChanged: {
        if (!dragging)
            fitToContent();
    }

    onWidthChanged: {
        if (!dragging)
            fitToContent();
    }

    onHeightChanged: {
        if (!dragging)
            fitToContent();
    }

    // StackView resizes and hides pages during transitions; a fit computed
    // against a mid-transition width leaves the rects outside the field.
    onVisibleChanged: {
        if (visible && !dragging)
            Qt.callLater(root.fitToContent);
    }

    Component.onCompleted: {
        updateNames();
        fitToContent();
        Qt.callLater(root.fitToContent);
    }

    function enabledOutputs(): list<var> {
        return Monitors.outputs.filter(o => !o.disabled && o.width > 0);
    }

    function updateNames(): void {
        const next = enabledOutputs().map(o => o.name);
        if (next.length !== monitorNames.length || next.some((name, i) => name !== monitorNames[i]))
            monitorNames = next;
    }

    function info(name: string): var {
        return Monitors.output(name);
    }

    function logicalSizeOf(name: string): size {
        const o = info(name);
        if (!o)
            return Qt.size(1, 1);
        const swapped = (o.transform ?? 0) % 2 === 1;
        const scale = o.scale || 1;
        return Qt.size((swapped ? o.height : o.width) / scale, (swapped ? o.width : o.height) / scale);
    }

    function positionOf(name: string): point {
        if (drag && drag.name === name)
            return dragTarget;
        const pending = pendingMoves[name];
        if (pending)
            return Qt.point(pending.x, pending.y);
        const o = info(name);
        return o ? Qt.point(o.x, o.y) : Qt.point(0, 0);
    }

    function contentBounds(): var {
        let minX = Infinity;
        let minY = Infinity;
        let maxX = -Infinity;
        let maxY = -Infinity;
        for (const name of monitorNames) {
            const p = positionOf(name);
            const s = logicalSizeOf(name);
            minX = Math.min(minX, p.x);
            minY = Math.min(minY, p.y);
            maxX = Math.max(maxX, p.x + s.width);
            maxY = Math.max(maxY, p.y + s.height);
        }
        if (!isFinite(minX))
            return {
                x: 0,
                y: 0,
                w: 1,
                h: 1
            };
        return {
            x: minX,
            y: minY,
            w: Math.max(1, maxX - minX),
            h: Math.max(1, maxY - minY)
        };
    }

    function fitToContent(): void {
        // Mid-transition widths are meaningless; wait for a real layout.
        if (width < 200 || height <= padding * 2 || dragging)
            return;
        const b = contentBounds();
        k = Math.min(1, (width - padding * 2) / b.w, (height - padding * 2) / b.h);
        offsetX = (width - b.w * k) / 2 - b.x * k;
        offsetY = (height - b.h * k) / 2 - b.y * k;
    }

    function inView(): bool {
        if (width < 200 || height <= padding * 2)
            return true;
        const b = contentBounds();
        return b.x * k + offsetX >= padding - 0.5 && b.y * k + offsetY >= padding - 0.5 && (b.x + b.w) * k + offsetX <= width - padding + 0.5 && (b.y + b.h) * k + offsetY <= height - padding + 0.5;
    }

    // Refit only when the arrangement would otherwise sit outside the field;
    // a settled layout keeps its transform so the canvas never drifts on its own.
    function ensureVisible(): void {
        if (dragging || monitorNames.length === 0)
            return;
        if (!inView())
            fitToContent();
    }

    function intersects(a: var, b: var): bool {
        return a.x < b.x + b.w && a.x + a.w > b.x && a.y < b.y + b.h && a.y + a.h > b.y;
    }

    function rectAt(p: point, s: size): var {
        return {
            x: p.x,
            y: p.y,
            w: s.width,
            h: s.height
        };
    }

    // Smallest shift within the threshold, or none: magnetism must never move
    // a screen the user placed deliberately far from its neighbours.
    function bestShift(candidates: list<real>, threshold: real): real {
        let best = 0;
        let distance = threshold;
        for (const delta of candidates) {
            if (Math.abs(delta) <= distance) {
                distance = Math.abs(delta);
                best = delta;
            }
        }
        return best;
    }

    // Edge magnetism in logical pixels: butt joints (left→right, top→bottom)
    // and parallel edge alignment, evaluated per axis so a screen can be
    // dropped into a row and still sit at any vertical offset.
    function magnetise(pos: point, name: string): point {
        const s = logicalSizeOf(name);
        const threshold = Math.max(4, root.snapPx / Math.max(root.k, 0.0001));
        let x = pos.x;
        let y = pos.y;
        let dx = 0;
        let dy = 0;
        for (const other of monitorNames) {
            if (other === name)
                continue;
            const op = positionOf(other);
            const os = logicalSizeOf(other);
            dx = bestShift([
                op.x + os.width - x,
                op.x - (x + s.width),
                op.x - x,
                op.x + os.width - (x + s.width)
            ], threshold);
            dy = bestShift([
                op.y + os.height - y,
                op.y - (y + s.height),
                op.y - y,
                op.y + os.height - (y + s.height)
            ], threshold);
            x += dx;
            y += dy;
        }
        return Qt.point(Math.round(x), Math.round(y));
    }

    // A drop that lands on a neighbour slides out along the axis of least
    // penetration — the dragged screen moves, its neighbours never do.
    function resolveOverlap(pos: point, name: string): point {
        const s = logicalSizeOf(name);
        let p = Qt.point(Math.round(pos.x), Math.round(pos.y));
        for (let guard = 0; guard < 12; guard++) {
            const hit = monitorNames.find(other => other !== name && !info(other)?.disabled && intersects(rectAt(p, s), rectAt(positionOf(other), logicalSizeOf(other))));
            if (!hit)
                break;
            const hp = positionOf(hit);
            const hs = logicalSizeOf(hit);
            const exits = [{
                    delta: hp.x + hs.width - p.x,
                    x: hp.x + hs.width,
                    y: p.y
                }, {
                    delta: p.x + s.width - hp.x,
                    x: hp.x - s.width,
                    y: p.y
                }, {
                    delta: hp.y + hs.height - p.y,
                    x: p.x,
                    y: hp.y + hs.height
                }, {
                    delta: p.y + s.height - hp.y,
                    x: p.x,
                    y: hp.y - hs.height
                }];
            const best = exits.reduce((a, b) => Math.abs(b.delta) < Math.abs(a.delta) ? b : a);
            p = Qt.point(Math.round(best.x), Math.round(best.y));
        }
        return p;
    }

    // A drag must not run away into empty space: panning the camera after the
    // pointer pushed the screen far away used to leave the rest of the layout
    // (and eventually the focused screen) outside the field. Clamp instead, so
    // every screen stays visible and auto-arrange is never needed just to
    // find the layout again.
    function clampToCanvas(pos: point, name: string): point {
        const s = logicalSizeOf(name);
        const minX = (padding - offsetX) / k;
        const minY = (padding - offsetY) / k;
        const maxX = (width - padding - offsetX) / k - s.width;
        const maxY = (height - padding - offsetY) / k - s.height;
        return Qt.point(
            Math.min(Math.max(pos.x, minX), Math.max(minX, maxX)),
            Math.min(Math.max(pos.y, minY), Math.max(minY, maxY))
        );
    }

    function beginDrag(name: string, startX: real, startY: real): void {
        if (!Monitors.canConfigure(name))
            return;
        drag = {
            name: name,
            sx: startX,
            sy: startY
        };
        dragTarget = Qt.point(Math.round(startX), Math.round(startY));
        focusedName = name;
    }

    function updateDrag(delta: point, modifiers: int): void {
        if (!dragging)
            return;
        const raw = Qt.point(drag.sx + delta.x / k, drag.sy + delta.y / k);
        // Shift is the precise mode: no edge magnetism, 1 logical px steps.
        // Read the modifiers from the pointer event so it works even while the
        // canvas itself has no keyboard focus.
        const placed = modifiers & Qt.ShiftModifier
            ? Qt.point(Math.round(raw.x), Math.round(raw.y))
            : magnetise(raw, drag.name);
        dragTarget = clampToCanvas(placed, drag.name);
    }

    function endDrag(): void {
        if (!dragging)
            return;
        const name = drag.name;
        const target = clampToCanvas(resolveOverlap(dragTarget, name), name);
        const live = info(name);
        if (!live || Math.abs(live.x - target.x) > 1 || Math.abs(live.y - target.y) > 1) {
            // Publish the committed position before the preview goes away, so
            // the rect has nowhere to jump to in between.
            pendingMoves = Object.assign({}, pendingMoves, {
                [name]: target
            });
            pendingTimeout.restart();
            Monitors.apply(name, {
                x: target.x,
                y: target.y,
                autoPosition: false
            });
        }
        drag = null;
        ensureVisible();
    }

    // Keyboard nudge: no magnetism here, otherwise a 1 px step towards a
    // neighbouring edge would snap straight back and fine tuning would be
    // impossible. Overlaps are still resolved.
    function moveTo(name: string, x: real, y: real): void {
        const target = clampToCanvas(resolveOverlap(Qt.point(Math.round(x), Math.round(y)), name), name);
        const current = positionOf(name);
        if (Math.abs(target.x - current.x) < 0.5 && Math.abs(target.y - current.y) < 0.5)
            return;
        pendingMoves = Object.assign({}, pendingMoves, {
            [name]: target
        });
        pendingTimeout.restart();
        Monitors.apply(name, {
            x: target.x,
            y: target.y,
            autoPosition: false
        });
        ensureVisible();
    }

    function pick(name: string): void {
        focusedName = name;
        // The page's flickable grabs focus on every tap; take it back once
        // the event settles.
        Qt.callLater(root.forceActiveFocus);
    }

    function nudge(dx: real, dy: real): void {
        if (!Monitors.canConfigure(focusedName) || dragging)
            return;
        const cur = positionOf(focusedName);
        moveTo(focusedName, cur.x + dx, cur.y + dy);
    }

    // Drops the optimistic positions once the compositor reports them, so the
    // rect never snaps back while the rule is still being applied.
    function syncPending(): void {
        const next = Object.assign({}, pendingMoves);
        let changed = false;
        for (const name of Object.keys(next)) {
            const o = info(name);
            if (!o || o.disabled || (Math.abs(o.x - next[name].x) <= 1 && Math.abs(o.y - next[name].y) <= 1)) {
                delete next[name];
                changed = true;
            }
        }
        if (changed)
            pendingMoves = next;
    }

    activeFocusOnTab: true

    Keys.onPressed: event => {
        if (!root.focusedName)
            return;
        const step = event.modifiers & Qt.ShiftModifier ? 1 : 16;
        let dx = 0;
        let dy = 0;
        if (event.key === Qt.Key_Left)
            dx = -step;
        else if (event.key === Qt.Key_Right)
            dx = step;
        else if (event.key === Qt.Key_Up)
            dy = -step;
        else if (event.key === Qt.Key_Down)
            dy = step;
        else
            return;
        event.accepted = true;
        root.nudge(dx, dy);
    }

    Timer {
        id: pendingTimeout

        interval: 2500
        onTriggered: root.pendingMoves = ({})
    }

    Connections {
        function onOutputsChanged(): void {
            root.updateNames();
            root.syncPending();
            if (!root.dragging)
                root.ensureVisible();
        }

        target: Monitors
    }

    implicitHeight: 260 * Tokens.scale
    radius: Tokens.rounding.extraLarge
    color: Colours.tPalette.m3surfaceContainerLowest
    clip: true

    Repeater {
        model: root.monitorNames

        StyledRect {
            id: rect

            objectName: "monitorLayoutRect"

            required property string modelData

            readonly property string monitorName: modelData
            readonly property var output: Monitors.output(modelData)
            readonly property point pos: root.positionOf(modelData)
            readonly property size logical: root.logicalSizeOf(modelData)
            readonly property bool focused: root.focusedName === modelData
            readonly property bool primary: Monitors.primaryName() === modelData

            x: root.offsetX + pos.x * root.k
            y: root.offsetY + pos.y * root.k
            width: Math.max(1, logical.width * root.k)
            height: Math.max(1, logical.height * root.k)

            radius: Tokens.rounding.medium
            color: root.dragging && root.drag?.name === modelData ? Colours.palette.m3primaryContainer : Colours.palette.m3secondaryContainer
            border.width: rect.focused ? 2 : 1
            border.color: rect.focused ? Colours.palette.m3primary : Colours.palette.m3outlineVariant
            clip: true

            Behavior on color {
                CAnim {}
            }

            StyledRect {
                objectName: "monitorPrimaryBadge"
                property alias text: primaryLabel.text

                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: Tokens.padding.extraSmall
                visible: rect.primary
                radius: Tokens.rounding.small
                color: Colours.palette.m3primary
                implicitWidth: primaryLabel.implicitWidth + Tokens.padding.small
                implicitHeight: primaryLabel.implicitHeight + Tokens.padding.extraSmall

                StyledText {
                    id: primaryLabel

                    anchors.centerIn: parent
                    text: Tr.trCtx("Primary", "display")
                    color: Colours.palette.m3onPrimary
                    font: Tokens.font.label.small
                }
            }

            Column {
                anchors.centerIn: parent
                width: parent.width - Tokens.padding.small * 2
                spacing: 0

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: rect.modelData
                    color: rect.output !== null && (root.dragging && root.drag?.name === rect.modelData) ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSecondaryContainer
                    font: Tokens.font.label.medium
                    elide: Text.ElideRight
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: rect.height > 48 * Tokens.scale && rect.output !== null
                    text: `${rect.output?.width ?? 0}×${rect.output?.height ?? 0}`
                    color: rect.output !== null && (root.dragging && root.drag?.name === rect.modelData) ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSecondaryContainer
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: (root.dragging && root.drag?.name === rect.modelData) || rect.focused
                    text: `${Math.round(rect.pos.x)}, ${Math.round(rect.pos.y)}`
                    color: rect.output !== null && (root.dragging && root.drag?.name === rect.modelData) ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSecondaryContainer
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }
            }

            TapHandler {
                onTapped: root.pick(rect.modelData)
            }

            DragHandler {
                id: drag

                enabled: Monitors.canConfigure(rect.modelData)
                target: null
                // DragHandler is a MultiPointHandler since Qt 6.12; pin the
                // point count so one mouse press is always enough to drag.
                minimumPointCount: 1
                maximumPointCount: 1
                cursorShape: active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                onTranslationChanged: {
                    if (active)
                        root.updateDrag(translation, drag.centroid.modifiers);
                }
                onActiveChanged: {
                    if (active) {
                        const p = root.positionOf(rect.modelData);
                        root.beginDrag(rect.modelData, p.x, p.y);
                    } else {
                        root.endDrag();
                    }
                }
                // Pointer grab can be stolen when the cursor leaves the
                // window; finish the move so the canvas cannot stay stuck.
                onCanceled: root.endDrag()
            }
        }
    }
}
