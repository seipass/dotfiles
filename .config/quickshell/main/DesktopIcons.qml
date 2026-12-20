import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Io
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

PanelWindow {
    id: root

    property var shellState: null
    property bool enabled: false
    property real leftDockOffset: 0

    property string desktopDir: ""
    property bool autoArrange: false
    property bool alignToGrid: true
    property var selectedNames: []

    property bool menuOpen: false
    property real menuX: 0
    property real menuY: 0
    property var menuTarget: null
    property int menuTargetCol: 0
    property int menuTargetRow: 0

    property bool renameOpen: false
    property var renameTarget: null

    // Shared drag state (supports multi-icon Windows-style drag)
    property bool draggingAny: false
    property var dragNames: []
    property real dragDeltaX: 0
    property real dragDeltaY: 0
    property int dropCol: -1
    property int dropRow: -1
    property string dropFolderPath: ""
    property string dropFolderName: ""

    readonly property int cellW: 96
    readonly property int cellH: 102
    readonly property int padX: 16
    readonly property int padY: 16
    readonly property int maxCols: Math.max(1, Math.floor((width - padX * 2) / cellW))
    readonly property int maxRows: Math.max(1, Math.floor((height - padY * 2) / cellH))
    readonly property string uiFontFamily: uiFont.status === FontLoader.Ready ? uiFont.name : Theme.font.ui
    readonly property string helperScript: Quickshell.env("HOME") + "/.config/quickshell/main/desktop-files.py"

    Item { id: uiFont; visible: false; readonly property int status: 0; readonly property string name: "Noto Sans CJK JP" }

    ListModel { id: itemsModel }

    visible: root.enabled
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    focusable: root.renameOpen || root.menuOpen || root.selectedNames.length > 0
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: root.renameOpen
        ? WlrKeyboardFocus.Exclusive
        : ((root.menuOpen || root.selectedNames.length > 0) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None)

    anchors { top: true; bottom: true; left: true; right: true }
    margins.left: 8 + root.leftDockOffset
    margins.top: 8
    margins.right: Theme.shape.frameEdge + 6
    margins.bottom: Theme.shape.taskbarHeight + 8

    function gridArgs() {
        return [
            "--rows", String(root.maxRows),
            "--cols", String(root.maxCols),
            "--cell-w", String(root.cellW),
            "--cell-h", String(root.cellH),
            "--pad-x", String(root.padX),
            "--pad-y", String(root.padY)
        ];
    }

    function isSelected(name) {
        return selectedNames.indexOf(name) >= 0;
    }

    function isDragged(name) {
        return draggingAny && dragNames.indexOf(name) >= 0;
    }

    function findModelIndex(name) {
        for (let i = 0; i < itemsModel.count; ++i) {
            if (itemsModel.get(i).name === name) return i;
        }
        return -1;
    }

    function syncItemsModel(list) {
        if (root.draggingAny) return;
        const incomingByName = {};
        for (let i = 0; i < list.length; ++i) {
            incomingByName[list[i].name] = list[i];
        }
        // Remove deleted entries
        for (let i = itemsModel.count - 1; i >= 0; --i) {
            if (!incomingByName[itemsModel.get(i).name]) {
                itemsModel.remove(i);
            }
        }
        // Update existing entries in-place or append new ones (preserves delegates -> zero flicker!)
        for (let i = 0; i < list.length; ++i) {
            const it = list[i];
            const idx = findModelIndex(it.name);
            if (idx >= 0) {
                const cur = itemsModel.get(idx);
                if (cur.displayName !== it.displayName) itemsModel.setProperty(idx, "displayName", it.displayName);
                if (cur.icon !== it.icon) itemsModel.setProperty(idx, "icon", it.icon);
                if (cur.path !== it.path) itemsModel.setProperty(idx, "path", it.path);
                if (cur.isDir !== it.isDir) itemsModel.setProperty(idx, "isDir", it.isDir);
                if (cur.isDesktop !== it.isDesktop) itemsModel.setProperty(idx, "isDesktop", it.isDesktop);
                if (cur.isImage !== it.isImage) itemsModel.setProperty(idx, "isImage", it.isImage);
                if (cur.col !== it.col) itemsModel.setProperty(idx, "col", it.col);
                if (cur.row !== it.row) itemsModel.setProperty(idx, "row", it.row);
                if (Math.abs(cur.px - it.px) > 0.5) itemsModel.setProperty(idx, "px", it.px);
                if (Math.abs(cur.py - it.py) > 0.5) itemsModel.setProperty(idx, "py", it.py);
            } else {
                itemsModel.append(it);
            }
        }
    }

    function nearestFreeSlot(tc, tr, occupied) {
        const c0 = Math.max(0, Math.min(root.maxCols - 1, tc));
        const r0 = Math.max(0, Math.min(root.maxRows - 1, tr));
        if (!occupied[c0 + "," + r0]) return { col: c0, row: r0 };
        let best = null;
        let bestDist = 1e9;
        for (let c = 0; c < root.maxCols; ++c) {
            for (let r = 0; r < root.maxRows; ++r) {
                if (occupied[c + "," + r]) continue;
                const d = (c - c0) * (c - c0) + (r - r0) * (r - r0);
                if (d < bestDist) {
                    bestDist = d;
                    best = { col: c, row: r };
                }
            }
        }
        return best || { col: c0, row: r0 };
    }

    function findDropFolder(px, py) {
        for (let i = 0; i < itemsModel.count; ++i) {
            const it = itemsModel.get(i);
            if (!it.isDir || isDragged(it.name)) continue;
            const ix = root.alignToGrid ? (root.padX + Math.min(root.maxCols - 1, it.col) * root.cellW) : it.px;
            const iy = root.alignToGrid ? (root.padY + Math.min(root.maxRows - 1, it.row) * root.cellH) : it.py;
            if (px >= ix + 6 && px <= ix + root.cellW - 6 && py >= iy + 6 && py <= iy + root.cellH - 6) {
                return { name: it.name, path: it.path };
            }
        }
        return null;
    }

    function commitDragDrop(primaryName) {
        const names = root.dragNames.slice();
        const dx = root.dragDeltaX;
        const dy = root.dragDeltaY;
        const folderPath = root.dropFolderPath;

        if (folderPath) {
            const paths = [];
            for (let i = 0; i < names.length; ++i) {
                const idx = findModelIndex(names[i]);
                if (idx >= 0) paths.push(itemsModel.get(idx).path);
            }
            root.draggingAny = false;
            root.dragNames = [];
            root.dragDeltaX = 0;
            root.dragDeltaY = 0;
            root.dropCol = -1;
            root.dropRow = -1;
            root.dropFolderPath = "";
            root.dropFolderName = "";
            root.selectedNames = [];
            if (paths.length > 0) {
                runAction(["move-into", folderPath].concat(paths), true);
            }
            return;
        }

        // Build occupied set of stationary items
        const occupied = {};
        for (let i = 0; i < itemsModel.count; ++i) {
            const it = itemsModel.get(i);
            if (names.indexOf(it.name) < 0) {
                occupied[it.col + "," + it.row] = true;
            }
        }

        // Move primary dragged item first so multi-select keeps relative offsets cleanly
        const orderedNames = [primaryName].concat(names.filter(n => n !== primaryName));
        const updates = [];

        if (root.autoArrange) {
            // Compute linear target slot for primary item and persist (backend reflows order cleanly)
            const pIdx = findModelIndex(primaryName);
            if (pIdx >= 0) {
                const pit = itemsModel.get(pIdx);
                const curX = root.padX + pit.col * root.cellW + dx;
                const curY = root.padY + pit.row * root.cellH + dy;
                const tc = Math.max(0, Math.min(root.maxCols - 1, Math.round((curX - root.padX) / root.cellW)));
                const tr = Math.max(0, Math.min(root.maxRows - 1, Math.round((curY - root.padY) / root.cellH)));
                for (let i = 0; i < orderedNames.length; ++i) {
                    updates.push({ name: orderedNames[i], col: tc, row: tr });
                }
            }
            root.draggingAny = false;
            root.dragNames = [];
            root.dragDeltaX = 0;
            root.dragDeltaY = 0;
            root.dropCol = -1;
            root.dropRow = -1;
            if (updates.length > 0) {
                runAction(["save-positions", JSON.stringify(updates)].concat(gridArgs()), true);
            }
            return;
        }

        // Optimistically update itemsModel IN-PLACE BEFORE turning draggingAny off -> zero snap-back stutter!
        for (let i = 0; i < orderedNames.length; ++i) {
            const idx = findModelIndex(orderedNames[i]);
            if (idx < 0) continue;
            const it = itemsModel.get(idx);
            const baseX = root.alignToGrid ? (root.padX + Math.min(root.maxCols - 1, it.col) * root.cellW) : it.px;
            const baseY = root.alignToGrid ? (root.padY + Math.min(root.maxRows - 1, it.row) * root.cellH) : it.py;
            const newPx = Math.max(0, Math.min(canvas.width - root.cellW, baseX + dx));
            const newPy = Math.max(0, Math.min(canvas.height - root.cellH, baseY + dy));
            const rawCol = Math.max(0, Math.min(root.maxCols - 1, Math.round((newPx - root.padX) / root.cellW)));
            const rawRow = Math.max(0, Math.min(root.maxRows - 1, Math.round((newPy - root.padY) / root.cellH)));

            if (root.alignToGrid) {
                const slot = nearestFreeSlot(rawCol, rawRow, occupied);
                occupied[slot.col + "," + slot.row] = true;
                const snapX = root.padX + slot.col * root.cellW;
                const snapY = root.padY + slot.row * root.cellH;
                itemsModel.setProperty(idx, "col", slot.col);
                itemsModel.setProperty(idx, "row", slot.row);
                itemsModel.setProperty(idx, "px", snapX);
                itemsModel.setProperty(idx, "py", snapY);
                updates.push({ name: it.name, col: slot.col, row: slot.row, px: snapX, py: snapY });
            } else {
                itemsModel.setProperty(idx, "col", rawCol);
                itemsModel.setProperty(idx, "row", rawRow);
                itemsModel.setProperty(idx, "px", newPx);
                itemsModel.setProperty(idx, "py", newPy);
                updates.push({ name: it.name, col: rawCol, row: rawRow, px: newPx, py: newPy });
            }
        }

        // Now release drag -> smooth single glide from cursor to final snapped cell!
        root.draggingAny = false;
        root.dragNames = [];
        root.dragDeltaX = 0;
        root.dragDeltaY = 0;
        root.dropCol = -1;
        root.dropRow = -1;
        root.dropFolderPath = "";
        root.dropFolderName = "";

        if (updates.length > 0) {
            runAction(["save-positions", JSON.stringify(updates)].concat(gridArgs()), false);
        }
    }

    function refresh() {
        if (!root.enabled || listProc.running || root.draggingAny) return;
        listProc.command = ["python3", root.helperScript, "list"].concat(gridArgs());
        listProc.running = true;
    }

    function runAction(args, refreshAfter) {
        actionProc.refreshAfter = !!refreshAfter;
        actionProc.command = ["python3", root.helperScript].concat(args);
        actionProc.running = true;
    }

    function openContextMenu(px, py, itemObj) {
        renameOpen = false;
        menuTarget = itemObj || null;
        menuTargetCol = Math.max(0, Math.min(maxCols - 1, Math.floor((px - padX) / cellW)));
        menuTargetRow = Math.max(0, Math.min(maxRows - 1, Math.floor((py - padY) / cellH)));
        const mw = 246;
        const mh = itemObj ? 236 : 386;
        menuX = Math.max(10, Math.min(width - mw - 10, px));
        menuY = Math.max(10, Math.min(height - mh - 10, py));
        menuOpen = true;
        Qt.callLater(() => contextMenuCard.forceActiveFocus());
    }

    function startRename(itemObj) {
        if (!itemObj) return;
        menuOpen = false;
        renameTarget = itemObj;
        renameInput.text = itemObj.name;
        renameOpen = true;
        Qt.callLater(() => {
            renameInput.forceActiveFocus();
            const dot = itemObj.isDir ? -1 : itemObj.name.lastIndexOf(".");
            if (dot > 0) renameInput.select(0, dot);
            else renameInput.selectAll();
        });
    }

    function commitRename() {
        if (!renameTarget) { renameOpen = false; return; }
        const nextName = renameInput.text.trim();
        const targetPath = renameTarget.path;
        renameOpen = false;
        renameTarget = null;
        if (nextName && nextName !== targetPath.split("/").pop()) {
            runAction(["rename", targetPath, nextName], true);
        }
    }

    function trashSelected() {
        const paths = [];
        for (let i = 0; i < root.selectedNames.length; ++i) {
            const idx = findModelIndex(root.selectedNames[i]);
            if (idx >= 0) paths.push(itemsModel.get(idx).path);
        }
        if (paths.length > 0) {
            root.selectedNames = [];
            runAction(["trash"].concat(paths), true);
        }
    }

    function openSelected() {
        for (let i = 0; i < root.selectedNames.length; ++i) {
            const idx = findModelIndex(root.selectedNames[i]);
            if (idx >= 0) runAction(["open", itemsModel.get(idx).path], false);
        }
    }

    onEnabledChanged: {
        if (enabled) refresh();
        else {
            menuOpen = false;
            renameOpen = false;
            selectedNames = [];
        }
    }
    onMaxRowsChanged: if (enabled) refresh()
    onMaxColsChanged: if (enabled) refresh()
    Component.onCompleted: if (enabled) Qt.callLater(refresh)

    Process {
        id: listProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text.trim());
                    root.desktopDir = data.desktopDir || "";
                    root.autoArrange = !!data.autoArrange;
                    root.alignToGrid = data.alignToGrid !== undefined ? !!data.alignToGrid : true;
                    root.syncItemsModel(data.items || []);
                } catch (_) {}
            }
        }
    }

    Process {
        id: actionProc
        property bool refreshAfter: false
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = this.text.trim();
                if (raw.startsWith("{")) {
                    try {
                        const data = JSON.parse(raw);
                        if (Array.isArray(data.items)) {
                            root.desktopDir = data.desktopDir || root.desktopDir;
                            root.autoArrange = !!data.autoArrange;
                            root.alignToGrid = data.alignToGrid !== undefined ? !!data.alignToGrid : root.alignToGrid;
                            root.syncItemsModel(data.items);
                            return;
                        }
                    } catch (_) {}
                }
            }
        }
        onExited: if (refreshAfter) root.refresh()
    }

    Timer {
        interval: 2500
        repeat: true
        running: root.enabled && !root.draggingAny && !root.renameOpen && !actionProc.running
        onTriggered: root.refresh()
    }

    Item {
        id: canvas
        anchors.fill: parent
        focus: root.selectedNames.length > 0 && !root.menuOpen && !root.renameOpen

        Keys.onPressed: function(ev) {
            if (ev.key === Qt.Key_F2 && root.selectedNames.length === 1) {
                const idx = root.findModelIndex(root.selectedNames[0]);
                if (idx >= 0) root.startRename(itemsModel.get(idx));
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Delete && root.selectedNames.length > 0) {
                root.trashSelected();
                ev.accepted = true;
            } else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && root.selectedNames.length > 0) {
                root.openSelected();
                ev.accepted = true;
            } else if (ev.key === Qt.Key_F5) {
                root.refresh();
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Escape) {
                root.menuOpen = false;
                root.renameOpen = false;
                root.selectedNames = [];
                ev.accepted = true;
            }
        }

        property bool marqueeActive: false
        property real mStartX: 0
        property real mStartY: 0
        property real mCurrX: 0
        property real mCurrY: 0

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: function(ev) {
                root.menuOpen = false;
                root.renameOpen = false;
                if (ev.button === Qt.RightButton) {
                    root.selectedNames = [];
                    root.openContextMenu(ev.x, ev.y, null);
                } else if (ev.button === Qt.LeftButton) {
                    root.selectedNames = [];
                    canvas.mStartX = ev.x;
                    canvas.mStartY = ev.y;
                    canvas.mCurrX = ev.x;
                    canvas.mCurrY = ev.y;
                    canvas.marqueeActive = true;
                }
            }
            onPositionChanged: function(ev) {
                if (!canvas.marqueeActive) return;
                canvas.mCurrX = ev.x;
                canvas.mCurrY = ev.y;
                const x1 = Math.min(canvas.mStartX, canvas.mCurrX);
                const y1 = Math.min(canvas.mStartY, canvas.mCurrY);
                const x2 = Math.max(canvas.mStartX, canvas.mCurrX);
                const y2 = Math.max(canvas.mStartY, canvas.mCurrY);
                if (x2 - x1 < 8 && y2 - y1 < 8) return;
                const hits = [];
                for (let i = 0; i < itemsModel.count; ++i) {
                    const it = itemsModel.get(i);
                    const ix1 = root.alignToGrid ? (root.padX + Math.min(root.maxCols - 1, it.col) * root.cellW) : it.px;
                    const iy1 = root.alignToGrid ? (root.padY + Math.min(root.maxRows - 1, it.row) * root.cellH) : it.py;
                    if (ix1 < x2 && ix1 + root.cellW > x1 && iy1 < y2 && iy1 + root.cellH > y1) {
                        hits.push(it.name);
                    }
                }
                root.selectedNames = hits;
            }
            onReleased: {
                canvas.marqueeActive = false;
                if (root.selectedNames.length > 0) canvas.forceActiveFocus();
            }
            onCanceled: canvas.marqueeActive = false
        }

        // Drop target ghost cell indicator (when alignToGrid is ON and not hovering a folder)
        Rectangle {
            visible: root.draggingAny && root.alignToGrid && root.dropFolderPath === "" && root.dropCol >= 0 && root.dropRow >= 0
            x: root.padX + root.dropCol * root.cellW + 4
            y: root.padY + root.dropRow * root.cellH + 4
            width: root.cellW - 8
            height: root.cellH - 8
            radius: 6
            color: Qt.alpha(LivePalette.color.primary, 0.14)
            border.width: 2
            border.color: Qt.alpha(LivePalette.color.primary, 0.55)
            Behavior on x { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
        }

        // Marquee rubber-band selection box
        Rectangle {
            visible: canvas.marqueeActive && (Math.abs(canvas.mCurrX - canvas.mStartX) > 6 || Math.abs(canvas.mCurrY - canvas.mStartY) > 6)
            x: Math.min(canvas.mStartX, canvas.mCurrX)
            y: Math.min(canvas.mStartY, canvas.mCurrY)
            width: Math.abs(canvas.mCurrX - canvas.mStartX)
            height: Math.abs(canvas.mCurrY - canvas.mStartY)
            radius: 4
            color: Qt.alpha(LivePalette.color.primary, 0.16)
            border.width: 1
            border.color: Qt.alpha(LivePalette.color.primary, 0.65)
            z: 40
        }

        // Desktop Icon Delegates (backed by persistent ListModel -> zero recreation stutter!)
        Repeater {
            model: itemsModel
            delegate: Item {
                id: tile
                required property string name
                required property string path
                required property string displayName
                required property string icon
                required property bool isDir
                required property bool isDesktop
                required property bool isImage
                required property int col
                required property int row
                required property real px
                required property real py

                readonly property bool selected: root.isSelected(name)
                readonly property bool beingDragged: root.isDragged(name)
                readonly property bool isDropFolder: root.draggingAny && root.dropFolderName === name
                readonly property real restX: root.alignToGrid ? (root.padX + Math.min(root.maxCols - 1, col) * root.cellW) : px
                readonly property real restY: root.alignToGrid ? (root.padY + Math.min(root.maxRows - 1, row) * root.cellH) : py

                x: beingDragged ? Math.max(0, Math.min(canvas.width - width, restX + root.dragDeltaX)) : restX
                y: beingDragged ? Math.max(0, Math.min(canvas.height - height, restY + root.dragDeltaY)) : restY
                width: root.cellW
                height: root.cellH
                z: beingDragged ? 50 : (isDropFolder ? 20 : (selected ? 10 : 1))

                // Animate smoothly ONLY when settling into place (not during active cursor drag)
                Behavior on x { enabled: !tile.beingDragged; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                Behavior on y { enabled: !tile.beingDragged; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                // Scale & opacity on INNER visual card so tile's coordinate space never jitters during drag!
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 3
                    radius: 6
                    scale: tile.beingDragged ? 1.05 : (tile.isDropFolder ? 1.06 : (iconMouse.pressed ? 0.95 : 1.0))
                    opacity: tile.beingDragged ? 0.88 : 1.0
                    color: tile.isDropFolder
                        ? Qt.alpha(LivePalette.color.primary, 0.30)
                        : (tile.selected
                            ? Qt.alpha(LivePalette.color.primaryContainer, 0.84)
                            : (iconMouse.containsMouse && !root.draggingAny ? Qt.alpha(LivePalette.color.surfaceContainerHigh, 0.68) : "transparent"))
                    border.width: tile.isDropFolder ? 2 : 0
                    border.color: LivePalette.color.primary

                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 90 } }

                    Column {
                        anchors.centerIn: parent
                        width: parent.width - 8
                        spacing: 5

                        Item {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 48
                            height: 48

                            Rectangle {
                                visible: tile.isImage
                                anchors.fill: parent
                                radius: 11
                                color: LivePalette.color.surfaceContainerHigh
                                clip: true

                                Image {
                                    anchors.fill: parent
                                    source: tile.isImage ? ("file://" + tile.path) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    sourceSize: Qt.size(96, 96)
                                }
                            }

                            IconImage {
                                visible: !tile.isImage
                                anchors.centerIn: parent
                                implicitSize: 44
                                source: Quickshell.iconPath(tile.icon, "application-x-executable")
                            }
                        }

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Math.min(parent.width, labelTxt.implicitWidth + 10)
                            height: Math.min(34, labelTxt.implicitHeight + 4)
                            radius: 7
                            color: (tile.selected || tile.isDropFolder) ? "transparent" : Qt.alpha(LivePalette.color.surface, 0.56)

                            Text {
                                id: labelTxt
                                anchors.centerIn: parent
                                width: Math.min(tile.width - 18, implicitWidth)
                                text: tile.displayName
                                textFormat: Text.PlainText
                                color: LivePalette.color.onSurface
                                font.family: root.uiFontFamily
                                font.pixelSize: 11
                                font.weight: tile.selected ? Font.DemiBold : Font.Medium
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WrapAnywhere
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                lineHeight: 1.15
                            }
                        }
                    }
                }

                MouseArea {
                    id: iconMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    property real pressCanvasX: 0
                    property real pressCanvasY: 0
                    property bool startedDrag: false

                    onPressed: function(ev) {
                        root.menuOpen = false;
                        root.renameOpen = false;
                        startedDrag = false;
                        if (ev.button === Qt.RightButton) {
                            if (!tile.selected) root.selectedNames = [tile.name];
                            const pt = tile.mapToItem(canvas, ev.x, ev.y);
                            root.openContextMenu(pt.x, pt.y, {
                                name: tile.name, path: tile.path, displayName: tile.displayName, isDir: tile.isDir
                            });
                            return;
                        }
                        if (ev.modifiers & Qt.ControlModifier) {
                            const next = root.selectedNames.slice();
                            const idx = next.indexOf(tile.name);
                            if (idx >= 0) next.splice(idx, 1);
                            else next.push(tile.name);
                            root.selectedNames = next;
                        } else if (!tile.selected) {
                            root.selectedNames = [tile.name];
                        }
                        canvas.forceActiveFocus();
                        const pt = tile.mapToItem(canvas, ev.x, ev.y);
                        pressCanvasX = pt.x;
                        pressCanvasY = pt.y;
                    }

                    onPositionChanged: function(ev) {
                        if (!(ev.buttons & Qt.LeftButton)) return;
                        const pt = tile.mapToItem(canvas, ev.x, ev.y);
                        const dx = pt.x - pressCanvasX;
                        const dy = pt.y - pressCanvasY;
                        if (!startedDrag && (Math.abs(dx) > 6 || Math.abs(dy) > 6)) {
                            startedDrag = true;
                            root.dragNames = root.isSelected(tile.name) ? root.selectedNames.slice() : [tile.name];
                            root.draggingAny = true;
                        }
                        if (startedDrag) {
                            root.dragDeltaX = dx;
                            root.dragDeltaY = dy;
                            const folder = root.findDropFolder(pt.x, pt.y);
                            if (folder) {
                                root.dropFolderPath = folder.path;
                                root.dropFolderName = folder.name;
                                root.dropCol = -1;
                                root.dropRow = -1;
                            } else {
                                root.dropFolderPath = "";
                                root.dropFolderName = "";
                                const targetX = Math.max(0, Math.min(canvas.width - tile.width, tile.restX + dx));
                                const targetY = Math.max(0, Math.min(canvas.height - tile.height, tile.restY + dy));
                                const rawC = Math.max(0, Math.min(root.maxCols - 1, Math.round((targetX - root.padX) / root.cellW)));
                                const rawR = Math.max(0, Math.min(root.maxRows - 1, Math.round((targetY - root.padY) / root.cellH)));
                                if (root.alignToGrid && !root.autoArrange) {
                                    const occ = {};
                                    for (let i = 0; i < itemsModel.count; ++i) {
                                        const it = itemsModel.get(i);
                                        if (root.dragNames.indexOf(it.name) < 0) occ[it.col + "," + it.row] = true;
                                    }
                                    const slot = root.nearestFreeSlot(rawC, rawR, occ);
                                    root.dropCol = slot.col;
                                    root.dropRow = slot.row;
                                } else {
                                    root.dropCol = rawC;
                                    root.dropRow = rawR;
                                }
                            }
                        }
                    }

                    onReleased: function(ev) {
                        if (startedDrag) {
                            startedDrag = false;
                            root.commitDragDrop(tile.name);
                        } else if (ev.button === Qt.LeftButton && !(ev.modifiers & Qt.ControlModifier) && root.selectedNames.length > 1) {
                            root.selectedNames = [tile.name];
                        }
                    }

                    onCanceled: {
                        if (startedDrag) {
                            startedDrag = false;
                            root.draggingAny = false;
                            root.dragNames = [];
                            root.dragDeltaX = 0;
                            root.dragDeltaY = 0;
                            root.dropCol = -1;
                            root.dropRow = -1;
                            root.dropFolderPath = "";
                            root.dropFolderName = "";
                        }
                    }

                    onDoubleClicked: function(ev) {
                        if (ev.button === Qt.LeftButton) {
                            root.runAction(["open", tile.path], false);
                        }
                    }
                }
            }
        }

        // Snappy Material 3 Context Menu (Windows desktop options)
        Rectangle {
            id: contextMenuCard
            z: 80
            x: root.menuX
            y: root.menuY
            width: 246
            height: ctxCol.implicitHeight + 16
            radius: 8
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline
            focus: root.menuOpen
            visible: opacity > 0.01
            opacity: root.menuOpen ? 1.0 : 0.0
            scale: root.menuOpen ? 1.0 : 0.94
            transformOrigin: Item.TopLeft

            Keys.onEscapePressed: root.menuOpen = false

            Behavior on opacity { NumberAnimation { duration: root.menuOpen ? 110 : 90; easing.type: Easing.OutCubic } }
            Behavior on scale {
                NumberAnimation {
                    duration: root.menuOpen ? 150 : 95
                    easing.type: root.menuOpen ? Easing.OutCubic : Easing.OutCubic
                }
            }

            ColumnLayout {
                id: ctxCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
                spacing: 4

                Repeater {
                    model: root.menuTarget ? [
                        { id: "open", icon: "document-open-symbolic", label: "開く", danger: false, checked: false, showCheck: false },
                        ...(root.selectedNames.length <= 1 ? [{ id: "rename", icon: "document-edit-symbolic", label: "名前を変更", danger: false, checked: false, showCheck: false }] : []),
                        { id: "copyPath", icon: "edit-copy-symbolic", label: "パスをコピー", danger: false, checked: false, showCheck: false },
                        { id: "openDir", icon: "folder-open-symbolic", label: "デスクトップフォルダを開く", danger: false, checked: false, showCheck: false },
                        { id: "trash", icon: "user-trash-symbolic", label: root.selectedNames.length > 1 ? "ゴミ箱へ移動 (" + root.selectedNames.length + ")" : "ゴミ箱へ移動", danger: true, checked: false, showCheck: false }
                    ] : [
                        { id: "toggleAuto", icon: "view-grid-symbolic", label: "アイコンの自動整列", danger: false, checked: root.autoArrange, showCheck: true },
                        { id: "toggleGrid", icon: "view-app-grid-symbolic", label: "アイコンを等間隔に整列", danger: false, checked: root.alignToGrid, showCheck: true },
                        { id: "sortName", icon: "view-sort-ascending-symbolic", label: "名前順に並べ替え", danger: false, checked: false, showCheck: false },
                        { id: "sortType", icon: "preferences-desktop-apps-symbolic", label: "種類順に並べ替え", danger: false, checked: false, showCheck: false },
                        { id: "sortMtime", icon: "document-open-recent-symbolic", label: "更新日時順に並べ替え", danger: false, checked: false, showCheck: false },
                        { id: "newFolder", icon: "folder-new-symbolic", label: "新しいフォルダ", danger: false, checked: false, showCheck: false },
                        { id: "newFile", icon: "document-new-symbolic", label: "新しいテキストファイル", danger: false, checked: false, showCheck: false },
                        { id: "openDir", icon: "folder-open-symbolic", label: "デスクトップフォルダを開く", danger: false, checked: false, showCheck: false },
                        { id: "refresh", icon: "view-refresh-symbolic", label: "最新の情報に更新", danger: false, checked: false, showCheck: false }
                    ]

                    delegate: Rectangle {
                        id: ctxBtn
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 36
                        radius: 4
                        color: modelData.danger
                            ? Qt.alpha(LivePalette.color.errorContainer, ctxMouse.containsMouse ? 0.85 : 0.42)
                            : (ctxMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent")
                        scale: ctxMouse.pressed ? 0.97 : 1.0

                        Behavior on radius { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 85 } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 12
                            spacing: 10

                            SymbolIcon {
                                implicitWidth: 16
                                implicitHeight: 16
                                iconName: ctxBtn.modelData.icon
                                tint: ctxBtn.modelData.danger ? LivePalette.color.error : LivePalette.color.primary
                            }

                            Text {
                                Layout.fillWidth: true
                                text: ctxBtn.modelData.label
                                textFormat: Text.PlainText
                                color: ctxBtn.modelData.danger ? LivePalette.color.error : LivePalette.color.onSurface
                                font.family: root.uiFontFamily
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }

                            SymbolIcon {
                                visible: ctxBtn.modelData.showCheck && ctxBtn.modelData.checked
                                implicitWidth: 15
                                implicitHeight: 15
                                iconName: "object-select-symbolic"
                                tint: LivePalette.color.primary
                            }
                        }

                        MouseArea {
                            id: ctxMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const act = ctxBtn.modelData.id;
                                const tgt = root.menuTarget;
                                root.menuOpen = false;
                                if (act === "open") {
                                    if (root.selectedNames.length > 1) root.openSelected();
                                    else if (tgt) root.runAction(["open", tgt.path], false);
                                } else if (act === "rename" && tgt) {
                                    root.startRename(tgt);
                                } else if (act === "copyPath" && tgt) {
                                    if (root.shellState) root.shellState.copyToClipboard(tgt.path);
                                    else Quickshell.clipboardText = tgt.path;
                                } else if (act === "trash") {
                                    if (root.selectedNames.length > 1) root.trashSelected();
                                    else if (tgt) {
                                        root.selectedNames = [];
                                        root.runAction(["trash", tgt.path], true);
                                    }
                                } else if (act === "toggleAuto") {
                                    root.runAction(["set-option", "autoArrange", root.autoArrange ? "0" : "1"].concat(root.gridArgs()), false);
                                } else if (act === "toggleGrid") {
                                    root.runAction(["set-option", "alignToGrid", root.alignToGrid ? "0" : "1"].concat(root.gridArgs()), false);
                                } else if (act === "newFolder") {
                                    root.runAction(["new-folder", "新しいフォルダ", String(root.menuTargetCol), String(root.menuTargetRow)].concat(root.gridArgs()), true);
                                } else if (act === "newFile") {
                                    root.runAction(["new-file", "新しいテキスト", String(root.menuTargetCol), String(root.menuTargetRow)].concat(root.gridArgs()), true);
                                } else if (act === "sortName") {
                                    root.runAction(["sort", "name"].concat(root.gridArgs()), false);
                                } else if (act === "sortType") {
                                    root.runAction(["sort", "type"].concat(root.gridArgs()), false);
                                } else if (act === "sortMtime") {
                                    root.runAction(["sort", "mtime"].concat(root.gridArgs()), false);
                                } else if (act === "openDir") {
                                    Quickshell.execDetached(["xdg-open", root.desktopDir || (Quickshell.env("HOME") + "/Desktop")]);
                                } else if (act === "refresh") {
                                    root.refresh();
                                }
                            }
                        }
                    }
                }
            }
        }

        // Inline Material 3 Rename Dialog
        Rectangle {
            id: renameDialog
            z: 90
            anchors.centerIn: parent
            width: 340
            height: renameCol.implicitHeight + 32
            radius: 8
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline
            visible: opacity > 0.01
            opacity: root.renameOpen ? 1.0 : 0.0
            scale: root.renameOpen ? 1.0 : 0.94

            Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic} }

            ColumnLayout {
                id: renameCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
                spacing: 12

                Text {
                    text: "名前を変更"
                    color: LivePalette.color.onSurface
                    font.family: root.uiFontFamily
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }

                TextField {
                    id: renameInput
                    Layout.fillWidth: true
                    implicitHeight: 42
                    color: LivePalette.color.onSurface
                    font.family: root.uiFontFamily
                    font.pixelSize: 13
                    leftPadding: 14
                    rightPadding: 14
                    background: Rectangle {
                        radius: Theme.shape.controlRadius
                        color: LivePalette.color.surfaceContainerHigh
                        border.width: renameInput.activeFocus ? 2 : 0
                        border.color: LivePalette.color.primary
                    }
                    Keys.onReturnPressed: root.commitRename()
                    Keys.onEnterPressed: root.commitRename()
                    Keys.onEscapePressed: root.renameOpen = false
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Item { Layout.fillWidth: true }

                    Rectangle {
                        implicitWidth: cancelLbl.implicitWidth + 28
                        implicitHeight: 36
                        radius: Theme.shape.flyoutRadius
                        color: cancelMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent"
                        Text {
                            id: cancelLbl
                            anchors.centerIn: parent
                            text: "キャンセル"
                            color: LivePalette.color.onSurfaceVariant
                            font.family: root.uiFontFamily
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                        MouseArea {
                            id: cancelMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.renameOpen = false
                        }
                    }

                    Rectangle {
                        implicitWidth: okLbl.implicitWidth + 32
                        implicitHeight: 36
                        radius: Theme.shape.flyoutRadius
                        color: LivePalette.color.primary
                        scale: okMouse.pressed ? 0.96 : 1.0
                        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                        Text {
                            id: okLbl
                            anchors.centerIn: parent
                            text: "変更"
                            color: LivePalette.color.onPrimary
                            font.family: root.uiFontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }
                        MouseArea {
                            id: okMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.commitRename()
                        }
                    }
                }
            }
        }
    }
}
