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

    property string desktopDir: ""
    property var items: []
    property var selectedNames: []

    property bool menuOpen: false
    property real menuX: 0
    property real menuY: 0
    property var menuTarget: null
    property int menuTargetCol: 0
    property int menuTargetRow: 0

    property bool renameOpen: false
    property var renameTarget: null

    property bool draggingAny: false
    property int dropCol: -1
    property int dropRow: -1

    readonly property int cellW: 96
    readonly property int cellH: 102
    readonly property int padX: 16
    readonly property int padY: 16
    readonly property int maxCols: Math.max(1, Math.floor((width - padX * 2) / cellW))
    readonly property int maxRows: Math.max(1, Math.floor((height - padY * 2) / cellH))
    readonly property string uiFontFamily: uiFont.status === FontLoader.Ready ? uiFont.name : Theme.font.ui
    readonly property string helperScript: Quickshell.env("HOME") + "/.config/quickshell/main/desktop-files.py"

    FontLoader { id: uiFont; source: "fonts/GoogleSansFlex.ttf" }

    visible: root.enabled
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    focusable: root.renameOpen || root.menuOpen
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: root.renameOpen
        ? WlrKeyboardFocus.Exclusive
        : (root.menuOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None)

    anchors { top: true; bottom: true; left: true; right: true }
    margins.left: Theme.shape.railReservation + 8
    margins.top: Theme.shape.islandReservation + 6
    margins.right: Theme.shape.frameEdge + 6
    margins.bottom: Theme.shape.frameEdge + 6

    function isSelected(name) {
        return selectedNames.indexOf(name) >= 0;
    }

    function refresh() {
        if (!root.enabled || listProc.running) return;
        listProc.command = ["python3", root.helperScript, "list", "--rows", String(root.maxRows)];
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
        const mw = 236;
        const mh = itemObj ? 236 : 264;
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

    onEnabledChanged: {
        if (enabled) refresh();
        else {
            menuOpen = false;
            renameOpen = false;
            selectedNames = [];
        }
    }
    onMaxRowsChanged: if (enabled) refresh()
    Component.onCompleted: if (enabled) Qt.callLater(refresh)

    Process {
        id: listProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text.trim());
                    root.desktopDir = data.desktopDir || "";
                    root.items = data.items || [];
                } catch (_) {}
            }
        }
    }

    Process {
        id: actionProc
        property bool refreshAfter: false
        onExited: if (refreshAfter) root.refresh()
    }

    Timer {
        interval: 2500
        repeat: true
        running: root.enabled && !root.draggingAny && !root.renameOpen
        onTriggered: root.refresh()
    }

    // Background interaction: deselect, marquee rubber-band, and empty-space context menu
    Item {
        id: canvas
        anchors.fill: parent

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
                for (let i = 0; i < root.items.length; ++i) {
                    const it = root.items[i];
                    const ix1 = root.padX + it.col * root.cellW;
                    const iy1 = root.padY + it.row * root.cellH;
                    const ix2 = ix1 + root.cellW;
                    const iy2 = iy1 + root.cellH;
                    if (ix1 < x2 && ix2 > x1 && iy1 < y2 && iy2 > y1) {
                        hits.push(it.name);
                    }
                }
                root.selectedNames = hits;
            }
            onReleased: canvas.marqueeActive = false
            onCanceled: canvas.marqueeActive = false
        }

        // Drop target ghost cell indicator while dragging
        Rectangle {
            visible: root.draggingAny && root.dropCol >= 0 && root.dropRow >= 0
            x: root.padX + root.dropCol * root.cellW + 4
            y: root.padY + root.dropRow * root.cellH + 4
            width: root.cellW - 8
            height: root.cellH - 8
            radius: 16
            color: Qt.alpha(LivePalette.color.primary, 0.16)
            border.width: 2
            border.color: Qt.alpha(LivePalette.color.primary, 0.55)
            Behavior on x { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        }

        // Marquee rubber-band selection box
        Rectangle {
            visible: canvas.marqueeActive && (Math.abs(canvas.mCurrX - canvas.mStartX) > 6 || Math.abs(canvas.mCurrY - canvas.mStartY) > 6)
            x: Math.min(canvas.mStartX, canvas.mCurrX)
            y: Math.min(canvas.mStartY, canvas.mCurrY)
            width: Math.abs(canvas.mCurrX - canvas.mStartX)
            height: Math.abs(canvas.mCurrY - canvas.mStartY)
            radius: 10
            color: Qt.alpha(LivePalette.color.primary, 0.16)
            border.width: 1
            border.color: Qt.alpha(LivePalette.color.primary, 0.65)
            z: 40
        }

        // Desktop Icon Delegates
        Repeater {
            model: root.items
            delegate: Item {
                id: tile
                required property var modelData
                readonly property bool selected: root.isSelected(modelData.name)
                property bool dragging: false
                property real dragX: 0
                property real dragY: 0

                x: dragging ? dragX : (root.padX + Math.min(root.maxCols - 1, modelData.col) * root.cellW)
                y: dragging ? dragY : (root.padY + Math.min(root.maxRows - 1, modelData.row) * root.cellH)
                width: root.cellW
                height: root.cellH
                z: dragging ? 50 : (selected ? 10 : 1)
                scale: dragging ? 1.06 : (iconMouse.pressed ? 0.94 : 1.0)
                opacity: dragging ? 0.90 : 1.0

                Behavior on x { enabled: !tile.dragging; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                Behavior on y { enabled: !tile.dragging; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 3
                    radius: 16
                    color: tile.selected
                        ? Qt.alpha(LivePalette.color.primaryContainer, 0.84)
                        : (iconMouse.containsMouse ? Qt.alpha(LivePalette.color.surfaceContainerHigh, 0.68) : "transparent")
                    Behavior on color { ColorAnimation { duration: 100 } }

                    Column {
                        anchors.centerIn: parent
                        width: parent.width - 8
                        spacing: 5

                        Item {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 48
                            height: 48

                            // Live rounded thumbnail for image files
                            Rectangle {
                                visible: tile.modelData.isImage
                                anchors.fill: parent
                                radius: 11
                                color: LivePalette.color.surfaceContainerHigh
                                clip: true

                                Image {
                                    anchors.fill: parent
                                    source: tile.modelData.isImage ? ("file://" + tile.modelData.path) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    sourceSize: Qt.size(96, 96)
                                }
                            }

                            // Freedesktop / app icon
                            IconImage {
                                visible: !tile.modelData.isImage
                                anchors.centerIn: parent
                                implicitSize: 44
                                source: Quickshell.iconPath(tile.modelData.icon, "application-x-executable")
                            }
                        }

                        // Label with subtle dark scrim for readability on any wallpaper
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Math.min(parent.width, labelTxt.implicitWidth + 10)
                            height: Math.min(34, labelTxt.implicitHeight + 4)
                            radius: 7
                            color: tile.selected ? "transparent" : Qt.alpha(LivePalette.color.surface, 0.56)

                            Text {
                                id: labelTxt
                                anchors.centerIn: parent
                                width: Math.min(tile.width - 18, implicitWidth)
                                text: tile.modelData.displayName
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
                    property real pressGlobalX: 0
                    property real pressGlobalY: 0
                    property real origX: 0
                    property real origY: 0

                    onPressed: function(ev) {
                        root.menuOpen = false;
                        root.renameOpen = false;
                        if (ev.button === Qt.RightButton) {
                            if (!tile.selected) root.selectedNames = [tile.modelData.name];
                            const pt = tile.mapToItem(canvas, ev.x, ev.y);
                            root.openContextMenu(pt.x, pt.y, tile.modelData);
                            return;
                        }
                        if (ev.modifiers & Qt.ControlModifier) {
                            const next = root.selectedNames.slice();
                            const idx = next.indexOf(tile.modelData.name);
                            if (idx >= 0) next.splice(idx, 1);
                            else next.push(tile.modelData.name);
                            root.selectedNames = next;
                        } else {
                            root.selectedNames = [tile.modelData.name];
                        }
                        const pt = tile.mapToItem(canvas, ev.x, ev.y);
                        pressGlobalX = pt.x;
                        pressGlobalY = pt.y;
                        origX = tile.x;
                        origY = tile.y;
                    }

                    onPositionChanged: function(ev) {
                        if (!(ev.buttons & Qt.LeftButton)) return;
                        const pt = tile.mapToItem(canvas, ev.x, ev.y);
                        const dx = pt.x - pressGlobalX;
                        const dy = pt.y - pressGlobalY;
                        if (!tile.dragging && (Math.abs(dx) > 6 || Math.abs(dy) > 6)) {
                            tile.dragging = true;
                            root.draggingAny = true;
                        }
                        if (tile.dragging) {
                            tile.dragX = Math.max(0, Math.min(canvas.width - tile.width, origX + dx));
                            tile.dragY = Math.max(0, Math.min(canvas.height - tile.height, origY + dy));
                            root.dropCol = Math.max(0, Math.min(root.maxCols - 1, Math.round((tile.dragX - root.padX) / root.cellW)));
                            root.dropRow = Math.max(0, Math.min(root.maxRows - 1, Math.round((tile.dragY - root.padY) / root.cellH)));
                        }
                    }

                    onReleased: function(ev) {
                        if (tile.dragging) {
                            const newCol = root.dropCol;
                            const newRow = root.dropRow;
                            tile.dragging = false;
                            root.draggingAny = false;
                            root.dropCol = -1;
                            root.dropRow = -1;
                            if (newCol >= 0 && newRow >= 0 && (newCol !== tile.modelData.col || newRow !== tile.modelData.row)) {
                                root.runAction(["save-pos", tile.modelData.name, String(newCol), String(newRow)], true);
                            }
                        }
                    }

                    onCanceled: {
                        tile.dragging = false;
                        root.draggingAny = false;
                        root.dropCol = -1;
                        root.dropRow = -1;
                    }

                    onDoubleClicked: function(ev) {
                        if (ev.button === Qt.LeftButton) {
                            root.runAction(["open", tile.modelData.path], false);
                        }
                    }
                }
            }
        }

        // Snappy Material 3 Context Menu (embedded inside canvas -> zero Wayland popup stutter)
        Rectangle {
            id: contextMenuCard
            z: 80
            x: root.menuX
            y: root.menuY
            width: 236
            height: ctxCol.implicitHeight + 16
            radius: 20
            color: LivePalette.color.surfaceContainer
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
                    easing.type: root.menuOpen ? Easing.OutBack : Easing.OutCubic
                    easing.overshoot: root.menuOpen ? 0.55 : 0
                }
            }

            ColumnLayout {
                id: ctxCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
                spacing: 4

                Repeater {
                    model: root.menuTarget ? [
                        { id: "open", icon: "document-open-symbolic", label: "開く", danger: false },
                        { id: "rename", icon: "document-edit-symbolic", label: "名前を変更", danger: false },
                        { id: "copyPath", icon: "edit-copy-symbolic", label: "パスをコピー", danger: false },
                        { id: "openDir", icon: "folder-open-symbolic", label: "デスクトップフォルダを開く", danger: false },
                        { id: "trash", icon: "user-trash-symbolic", label: "ゴミ箱へ移動", danger: true }
                    ] : [
                        { id: "newFolder", icon: "folder-new-symbolic", label: "新しいフォルダ", danger: false },
                        { id: "newFile", icon: "document-new-symbolic", label: "新しいテキストファイル", danger: false },
                        { id: "sortName", icon: "view-sort-ascending-symbolic", label: "名前順に整列", danger: false },
                        { id: "sortType", icon: "view-grid-symbolic", label: "種類順に整列", danger: false },
                        { id: "openDir", icon: "folder-open-symbolic", label: "デスクトップフォルダを開く", danger: false },
                        { id: "refresh", icon: "view-refresh-symbolic", label: "更新", danger: false }
                    ]

                    delegate: Rectangle {
                        id: ctxBtn
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: 38
                        radius: ctxMouse.pressed ? 10 : 14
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
                                if (act === "open" && tgt) {
                                    root.runAction(["open", tgt.path], false);
                                } else if (act === "rename" && tgt) {
                                    root.startRename(tgt);
                                } else if (act === "copyPath" && tgt) {
                                    if (root.shellState) root.shellState.copyToClipboard(tgt.path);
                                    else Quickshell.clipboardText = tgt.path;
                                } else if (act === "trash" && tgt) {
                                    root.selectedNames = [];
                                    root.runAction(["trash", tgt.path], true);
                                } else if (act === "newFolder") {
                                    root.runAction(["new-folder", "新しいフォルダ", String(root.menuTargetCol), String(root.menuTargetRow)], true);
                                } else if (act === "newFile") {
                                    root.runAction(["new-file", "新しいテキスト", String(root.menuTargetCol), String(root.menuTargetRow)], true);
                                } else if (act === "sortName") {
                                    root.runAction(["sort", "name", "--rows", String(root.maxRows)], true);
                                } else if (act === "sortType") {
                                    root.runAction(["sort", "type", "--rows", String(root.maxRows)], true);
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
            radius: 24
            color: LivePalette.color.surfaceContainer
            visible: opacity > 0.01
            opacity: root.renameOpen ? 1.0 : 0.0
            scale: root.renameOpen ? 1.0 : 0.94

            Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: 0.65 } }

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
                        radius: 14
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
                        radius: 18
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
                        radius: 18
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
