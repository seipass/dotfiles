import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "Theme.js" as Theme

PanelWindow {
    id: root
    property var shellState
    property var launcherController
    property var actionHubController

    property bool opened: false
    property bool closing: false
    property string monitorFilter: "all" // "all" or monitor.name
    property string searchText: ""
    property int selectedResultIndex: 0
    property int refreshTick: 0

    // Window drag-to-workspace state
    property var draggingWin: null
    property real dragX: 0
    property real dragY: 0
    property int dropTargetWs: -1

    // Right-click context menu state
    property bool ctxOpen: false
    property real ctxX: 0
    property real ctxY: 0
    property var ctxWin: null

    readonly property string query: searchText.trim().toLowerCase()
    readonly property bool isSearching: query.length > 0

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

    function winMonitorName(win) {
        if (!win) return "";
        if (win.monitor && win.monitor.name) return win.monitor.name;
        if (win.workspace && win.workspace.monitor && win.workspace.monitor.name) return win.workspace.monitor.name;
        return "";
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

    function toggleFloatWindow(win) {
        if (!win || !win.address) return;
        const addr = normalizeAddr(win.address);
        Hyprland.dispatch(Hyprland.usingLua
            ? "hl.dsp.window.float({ action = 'toggle', window = 'address:" + addr + "' })"
            : "togglefloating address:" + addr);
        refreshTimer.restart();
    }

    function nextAvailableWorkspaceId() {
        const used = {};
        for (const ws of Hyprland.workspaces.values) {
            if (ws && ws.id > 0) used[ws.id] = true;
        }
        for (let id = 1; id <= 20; ++id) {
            if (!used[id]) return id;
        }
        return 11;
    }

    readonly property var sortedMonitors: {
        const _tick = refreshTick;
        const mons = Hyprland.monitors.values.slice();
        mons.sort((a, b) => (a.x - b.x) || (a.y - b.y) || a.name.localeCompare(b.name));
        return mons;
    }

    readonly property var visibleMonitors: {
        if (!root.visible) return [];
        if (monitorFilter === "all") return sortedMonitors;
        const filtered = sortedMonitors.filter(m => m.name === monitorFilter);
        return filtered.length > 0 ? filtered : sortedMonitors;
    }

    readonly property var allToplevels: {
        const _tick = refreshTick;
        return Hyprland.toplevels.values.filter(w => w && w.address);
    }

    readonly property var searchMatches: {
        if (!isSearching) return [];
        const q = query;
        return allToplevels.filter(w => {
            const title = (w.title || "").toLowerCase();
            const app = appNameForWin(w).toLowerCase();
            const ws = "ws " + winWorkspaceId(w);
            const mon = winMonitorName(w).toLowerCase();
            return title.includes(q) || app.includes(q) || ws.includes(q) || mon.includes(q);
        });
    }

    function workspacesForMonitor(mon) {
        const _tick = refreshTick;
        if (!mon) return [];
        const list = [];
        const seen = {};
        for (const ws of Hyprland.workspaces.values) {
            if (!ws || ws.id <= 0) continue;
            if (ws.monitor && ws.monitor.name === mon.name) {
                seen[ws.id] = true;
                list.push({
                    id: ws.id,
                    name: ws.name || String(ws.id),
                    focused: !!(mon.activeWorkspace && mon.activeWorkspace.id === ws.id),
                    windows: allToplevels.filter(w => winWorkspaceId(w) === ws.id)
                });
            }
        }
        if (mon.activeWorkspace && mon.activeWorkspace.id > 0 && !seen[mon.activeWorkspace.id]) {
            list.push({
                id: mon.activeWorkspace.id,
                name: mon.activeWorkspace.name || String(mon.activeWorkspace.id),
                focused: true,
                windows: allToplevels.filter(w => winWorkspaceId(w) === mon.activeWorkspace.id)
            });
        }
        list.sort((a, b) => a.id - b.id);
        return list;
    }

    function openContextMenu(win, itemRef, localX, localY) {
        ctxWin = win;
        const pt = itemRef.mapToItem(overlayCard, localX, localY);
        const w = 236;
        const h = 236;
        ctxX = Math.max(14, Math.min(overlayCard.width - w - 14, pt.x));
        ctxY = Math.max(14, Math.min(overlayCard.height - h - 14, pt.y));
        ctxOpen = true;
    }

    function updateDropTarget() {
        if (!draggingWin) {
            dropTargetWs = -1;
            return;
        }
        let hit = -1;
        for (let i = 0; i < wsDropTargets.length; ++i) {
            const target = wsDropTargets[i];
            if (!target || !target.visible) continue;
            const tl = target.mapToItem(rootItem, 0, 0);
            if (dragX >= tl.x && dragX <= tl.x + target.width && dragY >= tl.y && dragY <= tl.y + target.height) {
                hit = target.wsDropId;
                break;
            }
        }
        dropTargetWs = hit;
    }

    property var wsDropTargets: []
    function registerDropTarget(item) {
        if (!item) return;
        if (wsDropTargets.indexOf(item) < 0) wsDropTargets.push(item);
    }
    function unregisterDropTarget(item) {
        const idx = wsDropTargets.indexOf(item);
        if (idx >= 0) wsDropTargets.splice(idx, 1);
    }

    function toggle() {
        if (opened) closeOverview();
        else openOverview();
    }

    function openOverview() {
        if (launcherController && launcherController.launcherOpen) launcherController.closeLauncher();
        if (actionHubController && actionHubController.opened) actionHubController.closeHub();
        closeTimer.stop();
        ctxOpen = false;
        draggingWin = null;
        dropTargetWs = -1;
        searchText = "";
        selectedResultIndex = 0;
        monitorFilter = "all";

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
        opened = true;
        closing = false;
        Qt.callLater(() => searchField.forceActiveFocus());
    }

    function closeOverview() {
        if (!opened) return;
        ctxOpen = false;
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

    Timer { id: closeTimer; interval: Theme.motion.exit + 30; onTriggered: root.closing = false }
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

        // Scrim backdrop
        Rectangle {
            anchors.fill: parent
            color: LivePalette.color.scrim
            opacity: root.opened ? 0.72 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: root.closeOverview()
                onWheel: function(w) { w.accepted = true; }
            }
        }

        // Main Overview Container
        Rectangle {
            id: overlayCard
            anchors.centerIn: parent
            width: Math.min(1380, parent.width - 72)
            height: Math.min(860, parent.height - 72)
            radius: Theme.shape.dialogRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline
            opacity: root.opened ? 1 : 0
            scale: root.opened ? 1.0 : 0.94
            clip: true
            enabled: root.opened

            Behavior on opacity { NumberAnimation { duration: root.opened ? Theme.motion.fast : Theme.motion.exit; easing.type: Easing.OutCubic } }
            Behavior on scale {
                NumberAnimation {
                    duration: root.opened ? Theme.motion.spatial : Theme.motion.exit
                    easing.type: root.opened ? Easing.OutBack : Easing.OutCubic
                    easing.overshoot: root.opened ? Theme.motion.overshootGentle : 0
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: root.ctxOpen = false
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 22
                spacing: 16

                // === TOP HEADER BAR ===
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    ColumnLayout {
                        spacing: 2
                        Text {
                            text: "タスク ビュー"
                            font.family: Theme.font.display
                            font.pixelSize: 22
                            color: LivePalette.color.onSurface
                        }
                        Text {
                            text: root.allToplevels.length + " ウィンドウ · クリックで移動 · ドラッグでWS移動 · 中クリックで閉じる"
                            font.pixelSize: 11
                            color: LivePalette.color.onSurfaceVariant
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Monitor filter pills
                    RowLayout {
                        spacing: 6
                        Repeater {
                            model: [{ name: "all", label: "全モニター" }].concat(root.sortedMonitors.map(m => ({ name: m.name, label: m.name })))
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: root.monitorFilter === modelData.name
                                implicitWidth: monChipText.implicitWidth + 24
                                implicitHeight: 34
                                radius: Theme.shape.controlRadius
                                color: selected ? LivePalette.color.primaryContainer
                                    : (monChipMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer)
                                scale: monChipMouse.pressed ? 0.94 : 1.0
                                Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack } }
                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack } }

                                Text {
                                    id: monChipText
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    font.pixelSize: 12
                                    font.weight: selected ? Font.DemiBold : Font.Medium
                                    color: selected ? LivePalette.color.primary : LivePalette.color.onSurface
                                }
                                MouseArea {
                                    id: monChipMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.monitorFilter = modelData.name
                                }
                            }
                        }
                    }

                    // Search bar pill
                    Rectangle {
                        Layout.preferredWidth: 270
                        Layout.preferredHeight: 40
                        radius: Theme.shape.controlRadius
                        color: LivePalette.color.surfaceContainerHigh

                        SymbolIcon {
                            anchors.left: parent.left
                            anchors.leftMargin: 14
                            anchors.verticalCenter: parent.verticalCenter
                            iconName: "system-search-symbolic"
                            tint: LivePalette.color.primary
                            implicitWidth: 16; implicitHeight: 16
                        }

                        TextInput {
                            id: searchField
                            anchors.fill: parent
                            anchors.leftMargin: 38
                            anchors.rightMargin: root.searchText.length > 0 ? 34 : 14
                            verticalAlignment: TextInput.AlignVCenter
                            color: LivePalette.color.onSurface
                            selectionColor: LivePalette.color.primaryContainer
                            selectedTextColor: LivePalette.color.onSurface
                            font.family: Theme.font.ui
                            font.pixelSize: 13
                            clip: true
                            text: root.searchText
                            onTextChanged: {
                                root.searchText = text;
                                root.selectedResultIndex = 0;
                            }

                            Keys.onPressed: function(event) {
                                if (event.key === Qt.Key_Escape) {
                                    if (root.ctxOpen) root.ctxOpen = false;
                                    else if (root.searchText.length > 0) searchField.text = "";
                                    else root.closeOverview();
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Tab && !root.isSearching && root.actionHubController) {
                                    root.closeOverview();
                                    root.actionHubController.openHub();
                                    event.accepted = true;
                                } else if (root.isSearching && (event.key === Qt.Key_Down || event.key === Qt.Key_Right)) {
                                    if (root.searchMatches.length > 0)
                                        root.selectedResultIndex = (root.selectedResultIndex + 1) % root.searchMatches.length;
                                    event.accepted = true;
                                } else if (root.isSearching && (event.key === Qt.Key_Up || event.key === Qt.Key_Left)) {
                                    if (root.searchMatches.length > 0)
                                        root.selectedResultIndex = (root.selectedResultIndex + root.searchMatches.length - 1) % root.searchMatches.length;
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    if (root.isSearching && root.searchMatches.length > 0) {
                                        const idx = Math.max(0, Math.min(root.selectedResultIndex, root.searchMatches.length - 1));
                                        root.focusWindow(root.searchMatches[idx]);
                                    }
                                    event.accepted = true;
                                }
                            }
                        }

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: 38
                            anchors.verticalCenter: parent.verticalCenter
                            text: "ウィンドウを検索…"
                            color: LivePalette.color.onSurfaceVariant
                            font.pixelSize: 13
                            visible: searchField.text.length === 0
                            enabled: false
                        }

                        Rectangle {
                            visible: searchField.text.length > 0
                            anchors.right: parent.right
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            width: 26; height: 26; radius: Theme.shape.controlRadius
                            color: clrSearchMouse.containsMouse ? LivePalette.color.surfaceContainer : "transparent"
                            SymbolIcon { anchors.centerIn: parent; iconName: "window-close-symbolic"; tint: LivePalette.color.onSurfaceVariant; implicitWidth: 13; implicitHeight: 13 }
                            MouseArea { id: clrSearchMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { searchField.text = ""; searchField.forceActiveFocus(); } }
                        }
                    }

                    // Switch to Action Hub button
                    HeaderIconButton {
                        visible: !!root.actionHubController
                        iconName: "view-app-grid-symbolic"
                        label: "Action Hub へ切替 (Tab)"
                        onClicked: {
                            root.closeOverview();
                            root.actionHubController.openHub();
                        }
                    }

                    HeaderIconButton {
                        iconName: "window-close-symbolic"
                        label: "閉じる"
                        onClicked: root.closeOverview()
                    }
                }

                // === SEARCH RESULTS GRID ===
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: root.isSearching

                    GridView {
                        anchors.fill: parent
                        clip: true
                        cellWidth: Math.floor(width / Math.max(1, Math.floor(width / 260)))
                        cellHeight: 184
                        model: root.searchMatches

                        delegate: Item {
                            id: searchTile
                            required property var modelData
                            required property int index
                            width: GridView.view.cellWidth
                            height: GridView.view.cellHeight

                            readonly property bool selected: root.selectedResultIndex === index

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 6
                                radius: Theme.shape.cardRadius
                                color: searchTile.selected ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                                border.width: searchTile.selected ? 2 : 0
                                border.color: LivePalette.color.primary
                                clip: true

                                ColumnLayout {
                                    anchors.fill: parent
                                    spacing: 0
                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        ScreencopyView {
                                            anchors.fill: parent
                                            captureSource: (root.visible && root.isSearching) ? searchTile.modelData.wayland : null
                                            live: false
                                            paintCursor: false
                                        }
                                        Rectangle {
                                            anchors.top: parent.top
                                            anchors.left: parent.left
                                            anchors.margins: 8
                                            height: 22
                                            width: wsBadgeTxt.implicitWidth + 14
                                            radius: Theme.shape.controlRadius
                                            color: Qt.alpha(LivePalette.color.surface, 0.86)
                                            Text {
                                                id: wsBadgeTxt
                                                anchors.centerIn: parent
                                                text: "デスクトップ " + root.winWorkspaceId(searchTile.modelData) + " · " + root.winMonitorName(searchTile.modelData)
                                                font.pixelSize: 10
                                                font.weight: Font.DemiBold
                                                color: LivePalette.color.primary
                                            }
                                        }
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 36
                                        color: LivePalette.color.surfaceContainerHigh
                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            spacing: 8
                                            IconImage { source: root.iconForWin(searchTile.modelData); implicitSize: 18 }
                                            Text {
                                                Layout.fillWidth: true
                                                text: searchTile.modelData.title || root.appNameForWin(searchTile.modelData)
                                                textFormat: Text.PlainText
                                                font.pixelSize: 12
                                                font.weight: Font.Medium
                                                color: LivePalette.color.onSurface
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: root.selectedResultIndex = searchTile.index
                                    onClicked: function(m) {
                                        if (m.button === Qt.MiddleButton) root.closeWindow(searchTile.modelData);
                                        else if (m.button === Qt.RightButton) root.openContextMenu(searchTile.modelData, searchTile, m.x, m.y);
                                        else root.focusWindow(searchTile.modelData);
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: root.searchMatches.length === 0
                        text: "一致するウィンドウが見つかりません"
                        color: LivePalette.color.onSurfaceVariant
                        font.pixelSize: 14
                    }
                }

                // === MONITOR & WORKSPACE GRID ===
                ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: !root.isSearching
                    contentWidth: availableWidth
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                    clip: true

                    ColumnLayout {
                        width: parent.width
                        spacing: 18

                        Repeater {
                            model: root.visibleMonitors
                            delegate: ColumnLayout {
                                id: monSection
                                required property var modelData
                                readonly property var workspaces: root.workspacesForMonitor(modelData)
                                Layout.fillWidth: true
                                spacing: 10

                                // Monitor header
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Rectangle {
                                        width: 8; height: 8; radius: 4
                                        color: monSection.modelData.focused ? LivePalette.color.primary : LivePalette.color.outlineVariant
                                    }
                                    Text {
                                        text: monSection.modelData.name + (monSection.modelData.focused ? "  (Active)" : "")
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        color: monSection.modelData.focused ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                    }
                                    Text {
                                        text: monSection.modelData.width + "×" + monSection.modelData.height
                                        font.pixelSize: 11
                                        color: LivePalette.color.onSurfaceVariant
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 1
                                        color: Qt.alpha(LivePalette.color.outlineVariant, 0.5)
                                    }
                                }

                                // Workspaces Flow for this monitor
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 12

                                    Repeater {
                                        model: monSection.workspaces
                                        delegate: Rectangle {
                                            id: wsCard
                                            required property var modelData
                                            readonly property int wsDropId: modelData.id
                                            readonly property bool isDropHover: root.draggingWin !== null && root.dropTargetWs === modelData.id
                                            readonly property int winCount: modelData.windows.length
                                            readonly property int cols: winCount <= 1 ? 1 : (winCount <= 4 ? 2 : 3)
                                            readonly property int cardW: winCount === 0 ? 220 : Math.min(overlayCard.width - 64, cols === 1 ? 300 : (cols === 2 ? 430 : 620))

                                            width: cardW
                                            height: wsCol.implicitHeight + 24
                                            radius: Theme.shape.flyoutRadius
                                            color: isDropHover
                                                ? Qt.alpha(LivePalette.color.primaryContainer, 0.72)
                                                : LivePalette.color.surfaceContainer
                                            border.width: isDropHover ? 2 : (modelData.focused ? 1.5 : 0)
                                            border.color: LivePalette.color.primary
                                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                            Component.onCompleted: root.registerDropTarget(wsCard)
                                            Component.onDestruction: root.unregisterDropTarget(wsCard)

                                            ColumnLayout {
                                                id: wsCol
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                spacing: 10

                                                // Workspace Title Bar
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 8

                                                    Rectangle {
                                                        height: 26
                                                        width: wsHdrRow.implicitWidth + 18
                                                        radius: Theme.shape.controlRadius
                                                        color: wsCard.modelData.focused
                                                            ? LivePalette.color.primary
                                                            : (wsHdrMouse.containsMouse ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainerHigh)

                                                        RowLayout {
                                                            id: wsHdrRow
                                                            anchors.centerIn: parent
                                                            spacing: 6
                                                            Text {
                                                                text: "デスクトップ " + wsCard.modelData.id
                                                                font.pixelSize: 12
                                                                font.weight: Font.DemiBold
                                                                color: wsCard.modelData.focused ? LivePalette.color.onPrimary : LivePalette.color.onSurface
                                                            }
                                                        }
                                                        MouseArea {
                                                            id: wsHdrMouse
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: root.focusWorkspace(wsCard.modelData.id)
                                                        }
                                                    }

                                                    Text {
                                                        text: wsCard.winCount + " 個"
                                                        font.pixelSize: 11
                                                        color: LivePalette.color.onSurfaceVariant
                                                    }

                                                    Item { Layout.fillWidth: true }
                                                }

                                                // Empty workspace placeholder
                                                Rectangle {
                                                    visible: wsCard.winCount === 0
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 112
                                                    radius: Theme.shape.controlRadius
                                                    color: Qt.alpha(LivePalette.color.surfaceContainerHigh, 0.6)

                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: wsCard.isDropHover ? "ここにドロップして移動" : "空きワークスペース"
                                                        font.pixelSize: 12
                                                        color: wsCard.isDropHover ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: root.focusWorkspace(wsCard.modelData.id)
                                                    }
                                                }

                                                // Windows Grid inside this Workspace
                                                Grid {
                                                    visible: wsCard.winCount > 0
                                                    Layout.fillWidth: true
                                                    columns: wsCard.cols
                                                    spacing: 8
                                                    readonly property real tileW: Math.floor((width - spacing * (columns - 1)) / columns)

                                                    Repeater {
                                                        model: wsCard.modelData.windows
                                                        delegate: Rectangle {
                                                            id: winTile
                                                            required property var modelData
                                                            readonly property bool hovered: winArea.containsMouse || closeBtnArea.containsMouse
                                                            readonly property bool isDragged: root.draggingWin === modelData

                                                            width: parent.tileW
                                                            height: wsCard.cols === 1 ? 156 : 132
                                                            radius: Theme.shape.cardRadius
                                                            color: LivePalette.color.surfaceContainerHigh
                                                            border.width: modelData.activated ? 1.5 : 0
                                                            border.color: LivePalette.color.primary
                                                            opacity: isDragged ? 0.35 : 1.0
                                                            scale: hovered && !isDragged ? 1.02 : 1.0
                                                            clip: true

                                                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                                            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }

                                                            ColumnLayout {
                                                                anchors.fill: parent
                                                                spacing: 0

                                                                Item {
                                                                    Layout.fillWidth: true
                                                                    Layout.fillHeight: true
                                                                    ScreencopyView {
                                                                        anchors.fill: parent
                                                                        captureSource: (root.visible && !root.isSearching) ? winTile.modelData.wayland : null
                                                                        live: false
                                                                        paintCursor: false
                                                                    }
                                                                }

                                                                Rectangle {
                                                                    Layout.fillWidth: true
                                                                    implicitHeight: 32
                                                                    color: LivePalette.color.surface
                                                                    RowLayout {
                                                                        anchors.fill: parent
                                                                        anchors.leftMargin: 8
                                                                        anchors.rightMargin: 8
                                                                        spacing: 7
                                                                        IconImage {
                                                                            source: root.iconForWin(winTile.modelData)
                                                                            implicitSize: 16
                                                                        }
                                                                        Text {
                                                                            Layout.fillWidth: true
                                                                            text: winTile.modelData.title || root.appNameForWin(winTile.modelData)
                                                                            textFormat: Text.PlainText
                                                                            font.pixelSize: 11
                                                                            font.weight: Font.Medium
                                                                            color: LivePalette.color.onSurface
                                                                            elide: Text.ElideRight
                                                                        }
                                                                    }
                                                                }
                                                            }

                                                            MouseArea {
                                                                id: winArea
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                                                cursorShape: root.draggingWin ? Qt.ClosedHandCursor : Qt.PointingHandCursor

                                                                property real pressX: 0
                                                                property real pressY: 0
                                                                property bool dragActive: false

                                                                onPressed: function(m) {
                                                                    if (m.button === Qt.LeftButton) {
                                                                        pressX = m.x;
                                                                        pressY = m.y;
                                                                        dragActive = false;
                                                                    }
                                                                }
                                                                onPositionChanged: function(m) {
                                                                    if (!(m.buttons & Qt.LeftButton)) return;
                                                                    const dist = Math.hypot(m.x - pressX, m.y - pressY);
                                                                    if (!dragActive && dist > 10) {
                                                                        dragActive = true;
                                                                        root.ctxOpen = false;
                                                                        root.draggingWin = winTile.modelData;
                                                                    }
                                                                    if (dragActive) {
                                                                        const pt = winTile.mapToItem(rootItem, m.x, m.y);
                                                                        root.dragX = pt.x;
                                                                        root.dragY = pt.y;
                                                                        root.updateDropTarget();
                                                                    }
                                                                }
                                                                onReleased: function(m) {
                                                                    if (dragActive) {
                                                                        const targetWs = root.dropTargetWs;
                                                                        const win = root.draggingWin;
                                                                        dragActive = false;
                                                                        root.draggingWin = null;
                                                                        root.dropTargetWs = -1;
                                                                        if (targetWs > 0 && win && root.winWorkspaceId(win) !== targetWs) {
                                                                            root.moveWindowToWorkspace(win, targetWs);
                                                                        }
                                                                        return;
                                                                    }
                                                                    if (m.button === Qt.MiddleButton) {
                                                                        root.closeWindow(winTile.modelData);
                                                                    } else if (m.button === Qt.RightButton) {
                                                                        root.openContextMenu(winTile.modelData, winTile, m.x, m.y);
                                                                    } else if (m.button === Qt.LeftButton) {
                                                                        root.focusWindow(winTile.modelData);
                                                                    }
                                                                }
                                                            }

                                                            // Close button (×) on hover
                                                            Rectangle {
                                                                anchors.top: parent.top
                                                                anchors.right: parent.right
                                                                anchors.margins: 6
                                                                width: 24; height: 24; radius: 12
                                                                opacity: winTile.hovered && !winTile.isDragged ? 1.0 : 0.0
                                                                color: closeBtnArea.containsMouse
                                                                    ? LivePalette.color.errorContainer
                                                                    : Qt.alpha(LivePalette.color.surface, 0.86)
                                                                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }

                                                                SymbolIcon {
                                                                    anchors.centerIn: parent
                                                                    iconName: "window-close-symbolic"
                                                                    tint: closeBtnArea.containsMouse ? LivePalette.color.error : LivePalette.color.onSurface
                                                                    implicitWidth: 12; implicitHeight: 12
                                                                }
                                                                MouseArea {
                                                                    id: closeBtnArea
                                                                    anchors.fill: parent
                                                                    hoverEnabled: true
                                                                    cursorShape: Qt.PointingHandCursor
                                                                    onClicked: root.closeWindow(winTile.modelData)
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // "+ New Workspace" drop & click tile (on focused monitor)
                                    Rectangle {
                                        id: newWsTile
                                        visible: monSection.modelData.focused
                                        readonly property int wsDropId: root.nextAvailableWorkspaceId()
                                        readonly property bool isDropHover: root.draggingWin !== null && root.dropTargetWs === wsDropId
                                        width: 150
                                        height: 156
                                        radius: Theme.shape.flyoutRadius
                                        color: isDropHover
                                            ? LivePalette.color.primaryContainer
                                            : (newWsMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : Qt.alpha(LivePalette.color.surfaceContainer, 0.65))
                                        border.width: isDropHover ? 2 : 1
                                        border.color: isDropHover ? LivePalette.color.primary : LivePalette.color.outlineVariant
                                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                        Component.onCompleted: root.registerDropTarget(newWsTile)
                                        Component.onDestruction: root.unregisterDropTarget(newWsTile)

                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: 6
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: "+"
                                                font.family: Theme.font.display
                                                font.pixelSize: 28
                                                color: LivePalette.color.primary
                                            }
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: "新しいデスクトップ (" + newWsTile.wsDropId + ")"
                                                font.pixelSize: 12
                                                font.weight: Font.Medium
                                                color: LivePalette.color.onSurfaceVariant
                                            }
                                        }

                                        MouseArea {
                                            id: newWsMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.focusWorkspace(newWsTile.wsDropId)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Right-click Window Context Menu
            Rectangle {
                visible: root.ctxOpen && !!root.ctxWin
                x: root.ctxX
                y: root.ctxY
                width: 236
                height: ctxWinCol.implicitHeight + 16
                radius: Theme.shape.flyoutRadius
                color: LivePalette.color.surfaceContainerHigh
                border.width: 1
                border.color: LivePalette.color.outlineVariant
                z: 40

                ColumnLayout {
                    id: ctxWinCol
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6

                    Text {
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        Layout.rightMargin: 8
                        text: root.ctxWin ? (root.ctxWin.title || root.appNameForWin(root.ctxWin)) : ""
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        color: LivePalette.color.onSurfaceVariant
                        elide: Text.ElideRight
                    }

                    // Move to WS 1-10 quick grid
                    Text {
                        Layout.leftMargin: 8
                        text: "ワークスペースへ移動"
                        font.pixelSize: 11
                        color: LivePalette.color.primary
                    }
                    Grid {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        Layout.rightMargin: 4
                        columns: 5
                        spacing: 4
                        Repeater {
                            model: 10
                            delegate: Rectangle {
                                required property int index
                                readonly property int wsNum: index + 1
                                readonly property bool isCur: root.ctxWin && root.winWorkspaceId(root.ctxWin) === wsNum
                                width: 38; height: 28; radius: Theme.shape.controlRadius
                                color: isCur ? LivePalette.color.primary
                                    : (wsPickMouse.containsMouse ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer)
                                Text {
                                    anchors.centerIn: parent
                                    text: String(wsNum)
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: isCur ? LivePalette.color.onPrimary : LivePalette.color.onSurface
                                }
                                MouseArea {
                                    id: wsPickMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.moveWindowToWorkspace(root.ctxWin, wsNum);
                                        root.ctxOpen = false;
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 36; radius: Theme.shape.controlRadius
                        color: ctxFloatMouse.containsMouse ? LivePalette.color.surfaceContainer : "transparent"
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10; anchors.rightMargin: 10
                            spacing: 8
                            SymbolIcon { iconName: "focus-windows-symbolic"; tint: LivePalette.color.onSurface; implicitWidth: 15; implicitHeight: 15 }
                            Text { text: "フローティング切替"; color: LivePalette.color.onSurface; font.pixelSize: 12 }
                        }
                        MouseArea {
                            id: ctxFloatMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.toggleFloatWindow(root.ctxWin);
                                root.ctxOpen = false;
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 36; radius: Theme.shape.controlRadius
                        color: ctxCloseMouse.containsMouse ? LivePalette.color.errorContainer : "transparent"
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10; anchors.rightMargin: 10
                            spacing: 8
                            SymbolIcon { iconName: "window-close-symbolic"; tint: LivePalette.color.error; implicitWidth: 15; implicitHeight: 15 }
                            Text { text: "ウィンドウを閉じる"; color: LivePalette.color.error; font.pixelSize: 12; font.weight: Font.Medium }
                        }
                        MouseArea {
                            id: ctxCloseMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.closeWindow(root.ctxWin);
                                root.ctxOpen = false;
                            }
                        }
                    }
                }
            }
        }

        // Dragging Ghost Pill
        Rectangle {
            visible: root.draggingWin !== null
            x: root.dragX - width / 2
            y: root.dragY - height / 2
            width: Math.min(240, dragRow.implicitWidth + 28)
            height: 40
            radius: Theme.shape.flyoutRadius
            color: LivePalette.color.primaryContainer
            border.width: 1.5
            border.color: LivePalette.color.primary
            z: 100

            RowLayout {
                id: dragRow
                anchors.centerIn: parent
                spacing: 8
                IconImage {
                    source: root.draggingWin ? root.iconForWin(root.draggingWin) : ""
                    implicitSize: 18
                }
                Text {
                    text: root.draggingWin ? (root.draggingWin.title || root.appNameForWin(root.draggingWin)) : ""
                    textFormat: Text.PlainText
                    color: LivePalette.color.onSurface
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Layout.maximumWidth: 180
                }
            }
        }
    }
}
