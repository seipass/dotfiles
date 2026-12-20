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
    property string expandedSubmenu: "" // "" | "view" | "sort" | "new"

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

    readonly property int cellW: 84
    readonly property int cellH: 96
    readonly property int padX: 12
    readonly property int padY: 12
    readonly property int maxCols: Math.max(1, Math.floor((width - padX * 2) / cellW))
    readonly property int maxRows: Math.max(1, Math.floor((height - padY * 2) / cellH))
    readonly property string uiFontFamily: Theme.font.ui
    readonly property string helperScript: Quickshell.env("HOME") + "/.config/quickshell/main/desktop-files.py"

    IpcHandler {
        target: "desktop_" + (root.screen?.name ?? "main")
        function openMenu(): void { root.openContextMenu(260, 180, null); }
        function openItemMenu(): void {
            if (itemsModel.count > 0) {
                const it = itemsModel.get(0);
                root.selectedNames = [it.name];
                root.openContextMenu(130, 110, { name: it.name, path: it.path, displayName: it.displayName, isDir: it.isDir });
            } else {
                root.openContextMenu(260, 180, null);
            }
        }
        function closeMenu(): void { root.menuOpen = false; root.renameOpen = false; }
    }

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
        expandedSubmenu = "";
        menuTarget = itemObj || null;
        menuTargetCol = Math.max(0, Math.min(maxCols - 1, Math.floor((px - padX) / cellW)));
        menuTargetRow = Math.max(0, Math.min(maxRows - 1, Math.floor((py - padY) / cellH)));
        const mw = 264;
        const mh = itemObj ? 220 : 340;
        const sw = root.screen ? root.screen.width : width;
        const sh = (root.screen ? root.screen.height : height) - Theme.shape.taskbarHeight;
        menuX = Math.max(12, Math.min(sw - mw - 12, px + 8));
        menuY = Math.max(12, Math.min(sh - mh - 12, py + 8));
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

        // Drop target ghost cell indicator (Windows 11 subtle dashed-look slot)
        Rectangle {
            visible: root.draggingAny && root.alignToGrid && root.dropFolderPath === "" && root.dropCol >= 0 && root.dropRow >= 0
            x: root.padX + root.dropCol * root.cellW + 2
            y: root.padY + root.dropRow * root.cellH + 2
            width: root.cellW - 4
            height: root.cellH - 4
            radius: 4
            color: "#1c60cdff"
            border.width: 1
            border.color: "#7760cdff"
            Behavior on x { NumberAnimation { duration: 85; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 85; easing.type: Easing.OutCubic } }
        }

        // Authentic Windows 11 Desktop Marquee Rubber-Band Selection Box (sharp 0px corners, translucent Windows blue)
        Rectangle {
            visible: canvas.marqueeActive && (Math.abs(canvas.mCurrX - canvas.mStartX) > 6 || Math.abs(canvas.mCurrY - canvas.mStartY) > 6)
            x: Math.min(canvas.mStartX, canvas.mCurrX)
            y: Math.min(canvas.mStartY, canvas.mCurrY)
            width: Math.abs(canvas.mCurrX - canvas.mStartX)
            height: Math.abs(canvas.mCurrY - canvas.mStartY)
            radius: 0
            color: "#2b0078d4"
            border.width: 1
            border.color: "#cc60cdff"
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

                // Authentic Windows 11 Desktop Icon Tile (48px icon, transparent text with crisp drop shadow, zero M3 bubbles)
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    radius: 4
                    opacity: tile.beingDragged ? 0.78 : 1.0
                    color: tile.isDropFolder
                        ? "#3860cdff"
                        : (tile.selected
                            ? (iconMouse.containsMouse ? "#38ffffff" : "#28ffffff")
                            : (iconMouse.containsMouse && !root.draggingAny ? "#18ffffff" : "transparent"))
                    border.width: (tile.selected || tile.isDropFolder || (iconMouse.containsMouse && !root.draggingAny)) ? 1 : 0
                    border.color: tile.isDropFolder
                        ? Theme.color.primary
                        : (tile.selected ? "#66ffffff" : "#26ffffff")

                    Behavior on opacity { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 75 } }

                    Column {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: 6
                        width: parent.width - 6
                        spacing: 4

                        Item {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 48
                            height: 48

                            Rectangle {
                                visible: tile.isImage
                                anchors.fill: parent
                                radius: 4
                                color: "#1c1c1c"
                                border.width: 1
                                border.color: "#22ffffff"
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
                                implicitSize: 46
                                source: Quickshell.iconPath(tile.icon, "application-x-executable")
                            }
                        }

                        // Pure transparent Windows 11 desktop label with soft dark drop shadow (zero pill background!)
                        Item {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width
                            height: Math.min(34, labelTxt.implicitHeight)

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 1
                                width: parent.width
                                text: tile.displayName
                                textFormat: Text.PlainText
                                color: "#d0000000"
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.type.caption
                                font.weight: Font.Normal
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WrapAnywhere
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                lineHeight: 1.12
                            }
                            Text {
                                id: labelTxt
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 0
                                width: parent.width
                                text: tile.displayName
                                textFormat: Text.PlainText
                                color: "#ffffff"
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.type.caption
                                font.weight: Font.Normal
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WrapAnywhere
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                lineHeight: 1.12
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

    }

    // Authentic Windows 11 Acrylic Desktop Context Menu (Tight-fitted PanelWindow + WinUI 3 downward MenuFlyout unfurl!)
    PanelWindow {
        id: overlayDialogs
        screen: root.screen
        readonly property real screenW: root.screen ? root.screen.width : 1920
        readonly property real screenH: root.screen ? root.screen.height : 1080
        readonly property real menuFullH: Math.max(48, ctxCol.implicitHeight + 10)
        readonly property real clampedX: Math.max(8, Math.min(screenW - 268 - 8, Math.round(root.menuX)))
        readonly property real clampedY: Math.max(8, Math.min(screenH - Theme.shape.taskbarHeight - menuFullH - 10, Math.round(root.menuY)))
        onVisibleChanged: if (visible) contextMenuCard.forceActiveFocus()
        Connections {
            target: root
            function onMenuOpenChanged() {
                if (root.menuOpen) ctxMenuMotion.open();
                else ctxMenuMotion.close();
            }
        }
        visible: ctxMenuMotion.windowVisible
        focusable: root.menuOpen
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "win11-acrylic"
        WlrLayershell.keyboardFocus: root.menuOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        anchors { left: true; top: true }
        margins { left: clampedX; top: clampedY }
        implicitWidth: 268
        implicitHeight: Math.min(screenH - Theme.shape.taskbarHeight - 16, Math.max(menuFullH, 420))

        PanelWindow {
            screen: root.screen
            visible: root.menuOpen
            anchors { left: true; right: true; top: true; bottom: true }
            margins.bottom: Theme.shape.taskbarHeight
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "win11-scrim"
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: root.menuOpen = false
            }
        }

        Win11Motion {
            id: ctxMenuMotion
            enterDuration: Theme.motion.menuEnter
            exitDuration: Theme.motion.menuExit
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.menuOpen = false
        }

        // Authentic Windows 11 Desktop Context Menu (Acrylic 8px, Top Command Bar for files, WinUI 3 downward unfurl)
        Rectangle {
            id: contextMenuCard
            z: 80
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: Math.max(14, overlayDialogs.menuFullH * (0.28 + 0.72 * ctxMenuMotion.progress))
            clip: true
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceFlyout
            border.width: 1
            border.color: Theme.color.outline
            focus: root.menuOpen

            Keys.onEscapePressed: root.menuOpen = false
            MouseArea { anchors.fill: parent }

            // Subtle top glass bevel
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 4; rightMargin: 4 }
                height: 1; color: "#18ffffff"
            }

            ColumnLayout {
                id: ctxCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 5 }
                spacing: 2
                transform: Translate { y: -(1.0 - ctxMenuMotion.progress) * 10 }

                // Signature Windows 11 File/Folder Top Command Bar (切り取り / コピー / 名前の変更 / 削除)
                RowLayout {
                    visible: !!root.menuTarget
                    Layout.fillWidth: true
                    Layout.preferredHeight: 38
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    spacing: 4

                    Repeater {
                        model: [
                            { id: "copyPath", icon: "copy",   tip: "パスのコピー", enabled: true },
                            { id: "rename",   icon: "rename", tip: "名前の変更",   enabled: root.selectedNames.length <= 1 },
                            { id: "trash",    icon: "delete", tip: "削除",         enabled: true }
                        ]
                        delegate: Rectangle {
                            id: cmdBarBtn
                            required property var modelData
                            Layout.preferredWidth: 38
                            Layout.preferredHeight: 34
                            radius: Theme.shape.controlRadius
                            color: cmdM.containsMouse && modelData.enabled ? Theme.color.surfaceHover : "transparent"
                            opacity: modelData.enabled ? 1.0 : 0.35

                            FluentIcon {
                                anchors.centerIn: parent
                                implicitWidth: 16; implicitHeight: 16
                                name: cmdBarBtn.modelData.icon
                                tint: Theme.color.onSurface
                            }
                            MouseArea {
                                id: cmdM
                                anchors.fill: parent; hoverEnabled: true
                                enabled: cmdBarBtn.modelData.enabled
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const act = cmdBarBtn.modelData.id;
                                    const tgt = root.menuTarget;
                                    root.menuOpen = false;
                                    if (act === "rename" && tgt) root.startRename(tgt);
                                    else if (act === "copyPath" && tgt) {
                                        if (root.shellState) root.shellState.copyToClipboard(tgt.path);
                                        else Quickshell.clipboardText = tgt.path;
                                    } else if (act === "trash") {
                                        if (root.selectedNames.length > 1) root.trashSelected();
                                        else if (tgt) { root.selectedNames = []; root.runAction(["trash", tgt.path], true); }
                                    }
                                }
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                }

                Rectangle { visible: !!root.menuTarget; Layout.fillWidth: true; height: 1; color: Theme.color.divider }

                // File/Folder Menu Items
                Repeater {
                    model: root.menuTarget ? [
                        { id: "open",    icon: "window-new", label: "開く" },
                        { id: "copyPath",icon: "copy",       label: "パスのコピー" },
                        { id: "openDir", icon: "folder",     label: "エクスプローラーで開く" }
                    ] : []
                    delegate: Rectangle {
                        id: fItem
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: Theme.shape.controlRadius
                        color: fItemM.containsMouse ? Theme.color.surfaceHover : "transparent"
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 12
                            FluentIcon { implicitWidth: 16; implicitHeight: 16; name: fItem.modelData.icon; tint: Theme.color.onSurface }
                            Text { Layout.fillWidth: true; text: fItem.modelData.label; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                        }
                        MouseArea {
                            id: fItemM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const act = fItem.modelData.id;
                                const tgt = root.menuTarget;
                                root.menuOpen = false;
                                if (act === "open") {
                                    if (root.selectedNames.length > 1) root.openSelected();
                                    else if (tgt) root.runAction(["open", tgt.path], false);
                                } else if (act === "copyPath" && tgt) {
                                    if (root.shellState) root.shellState.copyToClipboard(tgt.path);
                                    else Quickshell.clipboardText = tgt.path;
                                } else if (act === "openDir") {
                                    Quickshell.execDetached(["xdg-open", root.desktopDir || (Quickshell.env("HOME") + "/Desktop")]);
                                }
                            }
                        }
                    }
                }

                // Empty Desktop Authentic Windows 11 Menu
                ColumnLayout {
                    visible: !root.menuTarget
                    Layout.fillWidth: true
                    spacing: 2

                    // 表示 (V) >
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 34; radius: Theme.shape.controlRadius
                        color: (root.expandedSubmenu === "view" || viewRowM.containsMouse) ? Theme.color.surfaceHover : "transparent"
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 12
                            FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "display"; tint: Theme.color.onSurface }
                            Text { Layout.fillWidth: true; text: "表示(V)"; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                            FluentIcon { implicitWidth: 12; implicitHeight: 12; name: root.expandedSubmenu === "view" ? "chevron-down" : "chevron-right"; tint: Theme.color.onSurfaceVariant }
                        }
                        MouseArea {
                            id: viewRowM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.expandedSubmenu = (root.expandedSubmenu === "view" ? "" : "view")
                        }
                    }
                    ColumnLayout {
                        visible: root.expandedSubmenu === "view"
                        Layout.fillWidth: true; Layout.leftMargin: 16; spacing: 2
                        Repeater {
                            model: [
                                { id: "toggleAuto", label: "アイコンの自動整列", checked: root.autoArrange },
                                { id: "toggleGrid", label: "アイコンを等間隔に整列", checked: root.alignToGrid }
                            ]
                            delegate: Rectangle {
                                id: vSub
                                required property var modelData
                                Layout.fillWidth: true; implicitHeight: 30; radius: Theme.shape.controlRadius
                                color: vSubM.containsMouse ? Theme.color.surfaceHover : "transparent"
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                    Item {
                                        Layout.preferredWidth: 14; Layout.preferredHeight: 14
                                        FluentIcon { visible: vSub.modelData.checked; anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13; name: "check"; tint: Theme.color.primary }
                                    }
                                    Text { Layout.fillWidth: true; text: vSub.modelData.label; font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurface }
                                }
                                MouseArea {
                                    id: vSubM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.menuOpen = false;
                                        if (vSub.modelData.id === "toggleAuto") root.runAction(["set-option", "autoArrange", root.autoArrange ? "0" : "1"].concat(root.gridArgs()), false);
                                        else root.runAction(["set-option", "alignToGrid", root.alignToGrid ? "0" : "1"].concat(root.gridArgs()), false);
                                    }
                                }
                            }
                        }
                    }

                    // 並べ替え (O) >
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 34; radius: Theme.shape.controlRadius
                        color: (root.expandedSubmenu === "sort" || sortRowM.containsMouse) ? Theme.color.surfaceHover : "transparent"
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 12
                            FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "more"; tint: Theme.color.onSurface }
                            Text { Layout.fillWidth: true; text: "並べ替え(O)"; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                            FluentIcon { implicitWidth: 12; implicitHeight: 12; name: root.expandedSubmenu === "sort" ? "chevron-down" : "chevron-right"; tint: Theme.color.onSurfaceVariant }
                        }
                        MouseArea {
                            id: sortRowM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.expandedSubmenu = (root.expandedSubmenu === "sort" ? "" : "sort")
                        }
                    }
                    ColumnLayout {
                        visible: root.expandedSubmenu === "sort"
                        Layout.fillWidth: true; Layout.leftMargin: 16; spacing: 2
                        Repeater {
                            model: [
                                { id: "name", label: "名前" },
                                { id: "type", label: "項目の種類" },
                                { id: "mtime", label: "更新日時" }
                            ]
                            delegate: Rectangle {
                                id: sSub
                                required property var modelData
                                Layout.fillWidth: true; implicitHeight: 30; radius: Theme.shape.controlRadius
                                color: sSubM.containsMouse ? Theme.color.surfaceHover : "transparent"
                                Text { anchors { verticalCenter: parent.verticalCenter; left: parent.left; leftMargin: 12 } text: sSub.modelData.label; font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurface }
                                MouseArea {
                                    id: sSubM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { root.menuOpen = false; root.runAction(["sort", sSub.modelData.id].concat(root.gridArgs()), false); }
                                }
                            }
                        }
                    }

                    // 最新の情報に更新 (E)
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 34; radius: Theme.shape.controlRadius
                        color: refRowM.containsMouse ? Theme.color.surfaceHover : "transparent"
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 12
                            FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "refresh"; tint: Theme.color.onSurface }
                            Text { Layout.fillWidth: true; text: "最新の情報に更新(E)"; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                        }
                        MouseArea { id: refRowM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.menuOpen = false; root.refresh(); } }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.color.divider }

                    // 新規作成 (W) >
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 34; radius: Theme.shape.controlRadius
                        color: (root.expandedSubmenu === "new" || newRowM.containsMouse) ? Theme.color.surfaceHover : "transparent"
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 12
                            FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "add"; tint: Theme.color.onSurface }
                            Text { Layout.fillWidth: true; text: "新規作成(W)"; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                            FluentIcon { implicitWidth: 12; implicitHeight: 12; name: root.expandedSubmenu === "new" ? "chevron-down" : "chevron-right"; tint: Theme.color.onSurfaceVariant }
                        }
                        MouseArea {
                            id: newRowM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.expandedSubmenu = (root.expandedSubmenu === "new" ? "" : "new")
                        }
                    }
                    ColumnLayout {
                        visible: root.expandedSubmenu === "new"
                        Layout.fillWidth: true; Layout.leftMargin: 16; spacing: 2
                        Repeater {
                            model: [
                                { id: "newFolder", icon: "folder", label: "フォルダー" },
                                { id: "newFile",   icon: "edit",   label: "テキスト ドキュメント" }
                            ]
                            delegate: Rectangle {
                                id: nSub
                                required property var modelData
                                Layout.fillWidth: true; implicitHeight: 30; radius: Theme.shape.controlRadius
                                color: nSubM.containsMouse ? Theme.color.surfaceHover : "transparent"
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                                    FluentIcon { implicitWidth: 15; implicitHeight: 15; name: nSub.modelData.icon; tint: Theme.color.onSurface }
                                    Text { Layout.fillWidth: true; text: nSub.modelData.label; font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurface }
                                }
                                MouseArea {
                                    id: nSubM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.menuOpen = false;
                                        if (nSub.modelData.id === "newFolder") root.runAction(["new-folder", "新しいフォルダー", String(root.menuTargetCol), String(root.menuTargetRow)].concat(root.gridArgs()), true);
                                        else root.runAction(["new-file", "新しいテキスト ドキュメント", String(root.menuTargetCol), String(root.menuTargetRow)].concat(root.gridArgs()), true);
                                    }
                                }
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: Theme.color.divider }

                    // ターミナルで開く
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 34; radius: Theme.shape.controlRadius
                        color: termRowM.containsMouse ? Theme.color.surfaceHover : "transparent"
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 12
                            FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "window-new"; tint: Theme.color.onSurface }
                            Text { Layout.fillWidth: true; text: "ターミナルで開く"; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                        }
                        MouseArea {
                            id: termRowM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.menuOpen = false;
                                Quickshell.execDetached(["kitty", "--directory", root.desktopDir || (Quickshell.env("HOME") + "/Desktop")]);
                            }
                        }
                    }

                    // ディスプレイ設定
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 34; radius: Theme.shape.controlRadius
                        color: dispRowM.containsMouse ? Theme.color.surfaceHover : "transparent"
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 12
                            FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "display"; tint: Theme.color.onSurface }
                            Text { Layout.fillWidth: true; text: "ディスプレイ設定"; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                        }
                        MouseArea {
                            id: dispRowM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.menuOpen = false;
                                if (root.shellState) root.shellState.openSettingsPage(root.screen, 0);
                            }
                        }
                    }

                    // 個人用設定
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 34; radius: Theme.shape.controlRadius
                        color: persRowM.containsMouse ? Theme.color.surfaceHover : "transparent"
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 12
                            FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "personalize"; tint: Theme.color.onSurface }
                            Text { Layout.fillWidth: true; text: "個人用設定"; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                        }
                        MouseArea {
                            id: persRowM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.menuOpen = false;
                                if (root.shellState) root.shellState.openSettingsPage(root.screen, 3);
                            }
                        }
                    }
                }
            }
        }
    }

    // Authentic WinUI 3 ContentDialog for Rename (Tight-fitted centered PanelWindow + smooth VSync scale)
    PanelWindow {
        id: renameDialogWin
        screen: root.screen
        Connections {
            target: root
            function onRenameOpenChanged() {
                if (root.renameOpen) renameMotion.open();
                else renameMotion.close();
            }
        }
        visible: renameMotion.windowVisible
        focusable: root.renameOpen
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "win11-acrylic"
        WlrLayershell.keyboardFocus: root.renameOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        implicitWidth: 404
        implicitHeight: Math.max(196, renameBody.implicitHeight + 92)

        PanelWindow {
            screen: root.screen
            visible: root.renameOpen
            anchors { left: true; right: true; top: true; bottom: true }
            color: "#44000000"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "win11-scrim"
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: root.renameOpen = false
            }
        }

        Win11Motion {
            id: renameMotion
            enterDuration: 185
            exitDuration: 115
            onEntered: renameInput.forceActiveFocus()
        }

        Rectangle {
            id: renameDialog
            anchors.centerIn: parent
            width: 380
            height: renameBody.implicitHeight + 68
            radius: Theme.shape.dialogRadius
            color: Theme.color.surfaceFlyout
            border.width: 1
            border.color: Theme.color.outline
            clip: true
            opacity: 0.30 + 0.70 * renameMotion.progress
            scale: 0.94 + 0.06 * renameMotion.progress

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: renameBody
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20 }
                spacing: 14

                Text {
                    text: "名前の変更"
                    color: Theme.color.onSurface
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.type.subtitle
                    font.weight: Font.DemiBold
                }

                TextField {
                    id: renameInput
                    Layout.fillWidth: true
                    implicitHeight: 36
                    color: Theme.color.onSurface
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.type.body
                    leftPadding: 12
                    rightPadding: 12
                    background: Rectangle {
                        radius: Theme.shape.controlRadius
                        color: "#1b1b1b"
                        border.width: 1
                        border.color: renameInput.activeFocus ? Theme.color.outlineStrong : Theme.color.outlineVariant
                        Rectangle {
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                            height: renameInput.activeFocus ? 2 : 1
                            color: renameInput.activeFocus ? Theme.color.primary : Theme.color.outline
                        }
                    }
                    Keys.onReturnPressed: root.commitRename()
                    Keys.onEnterPressed: root.commitRename()
                    Keys.onEscapePressed: root.renameOpen = false
                }
            }

            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 64
                color: Theme.color.surfaceFooter
                Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Theme.color.divider }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 20
                    anchors.rightMargin: 20
                    spacing: 10

                    SettingsActionButton {
                        Layout.fillWidth: true
                        text: "変更"
                        primary: true
                        onClicked: root.commitRename()
                    }
                    SettingsActionButton {
                        Layout.fillWidth: true
                        text: "キャンセル"
                        onClicked: root.renameOpen = false
                    }
                }
            }
        }
    }
}
