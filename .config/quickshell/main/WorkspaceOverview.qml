import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

// Authentic Windows 11 Task View (Win + Tab):
// Fullscreen blurred backdrop + centered window thumbnails + bottom Virtual Desktops strip
PanelWindow {
    id: root
    property var shellState
    property var launcherController
    property var actionHubController

    property bool opened: false
    property bool closing: false
    property int viewedWorkspaceId: 1
    property int refreshTick: 0

    // Drag window thumbnail onto a bottom desktop card to move workspace
    property var draggingWin: null
    property real dragX: 0
    property real dragY: 0
    property int dropTargetWs: -1
    property var wsDropTargets: []

    readonly property var currentMonitor: Hyprland.monitorFor(root.screen)
    readonly property int currentActiveWsId: (currentMonitor && currentMonitor.activeWorkspace && currentMonitor.activeWorkspace.id > 0)
        ? currentMonitor.activeWorkspace.id : 1

    function normalizeAddr(raw) {
        if (!raw) return "";
        return raw.startsWith("0x") ? raw : ("0x" + raw);
    }

    function desktopForWin(win) {
        if (!win) return null;
        const ipc = win.lastIpcObject;
        const candidates = [win.wayland?.appId, ipc?.class, ipc?.initialClass].filter(Boolean);
        for (let i = 0; i < candidates.length; ++i) {
            const d = DesktopEntries.heuristicLookup(candidates[i])
                || DesktopEntries.heuristicLookup(candidates[i].toLowerCase());
            if (d) return d;
        }
        return null;
    }

    function iconForWin(win) {
        const d = desktopForWin(win);
        return Quickshell.iconPath(d ? d.icon : "application-x-executable", "application-x-executable");
    }

    function appNameForWin(win) {
        if (!win) return "";
        const d = desktopForWin(win);
        if (d && d.name) return d.name;
        const ipc = win.lastIpcObject;
        return (win.wayland && win.wayland.appId) || (ipc && ipc.class) || "Window";
    }

    function winWorkspaceId(win) {
        if (!win) return -1;
        if (win.workspace && win.workspace.id !== undefined) return win.workspace.id;
        if (win.lastIpcObject && win.lastIpcObject.workspace && win.lastIpcObject.workspace.id !== undefined)
            return win.lastIpcObject.workspace.id;
        return -1;
    }

    readonly property var allToplevels: {
        const _t = refreshTick;
        const arr = [];
        for (const w of Hyprland.toplevels.values) {
            if (w && w.address) arr.push(w);
        }
        return arr;
    }

    // Windows shown in the main upper area (for the currently viewed desktop, or all if viewed desktop has none)
    readonly property var displayedWindows: {
        const onViewed = allToplevels.filter(w => winWorkspaceId(w) === viewedWorkspaceId);
        return onViewed.length > 0 ? onViewed : allToplevels;
    }

    // Bottom Virtual Desktops list (all existing positive workspaces sorted by id)
    readonly property var virtualDesktops: {
        const _t = refreshTick;
        const seen = {};
        const list = [];
        for (const ws of Hyprland.workspaces.values) {
            if (ws && ws.id > 0 && !seen[ws.id]) {
                seen[ws.id] = true;
                list.push({
                    id: ws.id,
                    windows: allToplevels.filter(w => winWorkspaceId(w) === ws.id)
                });
            }
        }
        if (!seen[currentActiveWsId]) {
            seen[currentActiveWsId] = true;
            list.push({
                id: currentActiveWsId,
                windows: allToplevels.filter(w => winWorkspaceId(w) === currentActiveWsId)
            });
        }
        list.sort((a, b) => a.id - b.id);
        return list;
    }

    readonly property int nextNewDesktopId: {
        const used = {};
        for (const d of virtualDesktops) used[d.id] = true;
        for (let i = 1; i <= 10; ++i) {
            if (!used[i]) return i;
        }
        return virtualDesktops.length + 1;
    }

    function registerDropTarget(item) {
        if (item && wsDropTargets.indexOf(item) < 0) wsDropTargets.push(item);
    }
    function unregisterDropTarget(item) {
        const idx = wsDropTargets.indexOf(item);
        if (idx >= 0) wsDropTargets.splice(idx, 1);
    }
    function updateDropTarget() {
        if (!draggingWin) { dropTargetWs = -1; return; }
        let hit = -1;
        for (let i = 0; i < wsDropTargets.length; ++i) {
            const t = wsDropTargets[i];
            if (!t || !t.visible) continue;
            const tl = t.mapToItem(rootItem, 0, 0);
            if (dragX >= tl.x && dragX <= tl.x + t.width && dragY >= tl.y && dragY <= tl.y + t.height) {
                hit = t.wsDropId;
                break;
            }
        }
        dropTargetWs = hit;
    }

    function focusWindow(win) {
        if (!win || !win.address) return;
        const addr = normalizeAddr(win.address);
        closeOverview();
        Hyprland.dispatch(Hyprland.usingLua
            ? "hl.dsp.focus({ window = 'address:" + addr + "' })"
            : "focuswindow address:" + addr);
    }

    function closeWindow(win) {
        if (!win || !win.address) return;
        const addr = normalizeAddr(win.address);
        Hyprland.dispatch(Hyprland.usingLua
            ? "hl.dsp.window.close({ window = 'address:" + addr + "' })"
            : "closewindow address:" + addr);
        refreshTimer.restart();
    }

    function focusWorkspace(wsId) {
        if (!wsId || wsId <= 0) return;
        closeOverview();
        Hyprland.dispatch(Hyprland.usingLua
            ? "hl.dsp.focus({ workspace = " + wsId + " })"
            : "workspace " + wsId);
    }

    function moveWindowToWorkspace(win, wsId) {
        if (!win || !win.address || !wsId || wsId <= 0) return;
        const addr = normalizeAddr(win.address);
        if (Hyprland.usingLua) {
            Hyprland.dispatch("hl.dsp.window.move({ workspace = " + wsId + ", window = 'address:" + addr + "', silent = true })");
        } else {
            Hyprland.dispatch("movetoworkspacesilent " + wsId + ",address:" + addr);
        }
        refreshTimer.restart();
    }

    function toggle() {
        if (opened) closeOverview();
        else openOverview();
    }

    function openOverview() {
        if (launcherController && launcherController.launcherOpen) launcherController.closeLauncher();
        if (actionHubController && actionHubController.opened) actionHubController.closeHub();
        closeTimer.stop();
        draggingWin = null;
        dropTargetWs = -1;

        for (let i = 0; i < Quickshell.screens.length; ++i) {
            const candidate = Quickshell.screens[i];
            const monitor = Hyprland.monitorFor(candidate);
            if (monitor !== null && monitor.focused) {
                screen = candidate;
                break;
            }
        }

        Hyprland.refreshToplevels();
        Hyprland.refreshWorkspaces();
        refreshTick += 1;
        viewedWorkspaceId = currentActiveWsId;
        opened = true;
        closing = false;
        Qt.callLater(() => rootItem.forceActiveFocus());
    }

    function closeOverview() {
        if (!opened) return;
        draggingWin = null;
        dropTargetWs = -1;
        opened = false;
        closing = true;
        closeTimer.restart();
    }

    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    visible: opened || closing
    focusable: opened
    color: "transparent"
    mask: null
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "win11-acrylic"
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    Timer { id: closeTimer; interval: Theme.motion.exit + 20; onTriggered: root.closing = false }
    Timer {
        id: refreshTimer
        interval: 120
        onTriggered: {
            Hyprland.refreshToplevels();
            Hyprland.refreshWorkspaces();
            root.refreshTick += 1;
        }
    }

    IpcHandler {
        target: "overview"
        function toggle(): void { root.toggle(); }
        function open(): void { root.openOverview(); }
        function close(): void { root.closeOverview(); }
        function isOpen(): bool { return root.opened; }
    }

    Item {
        id: rootItem
        anchors.fill: parent
        focus: root.opened

        Keys.onEscapePressed: root.closeOverview()

        // Fullscreen Windows 11 Task View Dimmed Acrylic Surface (No floating box!)
        Rectangle {
            anchors.fill: parent
            anchors.bottomMargin: Theme.shape.taskbarHeight
            color: "#a8141414"
            opacity: root.opened ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: Theme.motion.standard; easing.type: Easing.OutCubic } }

            MouseArea {
                anchors.fill: parent
                onClicked: root.closeOverview()
            }
        }

        // UPPER MAIN AREA: Floating Window Thumbnails Grid
        Item {
            id: windowStage
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                bottom: desktopStrip.top
                leftMargin: 64
                rightMargin: 64
                topMargin: 56
                bottomMargin: 32
            }
            opacity: root.opened ? 1.0 : 0.0
            scale: root.opened ? 1.0 : 0.97
            Behavior on opacity {
                NumberAnimation {
                    duration: root.opened ? 160 : Theme.motion.flyoutExit
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.opened ? Theme.motion.enterCurve : Theme.motion.exitCurve
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: root.opened ? 200 : Theme.motion.flyoutExit
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.opened ? Theme.motion.enterCurve : Theme.motion.exitCurve
                }
            }

            readonly property int winCount: root.displayedWindows.length
            readonly property int cols: winCount <= 1 ? 1 : (winCount <= 4 ? 2 : (winCount <= 9 ? 3 : 4))
            readonly property real cardW: Math.min(440, Math.max(240, (width - (cols - 1) * 28) / cols))
            readonly property real cardH: Math.min(290, Math.round(cardW * 0.62))

            Text {
                anchors.centerIn: parent
                visible: windowStage.winCount === 0
                text: "開いているウィンドウはありません"
                font.family: Theme.font.ui
                font.pixelSize: 16
                color: "#a0ffffff"
            }

            Grid {
                anchors.centerIn: parent
                columns: windowStage.cols
                columnSpacing: 28
                rowSpacing: 24

                Repeater {
                    model: root.displayedWindows
                    delegate: Item {
                        id: winCell
                        required property var modelData
                        width: windowStage.cardW
                        height: windowStage.cardH + 34

                        readonly property bool hovered: cellHover.hovered || closeM.containsMouse
                        readonly property bool isDragging: root.draggingWin === modelData

                        HoverHandler { id: cellHover }

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 6
                            opacity: winCell.isDragging ? 0.35 : 1.0

                            // Window Header above Thumbnail (App Icon + Title + Hover Close X)
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 26
                                spacing: 8

                                IconImage {
                                    source: root.iconForWin(winCell.modelData)
                                    implicitSize: 16
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: winCell.modelData.title || winCell.modelData.lastIpcObject?.title || root.appNameForWin(winCell.modelData)
                                    font.family: Theme.font.ui
                                    font.pixelSize: 12
                                    color: "#ffffff"
                                    elide: Text.ElideRight
                                }
                                Rectangle {
                                    visible: winCell.hovered
                                    width: 26; height: 24
                                    radius: Theme.shape.controlRadius
                                    color: closeM.containsMouse ? Theme.color.errorFill : "#22ffffff"
                                    FluentIcon {
                                        anchors.centerIn: parent
                                        implicitWidth: 11; implicitHeight: 11
                                        name: "close"
                                        tint: "#ffffff"
                                    }
                                    MouseArea {
                                        id: closeM
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.closeWindow(winCell.modelData)
                                    }
                                }
                            }

                            // Live Window Preview Frame with Crisp White Hover Outline
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 6
                                color: "#1c1c1c"
                                border.width: winCell.hovered ? 2 : 1
                                border.color: winCell.hovered ? "#ffffff" : "#24ffffff"
                                clip: true

                                ScreencopyView {
                                    anchors.fill: parent
                                    anchors.margins: winCell.hovered ? 2 : 1
                                    captureSource: root.visible ? winCell.modelData.wayland : null
                                    live: false
                                    paintCursor: false
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                    cursorShape: Qt.PointingHandCursor
                                    property real pressX: 0
                                    property real pressY: 0
                                    property bool startedDrag: false

                                    onPressed: mouse => {
                                        if (mouse.button === Qt.LeftButton) {
                                            pressX = mouse.x;
                                            pressY = mouse.y;
                                            startedDrag = false;
                                        }
                                    }
                                    onPositionChanged: mouse => {
                                        if (!(mouse.buttons & Qt.LeftButton)) return;
                                        if (!startedDrag && (Math.abs(mouse.x - pressX) > 10 || Math.abs(mouse.y - pressY) > 10)) {
                                            startedDrag = true;
                                            root.draggingWin = winCell.modelData;
                                        }
                                        if (startedDrag) {
                                            const pt = mapToItem(rootItem, mouse.x, mouse.y);
                                            root.dragX = pt.x;
                                            root.dragY = pt.y;
                                            root.updateDropTarget();
                                        }
                                    }
                                    onReleased: mouse => {
                                        if (mouse.button === Qt.MiddleButton) {
                                            root.closeWindow(winCell.modelData);
                                            return;
                                        }
                                        if (startedDrag) {
                                            if (root.dropTargetWs > 0) {
                                                root.moveWindowToWorkspace(winCell.modelData, root.dropTargetWs);
                                            }
                                            root.draggingWin = null;
                                            root.dropTargetWs = -1;
                                            startedDrag = false;
                                        } else if (mouse.button === Qt.LeftButton) {
                                            root.focusWindow(winCell.modelData);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // BOTTOM STRIP: Authentic Windows 11 Virtual Desktops Bar (above Taskbar)
        Rectangle {
            id: desktopStrip
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
                bottomMargin: Theme.shape.taskbarHeight
            }
            height: 152
            color: "#cc191919"
            opacity: root.opened ? 1.0 : 0.0
            transform: Translate {
                y: root.opened ? 0 : 28
                Behavior on y {
                    NumberAnimation {
                        duration: root.opened ? 200 : Theme.motion.flyoutExit
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: root.opened ? Theme.motion.enterCurve : Theme.motion.exitCurve
                    }
                }
            }
            Behavior on opacity {
                NumberAnimation {
                    duration: root.opened ? 160 : Theme.motion.flyoutExit
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.opened ? Theme.motion.enterCurve : Theme.motion.exitCurve
                }
            }

            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 1
                color: "#18ffffff"
            }

            Row {
                anchors.centerIn: parent
                spacing: 16

                // Existing Virtual Desktops
                Repeater {
                    model: root.virtualDesktops
                    delegate: Item {
                        id: deskItem
                        required property var modelData
                        property int wsDropId: modelData.id
                        readonly property bool isActive: modelData.id === root.currentActiveWsId
                        readonly property bool isDropHover: root.dropTargetWs === modelData.id

                        width: 176
                        height: 122

                        Component.onCompleted: root.registerDropTarget(deskItem)
                        Component.onDestruction: root.unregisterDropTarget(deskItem)

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                text: "デスクトップ " + deskItem.modelData.id
                                font.family: Theme.font.ui
                                font.pixelSize: 12
                                font.weight: deskItem.isActive ? Font.Medium : Font.Normal
                                color: "#ffffff"
                                elide: Text.ElideRight
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 6
                                color: "#232833"
                                border.width: (deskItem.isActive || deskItem.isDropHover) ? 2 : 1
                                border.color: deskItem.isDropHover ? Theme.color.primary
                                    : (deskItem.isActive ? "#ffffff" : (deskMouse.containsMouse ? "#99ffffff" : "#22ffffff"))
                                clip: true

                                // Mini wallpaper/desktop gradient backing
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    radius: 4
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: "#1d324d" }
                                        GradientStop { position: 1.0; color: "#161d29" }
                                    }
                                }

                                // Mini live window thumbnails preview inside the desktop card
                                Row {
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Repeater {
                                        model: deskItem.modelData.windows.slice(0, 2)
                                        delegate: Rectangle {
                                            required property var modelData
                                            width: deskItem.modelData.windows.length === 1 ? 116 : 74
                                            height: 58
                                            radius: 3
                                            color: "#1a1a1a"
                                            border.width: 1; border.color: "#33ffffff"
                                            clip: true
                                            ScreencopyView {
                                                anchors.fill: parent
                                                captureSource: root.visible ? modelData.wayland : null
                                                live: false
                                                paintCursor: false
                                            }
                                        }
                                    }
                                }

                                MouseArea {
                                    id: deskMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: root.viewedWorkspaceId = deskItem.modelData.id
                                    onClicked: root.focusWorkspace(deskItem.modelData.id)
                                }
                            }
                        }
                    }
                }

                // "新しいデスクトップ" (+) Card
                Item {
                    id: newDeskItem
                    property int wsDropId: root.nextNewDesktopId
                    readonly property bool isDropHover: root.dropTargetWs === wsDropId
                    width: 176
                    height: 122

                    Component.onCompleted: root.registerDropTarget(newDeskItem)
                    Component.onDestruction: root.unregisterDropTarget(newDeskItem)

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 6

                        Text {
                            Layout.fillWidth: true
                            text: "新しいデスクトップ"
                            font.family: Theme.font.ui
                            font.pixelSize: 12
                            color: "#d4d4d4"
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 6
                            color: newDeskMouse.containsMouse || newDeskItem.isDropHover ? "#363636" : "#272727"
                            border.width: newDeskItem.isDropHover ? 2 : 1
                            border.color: newDeskItem.isDropHover ? Theme.color.primary : (newDeskMouse.containsMouse ? "#66ffffff" : "#22ffffff")

                            FluentIcon {
                                anchors.centerIn: parent
                                implicitWidth: 28; implicitHeight: 28
                                name: "add"
                                tint: "#e0e0e0"
                            }

                            MouseArea {
                                id: newDeskMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.focusWorkspace(root.nextNewDesktopId)
                            }
                        }
                    }
                }
            }
        }

        // Dragging Ghost Badge
        Rectangle {
            visible: !!root.draggingWin
            x: root.dragX - width / 2
            y: root.dragY - height / 2
            width: 180; height: 34; radius: 6
            color: "#e6282828"
            border.width: 1; border.color: Theme.color.primary
            z: 50

            RowLayout {
                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                IconImage {
                    visible: !!root.draggingWin
                    source: visible ? root.iconForWin(root.draggingWin) : ""
                    implicitSize: 16
                }
                Text {
                    Layout.fillWidth: true
                    text: root.draggingWin ? (root.draggingWin.title || root.appNameForWin(root.draggingWin)) : ""
                    font.family: Theme.font.ui; font.pixelSize: 12; color: "#ffffff"; elide: Text.ElideRight
                }
            }
        }
    }
}
