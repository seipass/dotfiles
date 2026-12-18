import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import "Theme.js" as Theme

Item {
    id: root
    property var shellState
    property real panelWidth: 392
    property var hostScreen: null

    property string filterMode: "all" // "all" | "file" | "url" | "text" | "pinned"
    property bool quickAddOpen: false
    property bool searchOpen: false
    property string searchQuery: ""
    property string expandedId: ""
    property string editingId: ""
    property string editingDraft: ""
    property var selectedIds: []
    property string lastAnchorId: ""
    property string feedbackId: ""
    property string feedbackText: ""
    property bool dropFlash: false
    property string statusBannerText: ""
    property bool statusBannerVisible: false

    // Quick Look lightbox state
    property var quickLookItem: null
    readonly property bool quickLookOpen: !!quickLookItem

    readonly property bool isGridView: (root.shellState?.shelfViewMode ?? "list") === "grid"
    readonly property int gridColumns: root.panelWidth >= 460 ? 3 : 2
    readonly property bool autoPopEnabled: !!(root.shellState?.shelfAutoPop)
    readonly property bool autoCaptureEnabled: !!(root.shellState?.shelfAutoAddCapture)

    readonly property var rawItems: root.shellState ? (root.shellState.shelfItems || []) : []
    readonly property int fileCount: rawItems.filter(i => i && (i.kind === "file" || i.kind === "image")).length
    readonly property int urlCount: rawItems.filter(i => i && i.kind === "url").length
    readonly property int textCount: rawItems.filter(i => i && i.kind === "text").length
    readonly property int pinnedCount: rawItems.filter(i => i && i.pinned).length
    readonly property int unpinnedCount: rawItems.length - pinnedCount
    readonly property int missingCount: rawItems.filter(i => i && i.missing).length

    readonly property var filteredItems: {
        const q = searchQuery.trim().toLowerCase();
        return rawItems.filter(item => {
            if (!item) return false;
            if (filterMode === "file" && item.kind !== "file" && item.kind !== "image") return false;
            if (filterMode === "url" && item.kind !== "url") return false;
            if (filterMode === "text" && item.kind !== "text") return false;
            if (filterMode === "pinned" && !item.pinned) return false;
            if (q) {
                const hay = (
                    String(item.title || "") + " " +
                    String(item.subtitle || "") + " " +
                    String(item.value || "") + " " +
                    String(item.path || "") + " " +
                    String(item.sizeText || "") + " " +
                    String(item.dimText || "")
                ).toLowerCase();
                if (hay.indexOf(q) < 0) return false;
            }
            return true;
        });
    }

    readonly property var imageItems: rawItems.filter(i => i && i.kind === "image" && i.path && !i.missing)
    readonly property var selectedItems: {
        const set = {};
        for (let i = 0; i < selectedIds.length; ++i) set[selectedIds[i]] = true;
        return rawItems.filter(it => it && set[it.id]);
    }
    readonly property var selectedFileIds: selectedItems
        .filter(it => (it.kind === "file" || it.kind === "image") && it.path && !it.missing)
        .map(it => it.id)

    onRawItemsChanged: {
        // Prune stale selections & expanded/editing IDs
        const valid = {};
        for (let i = 0; i < rawItems.length; ++i) {
            if (rawItems[i] && rawItems[i].id) valid[rawItems[i].id] = true;
        }
        const nextSel = selectedIds.filter(id => !!valid[id]);
        if (nextSel.length !== selectedIds.length) selectedIds = nextSel;
        if (expandedId && !valid[expandedId]) expandedId = "";
        if (editingId && !valid[editingId]) editingId = "";
        if (quickLookItem && !valid[quickLookItem.id]) quickLookItem = null;
    }

    Connections {
        target: root.shellState || null
        function onShelfZipDone(ok, path, msg) {
            root.showStatusBanner(msg);
            if (ok) root.clearSelection();
        }
    }

    function isSelected(id) {
        return selectedIds.indexOf(id) >= 0;
    }
    function toggleSelect(id, shiftHeld) {
        if (!id) return;
        if (shiftHeld && lastAnchorId) {
            const list = filteredItems;
            let a = -1, b = -1;
            for (let i = 0; i < list.length; ++i) {
                if (list[i].id === lastAnchorId) a = i;
                if (list[i].id === id) b = i;
            }
            if (a >= 0 && b >= 0) {
                const lo = Math.min(a, b);
                const hi = Math.max(a, b);
                const merged = selectedIds.slice();
                for (let i = lo; i <= hi; ++i) {
                    if (merged.indexOf(list[i].id) < 0) merged.push(list[i].id);
                }
                selectedIds = merged;
                return;
            }
        }
        lastAnchorId = id;
        const idx = selectedIds.indexOf(id);
        if (idx >= 0) {
            const next = selectedIds.slice();
            next.splice(idx, 1);
            selectedIds = next;
        } else {
            selectedIds = [...selectedIds, id];
        }
    }
    function clearSelection() {
        selectedIds = [];
        lastAnchorId = "";
    }
    function selectAllVisible() {
        selectedIds = filteredItems.map(it => it.id);
    }

    function flashItem(id, label) {
        feedbackId = id;
        feedbackText = label;
        feedbackTimer.restart();
    }
    function triggerDropFlash() {
        dropFlash = true;
        dropFlashTimer.restart();
    }
    function showStatusBanner(msg) {
        statusBannerText = msg || "";
        statusBannerVisible = !!msg;
        statusBannerTimer.restart();
    }

    function iconFor(item) {
        if (!item) return "text-x-generic-symbolic";
        if (item.missing) return "dialog-warning-symbolic";
        if (item.kind === "image") return "image-x-generic-symbolic";
        if (item.kind === "url") return "insert-link-symbolic";
        if (item.kind === "file") {
            if (item.isDir) return "folder-open-symbolic";
            if (item.isVideo) return "video-x-generic-symbolic";
            if (/\.zip$/i.test(String(item.path || item.title || ""))) return "package-x-generic-symbolic";
            return "text-x-generic-symbolic";
        }
        return "accessories-text-editor-symbolic";
    }

    function metaLineFor(item) {
        if (!item) return "";
        if (item.missing) return "リンク切れ · ファイルが見つかりません";
        const parts = [];
        if (item.pinned) parts.push("Pinned");
        if (item.kind === "image" && item.dimText) parts.push(item.dimText);
        if ((item.kind === "file" || item.kind === "image") && item.sizeText) parts.push(item.sizeText);
        else if (item.subtitle) parts.push(item.subtitle);
        if (item.time) parts.push(item.time);
        return parts.join(" · ");
    }

    function parentDirOf(filePath) {
        const s = String(filePath || "");
        const idx = s.lastIndexOf("/");
        return idx > 0 ? s.slice(0, idx) : "/";
    }

    function pathToFileUrl(filePath) {
        const s = String(filePath || "");
        if (!s) return "";
        return "file://" + s.split("/").map(seg => encodeURIComponent(seg)).join("/");
    }

    function copyItem(item) {
        if (!item || !root.shellState) return;
        if (item.kind === "image" && item.path && !item.missing) {
            root.shellState.copyClipboardEntry({
                type: "image",
                id: item.path,
                path: item.path,
                mime: item.mime || "image/png"
            });
        } else {
            root.shellState.copyToClipboard(String(item.value || item.path || ""));
        }
        root.flashItem(item.id, "Copied");
    }

    function copySelectedItems() {
        if (!root.shellState || selectedItems.length === 0) return;
        if (selectedItems.length === 1) {
            copyItem(selectedItems[0]);
            return;
        }
        const joined = selectedItems.map(it => String(it.path || it.value || it.title || "")).filter(Boolean).join("\n");
        if (joined) {
            root.shellState.copyToClipboard(joined);
            showStatusBanner(selectedItems.length + " 件をコピーしました");
        }
    }

    function startInlineEdit(item) {
        if (!item || item.kind !== "text") return;
        editingId = item.id;
        editingDraft = String(item.value || item.title || "");
        expandedId = "";
    }
    function commitInlineEdit() {
        if (!editingId || !root.shellState) return;
        const id = editingId;
        if (root.shellState.updateShelfTextItem(id, editingDraft)) {
            flashItem(id, "Saved");
        }
        editingId = "";
        editingDraft = "";
    }
    function cancelInlineEdit() {
        editingId = "";
        editingDraft = "";
    }

    function openQuickLook(item) {
        if (!item || item.kind !== "image" || !item.path || item.missing) return;
        quickLookItem = item;
    }
    function stepQuickLook(delta) {
        if (!quickLookItem || imageItems.length <= 1) return;
        let idx = -1;
        for (let i = 0; i < imageItems.length; ++i) {
            if (imageItems[i].id === quickLookItem.id) { idx = i; break; }
        }
        if (idx < 0) return;
        const nextIdx = (idx + delta + imageItems.length) % imageItems.length;
        quickLookItem = imageItems[nextIdx];
    }

    function mimeDataForItems(items) {
        const uris = [];
        const plains = [];
        for (let i = 0; i < items.length; ++i) {
            const it = items[i];
            if (!it) continue;
            if ((it.kind === "file" || it.kind === "image") && it.path) {
                uris.push(pathToFileUrl(it.path));
                plains.push(it.path);
            } else if (it.kind === "url" && it.value) {
                uris.push(String(it.value));
                plains.push(String(it.value));
            } else {
                plains.push(String(it.value || it.title || ""));
            }
        }
        const mime = {};
        if (uris.length > 0) mime["text/uri-list"] = uris.join("\r\n") + "\r\n";
        if (plains.length > 0) mime["text/plain"] = plains.join("\n");
        return mime;
    }

    // Unified single/multi drag launcher using grabToImage preview
    function beginDrag(items, previewSourceItem, pressCheckFn) {
        if (!items || items.length === 0) return;
        const ids = items.map(it => it.id);
        multiDragProxy.dragIds = ids;
        multiDragProxy.Drag.mimeData = mimeDataForItems(items);
        if (root.shellState) root.shellState.shelfDraggingOut = true;

        const targetGrab = (items.length > 1) ? offscreenFanSnapshot : (previewSourceItem || offscreenFanSnapshot);
        if (items.length > 1) {
            offscreenFanSnapshot.snapshotItems = items.slice(0, 3);
            offscreenFanSnapshot.totalCount = items.length;
        }
        targetGrab.grabToImage(function(res) {
            if (pressCheckFn && !pressCheckFn()) {
                if (root.shellState) root.shellState.shelfDraggingOut = false;
                return;
            }
            if (res && res.url) multiDragProxy.Drag.imageSource = res.url;
            multiDragProxy.Drag.hotSpot = Qt.point(targetGrab.width * 0.5, targetGrab.height * 0.5);
            multiDragProxy.Drag.active = true;
        });
    }

    // Shared Drag proxy for single & fanned-stack multi-drag
    Item {
        id: multiDragProxy
        width: 1; height: 1
        property var dragIds: []
        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction
        Drag.onDragFinished: function(dropAction) {
            multiDragProxy.Drag.active = false;
            if (root.shellState) root.shellState.shelfDraggingOut = false;
            if (dropAction !== Qt.IgnoreAction && root.shellState && root.shellState.shelfAutoPop && dragIds.length > 0) {
                const popped = root.shellState.popShelfItemsAfterDrag(dragIds);
                if (popped > 0 && dragIds.length > 1) root.clearSelection();
            }
            dragIds = [];
        }
    }

    // Off-canvas high-DPI fanned card stack renderer captured via grabToImage() for multi-drag cursor preview
    Item {
        id: offscreenFanSnapshot
        x: -2400
        y: -2400
        width: 148
        height: 92
        visible: true
        property var snapshotItems: root.selectedItems.slice(0, 3)
        property int totalCount: root.selectedItems.length

        Repeater {
            model: offscreenFanSnapshot.snapshotItems
            delegate: Rectangle {
                required property var modelData
                required property int index
                readonly property int cnt: Math.max(1, offscreenFanSnapshot.snapshotItems.length)
                readonly property real angle: cnt === 1 ? 0 : (index === 0 ? -10 : (index === 1 ? 0 : 10))
                readonly property real dx: cnt === 1 ? 0 : (index === 0 ? -12 : (index === 1 ? 0 : 12))
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: dx
                anchors.verticalCenterOffset: index === 1 ? -2 : 2
                width: 96; height: 64; radius: 14
                rotation: angle
                z: index === 1 ? 3 : index
                color: LivePalette.color.surfaceContainerHigh
                border.width: 1
                border.color: Qt.alpha(LivePalette.color.primary, 0.45)

                ClippingRectangle {
                    visible: modelData.kind === "image" && !!modelData.path && !modelData.missing
                    anchors.fill: parent
                    anchors.margins: 3
                    radius: 11
                    color: LivePalette.color.surface
                    Image {
                        anchors.fill: parent
                        source: modelData.kind === "image" && modelData.path ? root.pathToFileUrl(modelData.path) : ""
                        fillMode: Image.PreserveAspectCrop
                    }
                }
                Column {
                    visible: !(modelData.kind === "image" && !!modelData.path && !modelData.missing)
                    anchors.centerIn: parent
                    width: parent.width - 14
                    spacing: 3
                    SymbolIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        implicitWidth: 18; implicitHeight: 18
                        iconName: root.iconFor(modelData)
                        tint: LivePalette.color.primary
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: String(modelData.title || "")
                        font.pixelSize: 9; font.weight: Font.DemiBold
                        color: LivePalette.color.onSurface
                        elide: Text.ElideRight
                    }
                }
            }
        }

        // Count pill badge
        Rectangle {
            z: 10
            anchors { right: parent.right; top: parent.top; rightMargin: 10; topMargin: 4 }
            width: Math.max(24, fanBadgeTxt.implicitWidth + 12)
            height: 24
            radius: 12
            color: LivePalette.color.primary
            Text {
                id: fanBadgeTxt
                anchors.centerIn: parent
                text: String(offscreenFanSnapshot.totalCount)
                font.pixelSize: 11
                font.weight: Font.Bold
                color: LivePalette.color.onPrimary
            }
        }
    }

    Timer {
        id: feedbackTimer
        interval: 1250
        onTriggered: { root.feedbackId = ""; root.feedbackText = ""; }
    }
    Timer {
        id: dropFlashTimer
        interval: 900
        onTriggered: root.dropFlash = false
    }
    Timer {
        id: statusBannerTimer
        interval: 2200
        onTriggered: root.statusBannerVisible = false
    }

    // Passive full-area DropArea inside DropShelf (so dropping anywhere on list/grid works!)
    DropArea {
        id: fullShelfDropArea
        anchors.fill: parent
        z: 1
        enabled: !(root.shellState && root.shellState.shelfDraggingOut)
        onEntered: function(drag) {
            if (drag.hasUrls || drag.hasText) drag.accept(Qt.CopyAction);
        }
        onDropped: function(drop) {
            if (!root.shellState) return;
            if (drop.hasUrls && drop.urls.length > 0) {
                root.shellState.addShelfUrls(drop.urls);
                drop.accept(Qt.CopyAction);
                root.triggerDropFlash();
            } else if (drop.hasText && drop.text.trim().length > 0) {
                root.shellState.addShelfText(drop.text);
                drop.accept(Qt.CopyAction);
                root.triggerDropFlash();
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        z: 2
        spacing: 8

        // ================= TOP TOOLBAR =================
        RowLayout {
            Layout.fillWidth: true
            spacing: 5

            Text {
                text: "Shelf (" + root.filteredItems.length
                    + (root.filteredItems.length !== root.rawItems.length ? " / " + root.rawItems.length : "") + ")"
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: LivePalette.color.onSurfaceVariant
            }

            Rectangle {
                visible: root.missingCount > 0
                implicitHeight: 18
                implicitWidth: missWarnRow.implicitWidth + 10
                radius: 9
                color: LivePalette.color.errorContainer
                Row {
                    id: missWarnRow
                    anchors.centerIn: parent
                    spacing: 3
                    SymbolIcon { anchors.verticalCenter: parent.verticalCenter; implicitWidth: 10; implicitHeight: 10; iconName: "dialog-warning-symbolic"; tint: LivePalette.color.error }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: root.missingCount + " 切れ"; font.pixelSize: 9; font.weight: Font.Bold; color: LivePalette.color.error }
                }
            }

            Item { Layout.fillWidth: true }

            // Collapsible Search toggle
            Rectangle {
                readonly property bool active: root.searchOpen || root.searchQuery.length > 0
                Layout.preferredWidth: 28; Layout.preferredHeight: 28
                radius: sToggleM.pressed ? 8 : (active ? 9 : 14)
                color: active ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                scale: sToggleM.pressed ? 0.90 : 1.0
                Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                SymbolIcon {
                    anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13
                    iconName: "system-search-symbolic"
                    tint: parent.active ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                }
                MouseArea {
                    id: sToggleM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.searchOpen = !root.searchOpen;
                        if (root.searchOpen) Qt.callLater(() => shelfSearchInput.forceActiveFocus());
                        else root.searchQuery = "";
                    }
                }
            }

            // List <-> Grid view toggle
            Rectangle {
                Layout.preferredWidth: 28; Layout.preferredHeight: 28
                radius: vToggleM.pressed ? 8 : (root.isGridView ? 9 : 14)
                color: root.isGridView ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                scale: vToggleM.pressed ? 0.90 : 1.0
                Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                SymbolIcon {
                    anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13
                    iconName: root.isGridView ? "view-list-symbolic" : "view-grid-symbolic"
                    tint: root.isGridView ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                }
                MouseArea {
                    id: vToggleM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: if (root.shellState) root.shellState.setShelfViewMode(root.isGridView ? "list" : "grid")
                }
            }

            // Quick add inline input toggle
            Rectangle {
                Layout.preferredWidth: 28; Layout.preferredHeight: 28
                radius: qaM.pressed ? 8 : (root.quickAddOpen ? 9 : 14)
                color: root.quickAddOpen ? LivePalette.color.primary : LivePalette.color.surfaceContainer
                scale: qaM.pressed ? 0.90 : 1.0
                Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                SymbolIcon {
                    anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13
                    iconName: "list-add-symbolic"
                    tint: root.quickAddOpen ? LivePalette.color.onPrimary : LivePalette.color.onSurfaceVariant
                }
                MouseArea {
                    id: qaM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.quickAddOpen = !root.quickAddOpen;
                        if (root.quickAddOpen) Qt.callLater(() => qaInput.forceActiveFocus());
                    }
                }
            }

            // Clear unpinned
            SettingsActionButton {
                visible: root.unpinnedCount > 0 && root.selectedIds.length === 0
                implicitHeight: 28
                horizontalPadding: 10
                text: root.pinnedCount > 0 && root.panelWidth >= 360 ? "Clear unpinned" : "Clear"
                onClicked: if (root.shellState) root.shellState.clearShelf()
            }
        }

        // ================= COLLAPSIBLE SEARCH BAR =================
        Item {
            Layout.fillWidth: true
            implicitHeight: root.searchOpen ? 36 : 0
            opacity: root.searchOpen ? 1.0 : 0.0
            clip: true
            visible: implicitHeight > 1
            Behavior on implicitHeight { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }

            Rectangle {
                anchors.fill: parent
                radius: 14
                color: LivePalette.color.surfaceContainerHigh

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 6
                    spacing: 6

                    SymbolIcon { implicitWidth: 13; implicitHeight: 13; iconName: "system-search-symbolic"; tint: LivePalette.color.onSurfaceVariant }

                    TextInput {
                        id: shelfSearchInput
                        Layout.fillWidth: true
                        text: root.searchQuery
                        onTextChanged: root.searchQuery = text
                        font.pixelSize: 12
                        color: LivePalette.color.onSurface
                        selectionColor: LivePalette.color.primaryContainer
                        selectedTextColor: LivePalette.color.onSurface
                        clip: true
                        Keys.onEscapePressed: {
                            root.searchQuery = "";
                            root.searchOpen = false;
                        }
                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            visible: !shelfSearchInput.text
                            text: "ファイル名・URL・テキストを検索…"
                            font.pixelSize: 12
                            color: LivePalette.color.onSurfaceVariant
                        }
                    }

                    Rectangle {
                        visible: root.searchQuery.length > 0
                        Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11
                        color: sClrM.containsMouse ? LivePalette.color.surface : "transparent"
                        SymbolIcon { anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11; iconName: "window-close-symbolic"; tint: LivePalette.color.onSurfaceVariant }
                        MouseArea { id: sClrM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.searchQuery = "" }
                    }
                }
            }
        }

        // ================= COMPACT DROP TARGET =================
        Rectangle {
            id: dropZone
            readonly property bool dragActive: fullShelfDropArea.containsDrag
            Layout.fillWidth: true
            implicitHeight: dragActive ? 88 : (root.rawItems.length === 0 ? 104 : 52)
            radius: dragActive ? 24 : 18
            color: dragActive || root.dropFlash
                ? LivePalette.color.primaryContainer
                : LivePalette.color.surfaceContainer
            scale: dragActive ? 1.015 : 1.0
            Behavior on implicitHeight { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
            Behavior on radius { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

            Row {
                visible: !dropZone.dragActive && !root.dropFlash && root.rawItems.length > 0
                anchors.centerIn: parent
                spacing: 8
                Rectangle {
                    width: 26; height: 26; radius: 13
                    anchors.verticalCenter: parent.verticalCenter
                    color: LivePalette.color.surfaceContainerHigh
                    SymbolIcon { anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13; iconName: "document-save-symbolic"; tint: LivePalette.color.primary }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "ドロップして棚に追加 · 左端/上バーも対応"
                    font.pixelSize: 11
                    color: LivePalette.color.onSurfaceVariant
                }
            }

            Column {
                visible: dropZone.dragActive || root.dropFlash || root.rawItems.length === 0
                anchors.centerIn: parent
                spacing: 4

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: dropZone.dragActive ? 34 : 28
                    height: dropZone.dragActive ? 34 : 28
                    radius: width / 2
                    color: dropZone.dragActive || root.dropFlash ? LivePalette.color.primary : LivePalette.color.surfaceContainerHigh
                    Behavior on width { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                    Behavior on height { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                    SymbolIcon {
                        anchors.centerIn: parent
                        implicitWidth: 15; implicitHeight: 15
                        iconName: root.dropFlash ? "object-select-symbolic" : "document-save-symbolic"
                        tint: (dropZone.dragActive || root.dropFlash) ? LivePalette.color.onPrimary : LivePalette.color.primary
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: dropZone.dragActive
                        ? "離して棚に追加"
                        : (root.dropFlash ? "棚に追加しました" : "ファイル・URL・テキストをドロップ")
                    font.pixelSize: 12
                    font.weight: (dropZone.dragActive || root.dropFlash) ? Font.DemiBold : Font.Medium
                    color: (dropZone.dragActive || root.dropFlash) ? LivePalette.color.primary : LivePalette.color.onSurface
                }
                Text {
                    visible: !dropZone.dragActive && !root.dropFlash && root.rawItems.length === 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "閉じた状態でも左レールや上バーにドロップできます"
                    font.pixelSize: 10
                    color: LivePalette.color.onSurfaceVariant
                }
            }
        }

        // ================= QUICK ACTIONS & PERSISTENT UX TOGGLES =================
        Flickable {
            Layout.fillWidth: true
            implicitHeight: 30
            contentWidth: optRow.implicitWidth
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Row {
                id: optRow
                spacing: 6

                // Paste from Clipboard
                Rectangle {
                    height: 28; width: pasteChipR.implicitWidth + 18
                    radius: pasteM.pressed ? 8 : 14
                    color: LivePalette.color.primaryContainer
                    scale: pasteM.pressed ? 0.94 : 1.0
                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Row {
                        id: pasteChipR; anchors.centerIn: parent; spacing: 5
                        SymbolIcon { anchors.verticalCenter: parent.verticalCenter; implicitWidth: 12; implicitHeight: 12; iconName: "edit-paste-symbolic"; tint: LivePalette.color.primary }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Paste"; font.pixelSize: 11; font.weight: Font.DemiBold; color: LivePalette.color.primary }
                    }
                    MouseArea {
                        id: pasteM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.shellState && root.shellState.addShelfFromClipboard()) {
                                root.triggerDropFlash();
                            }
                        }
                    }
                }

                // Auto-pop toggle (auto-remove unpinned after drag-out)
                Rectangle {
                    height: 28; width: autoPopR.implicitWidth + 18
                    radius: apM.pressed ? 8 : (root.autoPopEnabled ? 10 : 14)
                    color: root.autoPopEnabled ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                    scale: apM.pressed ? 0.94 : 1.0
                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Row {
                        id: autoPopR; anchors.centerIn: parent; spacing: 5
                        Rectangle {
                            visible: root.autoPopEnabled
                            anchors.verticalCenter: parent.verticalCenter
                            width: 5; height: 5; radius: 2.5
                            color: LivePalette.color.primary
                        }
                        SymbolIcon {
                            anchors.verticalCenter: parent.verticalCenter; implicitWidth: 12; implicitHeight: 12
                            iconName: "go-up-symbolic"
                            tint: root.autoPopEnabled ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Auto-pop"
                            font.pixelSize: 10; font.weight: root.autoPopEnabled ? Font.DemiBold : Font.Medium
                            color: root.autoPopEnabled ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                        }
                    }
                    MouseArea {
                        id: apM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!root.shellState) return;
                            const next = !root.autoPopEnabled;
                            root.shellState.setShelfAutoPop(next);
                            root.showStatusBanner(next ? "Auto-pop ON（ドラッグ後にピン外を自動削除）" : "Auto-pop OFF");
                        }
                    }
                }

                // Auto-add screenshots / recordings toggle
                Rectangle {
                    height: 28; width: autoCapR.implicitWidth + 18
                    radius: acM.pressed ? 8 : (root.autoCaptureEnabled ? 10 : 14)
                    color: root.autoCaptureEnabled ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                    scale: acM.pressed ? 0.94 : 1.0
                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Row {
                        id: autoCapR; anchors.centerIn: parent; spacing: 5
                        Rectangle {
                            visible: root.autoCaptureEnabled
                            anchors.verticalCenter: parent.verticalCenter
                            width: 5; height: 5; radius: 2.5
                            color: LivePalette.color.primary
                        }
                        SymbolIcon {
                            anchors.verticalCenter: parent.verticalCenter; implicitWidth: 12; implicitHeight: 12
                            iconName: "camera-photo-symbolic"
                            tint: root.autoCaptureEnabled ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Capture自動追加"
                            font.pixelSize: 10; font.weight: root.autoCaptureEnabled ? Font.DemiBold : Font.Medium
                            color: root.autoCaptureEnabled ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                        }
                    }
                    MouseArea {
                        id: acM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!root.shellState) return;
                            const next = !root.autoCaptureEnabled;
                            root.shellState.setShelfAutoAddCapture(next);
                            root.showStatusBanner(next ? "スクショ・録画を自動で棚に追加します" : "スクショ・録画の自動追加 OFF");
                        }
                    }
                }
            }
        }

        // ================= INLINE QUICK ADD FIELD =================
        Item {
            Layout.fillWidth: true
            implicitHeight: root.quickAddOpen ? 38 : 0
            opacity: root.quickAddOpen ? 1.0 : 0.0
            clip: true
            visible: implicitHeight > 1
            Behavior on implicitHeight { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }

            RowLayout {
                anchors.fill: parent
                spacing: 6
                TextField {
                    id: qaInput
                    Layout.fillWidth: true; implicitHeight: 36
                    placeholderText: "URL・パス・テキストを入力（Enter）"
                    font.pixelSize: 12; leftPadding: 12; rightPadding: 10
                    color: LivePalette.color.onSurface
                    placeholderTextColor: LivePalette.color.onSurfaceVariant
                    background: Rectangle { radius: 14; color: LivePalette.color.surfaceContainerHigh }
                    Keys.onEscapePressed: root.quickAddOpen = false
                    onAccepted: {
                        if (text.trim() && root.shellState) {
                            root.shellState.addShelfText(text);
                            text = "";
                            root.quickAddOpen = false;
                            root.triggerDropFlash();
                        }
                    }
                }
                SettingsActionButton {
                    implicitHeight: 36; horizontalPadding: 14; primary: true; text: "Add"
                    enabled: qaInput.text.trim().length > 0
                    onClicked: {
                        if (qaInput.text.trim() && root.shellState) {
                            root.shellState.addShelfText(qaInput.text);
                            qaInput.text = "";
                            root.quickAddOpen = false;
                            root.triggerDropFlash();
                        }
                    }
                }
            }
        }

        // ================= FANNED STACK MULTI-SELECT & MULTI-DRAG BAR =================
        Item {
            id: multiSelectBar
            readonly property bool shown: root.selectedIds.length > 0
            Layout.fillWidth: true
            implicitHeight: shown ? 54 : 0
            opacity: shown ? 1.0 : 0.0
            clip: true
            visible: implicitHeight > 1
            Behavior on implicitHeight { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }

            Rectangle {
                anchors.fill: parent
                radius: 18
                color: LivePalette.color.primaryContainer

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    spacing: 8

                    // Interactive Fanned Card Stack (drag this to drag ALL selected items at once!)
                    Item {
                        id: fanStackHandle
                        Layout.preferredWidth: 50
                        Layout.preferredHeight: 38
                        scale: fanDragMouse.pressed ? 0.92 : (fanDragMouse.containsMouse ? 1.06 : 1.0)
                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                        Repeater {
                            model: root.selectedItems.slice(0, 3)
                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                readonly property int c: Math.max(1, Math.min(3, root.selectedItems.length))
                                anchors.centerIn: parent
                                anchors.horizontalCenterOffset: c === 1 ? 0 : (index === 0 ? -6 : (index === 1 ? 0 : 6))
                                width: 26; height: 24; radius: 7
                                rotation: c === 1 ? 0 : (index === 0 ? -12 : (index === 1 ? 0 : 12))
                                z: index === 1 ? 3 : index
                                color: LivePalette.color.surface
                                border.width: 1
                                border.color: Qt.alpha(LivePalette.color.primary, 0.5)

                                ClippingRectangle {
                                    visible: modelData.kind === "image" && !!modelData.path && !modelData.missing
                                    anchors.fill: parent; anchors.margins: 1.5; radius: 5.5
                                    Image {
                                        anchors.fill: parent
                                        source: modelData.kind === "image" && modelData.path ? root.pathToFileUrl(modelData.path) : ""
                                        fillMode: Image.PreserveAspectCrop
                                    }
                                }
                                SymbolIcon {
                                    visible: !(modelData.kind === "image" && !!modelData.path && !modelData.missing)
                                    anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11
                                    iconName: root.iconFor(modelData)
                                    tint: LivePalette.color.primary
                                }
                            }
                        }

                        Rectangle {
                            z: 8
                            anchors { right: parent.right; top: parent.top; rightMargin: -2; topMargin: -2 }
                            width: 18; height: 18; radius: 9
                            color: LivePalette.color.primary
                            Text {
                                anchors.centerIn: parent
                                text: String(root.selectedIds.length)
                                font.pixelSize: 9; font.weight: Font.Bold
                                color: LivePalette.color.onPrimary
                            }
                        }

                        MouseArea {
                            id: fanDragMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.OpenHandCursor
                            property real sx: 0
                            property real sy: 0
                            property bool dragStarted: false
                            onPressed: function(e) { sx = e.x; sy = e.y; dragStarted = false; }
                            onPositionChanged: function(e) {
                                if (pressed && !dragStarted && (Math.abs(e.x - sx) > 5 || Math.abs(e.y - sy) > 5)) {
                                    dragStarted = true;
                                    root.beginDrag(root.selectedItems, offscreenFanSnapshot, function() { return fanDragMouse.pressed; });
                                }
                            }
                            onReleased: {
                                if (!multiDragProxy.Drag.active && root.shellState) root.shellState.shelfDraggingOut = false;
                            }
                            onCanceled: {
                                dragStarted = false;
                                if (root.shellState) root.shellState.shelfDraggingOut = false;
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.fillWidth: true
                            text: root.selectedIds.length + " 件を選択中"
                            font.pixelSize: 12; font.weight: Font.DemiBold
                            color: LivePalette.color.primary
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            text: "束をドラッグでまとめて送信"
                            font.pixelSize: 10
                            color: LivePalette.color.onSurfaceVariant
                            elide: Text.ElideRight
                        }
                    }

                    // 1-Click ZIP archive button (when >= 1 real file selected)
                    Rectangle {
                        visible: root.selectedFileIds.length > 0
                        implicitHeight: 28
                        implicitWidth: zipBtnRow.implicitWidth + 14
                        radius: zipM.pressed ? 8 : 14
                        color: LivePalette.color.primary
                        opacity: (root.shellState && root.shellState.shelfZipping) ? 0.6 : 1.0
                        scale: zipM.pressed ? 0.92 : 1.0
                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                        Row {
                            id: zipBtnRow; anchors.centerIn: parent; spacing: 4
                            SymbolIcon { anchors.verticalCenter: parent.verticalCenter; implicitWidth: 12; implicitHeight: 12; iconName: "package-x-generic-symbolic"; tint: LivePalette.color.onPrimary }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: (root.shellState && root.shellState.shelfZipping) ? "…" : "ZIP"
                                font.pixelSize: 10; font.weight: Font.Bold
                                color: LivePalette.color.onPrimary
                            }
                        }
                        MouseArea {
                            id: zipM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            enabled: !(root.shellState && root.shellState.shelfZipping)
                            onClicked: if (root.shellState) root.shellState.zipShelfItems(root.selectedFileIds)
                        }
                    }

                    // Copy all selected
                    Rectangle {
                        width: 28; height: 28; radius: 14
                        color: cAllM.containsMouse ? LivePalette.color.surface : Qt.alpha(LivePalette.color.surface, 0.55)
                        SymbolIcon { anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13; iconName: "edit-copy-symbolic"; tint: LivePalette.color.primary }
                        MouseArea { id: cAllM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.copySelectedItems() }
                    }

                    // Delete selected (with 4s Undo)
                    Rectangle {
                        width: 28; height: 28; radius: 14
                        color: dAllM.containsMouse ? LivePalette.color.errorContainer : Qt.alpha(LivePalette.color.surface, 0.55)
                        SymbolIcon { anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13; iconName: "edit-delete-symbolic"; tint: dAllM.containsMouse ? LivePalette.color.error : LivePalette.color.onSurfaceVariant }
                        MouseArea {
                            id: dAllM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!root.shellState) return;
                                root.shellState.removeShelfItems(root.selectedIds);
                                root.clearSelection();
                            }
                        }
                    }

                    // Clear selection
                    Rectangle {
                        width: 26; height: 26; radius: 13
                        color: clrSelM.containsMouse ? LivePalette.color.surface : "transparent"
                        SymbolIcon { anchors.centerIn: parent; implicitWidth: 12; implicitHeight: 12; iconName: "window-close-symbolic"; tint: LivePalette.color.primary }
                        MouseArea { id: clrSelM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.clearSelection() }
                    }
                }
            }
        }

        // ================= FILTER CHIPS =================
        Flickable {
            visible: root.rawItems.length > 0
            Layout.fillWidth: true
            implicitHeight: 28
            contentWidth: sfRow.implicitWidth
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Row {
                id: sfRow; spacing: 5
                Repeater {
                    model: [
                        { k: "all",    l: "All",    c: root.rawItems.length },
                        { k: "file",   l: "Files",  c: root.fileCount },
                        { k: "url",    l: "Links",  c: root.urlCount },
                        { k: "text",   l: "Text",   c: root.textCount },
                        { k: "pinned", l: "Pinned", c: root.pinnedCount }
                    ]
                    delegate: Rectangle {
                        id: sfChip
                        required property var modelData
                        readonly property bool sel: root.filterMode === modelData.k
                        height: 26; radius: sfM.pressed ? 7 : (sel ? 9 : 13)
                        width: sfTxt.implicitWidth + 14
                        color: sel ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                        scale: sfM.pressed ? 0.93 : 1.0
                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                        Text {
                            id: sfTxt; anchors.centerIn: parent
                            text: sfChip.modelData.c > 0 ? (sfChip.modelData.l + " " + sfChip.modelData.c) : sfChip.modelData.l
                            font.pixelSize: 10; font.weight: sfChip.sel ? Font.DemiBold : Font.Medium
                            color: sfChip.sel ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                        }
                        MouseArea { id: sfM; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.filterMode = sfChip.modelData.k }
                    }
                }
            }
        }

        // ================= MAIN ITEMS AREA (LIST VIEW <-> GRID VIEW) =================
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // ---------- LIST VIEW (Clean Yoink Cards, Hover Overlay + Click-Expand) ----------
            ListView {
                id: shelfListView
                anchors.fill: parent
                visible: !root.isGridView
                clip: true
                spacing: 6
                bottomMargin: 44
                model: root.filteredItems
                ScrollBar.vertical: ScrollBar {}
                add: Transition {
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.motion.fast; easing.type: Easing.OutCubic }
                    NumberAnimation { property: "scale"; from: 0.92; to: 1.0; duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard }
                }
                displaced: Transition {
                    NumberAnimation { properties: "y"; duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
                }

                delegate: Rectangle {
                    id: sCard
                    required property var modelData
                    readonly property bool isImage: modelData.kind === "image"
                    readonly property bool isFile: modelData.kind === "file" || modelData.kind === "image"
                    readonly property bool isUrl: modelData.kind === "url"
                    readonly property bool isText: modelData.kind === "text"
                    readonly property bool isPinned: !!modelData.pinned
                    readonly property bool isMissing: !!modelData.missing
                    readonly property bool selected: root.isSelected(modelData.id)
                    readonly property bool expanded: root.expandedId === modelData.id
                    readonly property bool editing: root.editingId === modelData.id
                    readonly property bool hasFb: root.feedbackId !== "" && root.feedbackId === modelData.id
                    readonly property bool hovered: sHover.hovered

                    width: ListView.view.width - 2
                    implicitHeight: sCardCol.implicitHeight + 14
                    radius: hasFb || selected ? 20 : (hovered ? 18 : 16)
                    color: hasFb || selected
                        ? LivePalette.color.primaryContainer
                        : (isMissing
                            ? Qt.alpha(LivePalette.color.errorContainer, 0.45)
                            : (isPinned ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer))
                    border.width: selected ? 1.5 : 0
                    border.color: selected ? LivePalette.color.primary : "transparent"
                    scale: bodyDragMouse.pressed ? 0.98 : 1.0
                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                    HoverHandler { id: sHover }

                    ColumnLayout {
                        id: sCardCol
                        anchors.fill: parent
                        anchors.leftMargin: 9
                        anchors.rightMargin: 8
                        anchors.topMargin: 7
                        anchors.bottomMargin: 7
                        spacing: 6

                        // Primary compact row
                        Item {
                            Layout.fillWidth: true
                            implicitHeight: Math.max(40, sHdrRow.implicitHeight)

                            MouseArea {
                                id: bodyDragMouse
                                z: 0
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                cursorShape: Qt.OpenHandCursor
                                property real sx: 0
                                property real sy: 0
                                property bool dragStarted: false
                                onPressed: function(e) {
                                    if (e.button === Qt.RightButton) {
                                        root.expandedId = sCard.expanded ? "" : sCard.modelData.id;
                                        return;
                                    }
                                    sx = e.x; sy = e.y; dragStarted = false;
                                }
                                onPositionChanged: function(e) {
                                    if ((e.buttons & Qt.LeftButton) && !dragStarted && !sCard.editing && (Math.abs(e.x - sx) > 7 || Math.abs(e.y - sy) > 7)) {
                                        dragStarted = true;
                                        if (sCard.selected && root.selectedItems.length > 1) {
                                            root.beginDrag(root.selectedItems, offscreenFanSnapshot, function() { return bodyDragMouse.pressed; });
                                        } else {
                                            root.beginDrag([sCard.modelData], sCard, function() { return bodyDragMouse.pressed; });
                                        }
                                    }
                                }
                                onReleased: {
                                    if (!multiDragProxy.Drag.active && root.shellState) root.shellState.shelfDraggingOut = false;
                                }
                                onCanceled: {
                                    dragStarted = false;
                                    if (root.shellState) root.shellState.shelfDraggingOut = false;
                                }
                                onClicked: function(e) {
                                    if (e.button !== Qt.LeftButton || dragStarted || sCard.editing) return;
                                    if ((e.modifiers & Qt.ControlModifier) || (e.modifiers & Qt.ShiftModifier)) {
                                        root.toggleSelect(sCard.modelData.id, !!(e.modifiers & Qt.ShiftModifier));
                                        return;
                                    }
                                    root.copyItem(sCard.modelData);
                                }
                                onDoubleClicked: function(e) {
                                    if (e.button !== Qt.LeftButton || sCard.editing) return;
                                    if (sCard.isImage && !sCard.isMissing) root.openQuickLook(sCard.modelData);
                                    else if (sCard.isText) root.startInlineEdit(sCard.modelData);
                                    else if ((sCard.isFile || sCard.isUrl) && !sCard.isMissing) {
                                        Quickshell.execDetached(["xdg-open", String(sCard.modelData.path || sCard.modelData.value || "")]);
                                    }
                                }
                            }

                            RowLayout {
                                id: sHdrRow
                                z: 1
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 9

                                // Thumbnail / Icon with subtle hover/multi-select checkbox badge
                                Item {
                                    Layout.preferredWidth: sCard.isImage && !sCard.isMissing ? 50 : 36
                                    Layout.preferredHeight: sCard.isImage && !sCard.isMissing ? 40 : 36

                                    ClippingRectangle {
                                        anchors.fill: parent
                                        radius: sCard.isImage && !sCard.isMissing ? 10 : 12
                                        color: sCard.isMissing ? LivePalette.color.errorContainer : LivePalette.color.surface

                                        Image {
                                            visible: sCard.isImage && !sCard.isMissing && status === Image.Ready
                                            anchors.fill: parent
                                            source: sCard.isImage && !sCard.isMissing && sCard.modelData.path ? root.pathToFileUrl(sCard.modelData.path) : ""
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            cache: false
                                            smooth: true
                                        }
                                        SymbolIcon {
                                            visible: !sCard.isImage || sCard.isMissing
                                            anchors.centerIn: parent
                                            implicitWidth: 16; implicitHeight: 16
                                            iconName: root.iconFor(sCard.modelData)
                                            tint: sCard.isMissing
                                                ? LivePalette.color.error
                                                : (sCard.isPinned || sCard.selected ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant)
                                        }
                                        MouseArea {
                                            visible: sCard.isImage && !sCard.isMissing
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.openQuickLook(sCard.modelData)
                                        }
                                    }

                                    // Selection checkbox pill (shown on hover or when any selection is active)
                                    Rectangle {
                                        readonly property bool showCheck: sCard.selected || sCard.hovered || root.selectedIds.length > 0
                                        anchors { left: parent.left; top: parent.top; margins: -3 }
                                        width: 18; height: 18; radius: 9
                                        color: sCard.selected ? LivePalette.color.primary : LivePalette.color.surfaceContainerHigh
                                        border.width: sCard.selected ? 0 : 1
                                        border.color: Qt.alpha(LivePalette.color.onSurfaceVariant, 0.45)
                                        opacity: showCheck ? 1.0 : 0.0
                                        scale: showCheck ? 1.0 : 0.7
                                        visible: opacity > 0.01
                                        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                                        SymbolIcon {
                                            visible: sCard.selected
                                            anchors.centerIn: parent
                                            implicitWidth: 10; implicitHeight: 10
                                            iconName: "object-select-symbolic"
                                            tint: LivePalette.color.onPrimary
                                        }
                                        MouseArea {
                                            anchors.fill: parent; anchors.margins: -3
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: function(e) { root.toggleSelect(sCard.modelData.id, !!(e.modifiers & Qt.ShiftModifier)); }
                                        }
                                    }
                                }

                                // Title & rich metadata
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2

                                    Text {
                                        Layout.fillWidth: true
                                        text: sCard.modelData.title || sCard.modelData.value || ""
                                        textFormat: Text.PlainText
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        color: sCard.isMissing ? LivePalette.color.error : LivePalette.color.onSurface
                                        maximumLineCount: sCard.isText ? 2 : 1
                                        wrapMode: sCard.isText ? Text.Wrap : Text.NoWrap
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: sCard.hasFb ? root.feedbackText : root.metaLineFor(sCard.modelData)
                                        textFormat: Text.PlainText
                                        font.pixelSize: 10
                                        font.weight: sCard.hasFb || sCard.isMissing ? Font.DemiBold : Font.Normal
                                        color: sCard.isMissing
                                            ? LivePalette.color.error
                                            : (sCard.hasFb || sCard.isPinned ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant)
                                        elide: Text.ElideMiddle
                                    }
                                }

                                // Subtle resting pin dot (only when NOT hovering/expanded)
                                Rectangle {
                                    visible: sCard.isPinned && !sCard.hovered && !sCard.expanded
                                    Layout.alignment: Qt.AlignVCenter
                                    width: 6; height: 6; radius: 3
                                    color: LivePalette.color.primary
                                }
                            }

                            // Floating Hover / Expanded quick controls pill (ZERO height jump!)
                            Rectangle {
                                id: hoverToolsPill
                                readonly property bool shown: !sCard.editing && (sCard.hovered || sCard.expanded)
                                z: 5
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                implicitHeight: 28
                                implicitWidth: hoverToolsRow.implicitWidth + 8
                                radius: 14
                                color: LivePalette.color.surfaceContainerHigh
                                opacity: shown ? 1.0 : 0.0
                                scale: shown ? 1.0 : 0.90
                                visible: opacity > 0.01
                                Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: 0.5 } }

                                Row {
                                    id: hoverToolsRow
                                    anchors.centerIn: parent
                                    spacing: 1

                                    // Quick Look (image) OR Inline Edit (text) OR Open (file/url)
                                    Rectangle {
                                        visible: (sCard.isImage && !sCard.isMissing) || sCard.isText || ((sCard.isFile || sCard.isUrl) && !sCard.isMissing)
                                        width: 24; height: 24; radius: 12
                                        color: qActM.containsMouse ? LivePalette.color.primaryContainer : "transparent"
                                        SymbolIcon {
                                            anchors.centerIn: parent; implicitWidth: 12; implicitHeight: 12
                                            iconName: sCard.isImage ? "zoom-in-symbolic" : (sCard.isText ? "document-edit-symbolic" : "document-open-symbolic")
                                            tint: qActM.containsMouse ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                        }
                                        MouseArea {
                                            id: qActM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (sCard.isImage) root.openQuickLook(sCard.modelData);
                                                else if (sCard.isText) root.startInlineEdit(sCard.modelData);
                                                else Quickshell.execDetached(["xdg-open", String(sCard.modelData.path || sCard.modelData.value || "")]);
                                            }
                                        }
                                    }

                                    // Pin toggle
                                    Rectangle {
                                        width: 24; height: 24; radius: 12
                                        color: spM.containsMouse ? LivePalette.color.primaryContainer : "transparent"
                                        SymbolIcon {
                                            anchors.centerIn: parent; implicitWidth: 12; implicitHeight: 12
                                            iconName: "view-pin-symbolic"
                                            rotation: sCard.isPinned ? 0 : 40
                                            tint: sCard.isPinned ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                            Behavior on rotation { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                        }
                                        MouseArea { id: spM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.shellState) root.shellState.togglePinShelfItem(sCard.modelData.id) }
                                    }

                                    // More actions expand toggle
                                    Rectangle {
                                        width: 24; height: 24; radius: 12
                                        color: sCard.expanded || moreM.containsMouse ? LivePalette.color.primaryContainer : "transparent"
                                        SymbolIcon {
                                            anchors.centerIn: parent; implicitWidth: 12; implicitHeight: 12
                                            iconName: "view-more-symbolic"
                                            tint: sCard.expanded || moreM.containsMouse ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                        }
                                        MouseArea {
                                            id: moreM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.expandedId = sCard.expanded ? "" : sCard.modelData.id
                                        }
                                    }

                                    // Remove (triggers 4s Undo)
                                    Rectangle {
                                        width: 24; height: 24; radius: 12
                                        color: sdM.containsMouse ? LivePalette.color.errorContainer : "transparent"
                                        SymbolIcon { anchors.centerIn: parent; implicitWidth: 12; implicitHeight: 12; iconName: "window-close-symbolic"; tint: sdM.containsMouse ? LivePalette.color.error : LivePalette.color.onSurfaceVariant }
                                        MouseArea { id: sdM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.shellState) root.shellState.removeShelfItem(sCard.modelData.id) }
                                    }
                                }
                            }
                        }

                        // Expanded secondary actions tray (shown ONLY when explicitly expanded!)
                        Flow {
                            visible: sCard.expanded && !sCard.editing
                            Layout.fillWidth: true
                            spacing: 4

                            Repeater {
                                model: [
                                    { id: "copy",   label: "Copy",   icon: "edit-copy-symbolic", show: true },
                                    { id: "look",   label: "Look",   icon: "zoom-in-symbolic", show: sCard.isImage && !sCard.isMissing },
                                    { id: "edit",   label: "Edit",   icon: "document-edit-symbolic", show: sCard.isText },
                                    { id: "open",   label: "Open",   icon: "document-open-symbolic", show: (sCard.isFile || sCard.isUrl) && !sCard.isMissing },
                                    { id: "folder", label: "Folder", icon: "folder-open-symbolic", show: sCard.isFile && !sCard.modelData.isDir && !sCard.isMissing },
                                    { id: "zip",    label: "ZIP",    icon: "package-x-generic-symbolic", show: sCard.isFile && !sCard.isMissing && !/\.zip$/i.test(String(sCard.modelData.path || "")) },
                                    { id: "note",   label: "→ Note", icon: "accessories-text-editor-symbolic", show: true },
                                    { id: "task",   label: "→ Task", icon: "view-list-symbolic", show: true }
                                ].filter(a => a.show)
                                delegate: Rectangle {
                                    id: actPill
                                    required property var modelData
                                    implicitHeight: 24
                                    implicitWidth: actPRow.implicitWidth + 12
                                    radius: actPM.pressed ? 6 : 12
                                    color: actPM.containsMouse ? LivePalette.color.primaryContainer : LivePalette.color.surface
                                    scale: actPM.pressed ? 0.92 : 1.0
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                                    Row {
                                        id: actPRow; anchors.centerIn: parent; spacing: 3
                                        SymbolIcon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            implicitWidth: 10; implicitHeight: 10
                                            iconName: actPill.modelData.icon
                                            tint: actPM.containsMouse ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: actPill.modelData.label
                                            font.pixelSize: 10; font.weight: Font.Medium
                                            color: actPM.containsMouse ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                        }
                                    }
                                    MouseArea {
                                        id: actPM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (!root.shellState) return;
                                            const k = actPill.modelData.id;
                                            const it = sCard.modelData;
                                            if (k === "copy") root.copyItem(it);
                                            else if (k === "look") root.openQuickLook(it);
                                            else if (k === "edit") root.startInlineEdit(it);
                                            else if (k === "open") Quickshell.execDetached(["xdg-open", String(it.path || it.value || "")]);
                                            else if (k === "folder" && it.path) Quickshell.execDetached(["xdg-open", root.parentDirOf(it.path)]);
                                            else if (k === "zip") root.shellState.zipShelfItems([it.id]);
                                            else if (k === "note") { root.shellState.sendShelfItemToDailyNote(it); root.flashItem(it.id, "Added to Today note"); }
                                            else if (k === "task") { root.shellState.sendShelfItemToTodo(it); root.flashItem(it.id, "Added to Tasks"); }
                                        }
                                    }
                                }
                            }
                        }

                        // Inline Text Editor (shown when editing a text card)
                        ColumnLayout {
                            visible: sCard.editing
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: Math.min(130, Math.max(58, inlineEditArea.contentHeight + 16))
                                radius: 12
                                color: LivePalette.color.surface
                                border.width: 1.5
                                border.color: LivePalette.color.primary

                                Flickable {
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    contentWidth: width
                                    contentHeight: inlineEditArea.contentHeight
                                    clip: true

                                    TextArea {
                                        id: inlineEditArea
                                        width: parent.width
                                        text: sCard.editing ? root.editingDraft : ""
                                        onTextChanged: if (sCard.editing && text !== root.editingDraft) root.editingDraft = text
                                        onVisibleChanged: if (visible && sCard.editing) Qt.callLater(() => { forceActiveFocus(); cursorPosition = text.length; })
                                        wrapMode: TextEdit.Wrap
                                        font.pixelSize: 12
                                        color: LivePalette.color.onSurface
                                        background: Item {}
                                        Keys.onEscapePressed: root.cancelInlineEdit()
                                        Keys.onReturnPressed: function(e) {
                                            if (e.modifiers & Qt.ControlModifier) {
                                                root.commitInlineEdit();
                                                e.accepted = true;
                                            } else {
                                                e.accepted = false;
                                            }
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Text {
                                    text: "Ctrl+Enter で保存 · Esc でキャンセル"
                                    font.pixelSize: 9
                                    color: LivePalette.color.onSurfaceVariant
                                }
                                Item { Layout.fillWidth: true }
                                SettingsActionButton {
                                    implicitHeight: 26; horizontalPadding: 10
                                    text: "Cancel"
                                    onClicked: root.cancelInlineEdit()
                                }
                                SettingsActionButton {
                                    implicitHeight: 26; horizontalPadding: 12
                                    primary: true; text: "Save"
                                    enabled: root.editingDraft.trim().length > 0
                                    onClicked: root.commitInlineEdit()
                                }
                            }
                        }
                    }
                }
            }

            // ---------- GRID VIEW (2 cols < 460px, 3 cols >= 460px) ----------
            GridView {
                id: shelfGridView
                anchors.fill: parent
                visible: root.isGridView
                clip: true
                bottomMargin: 44
                cellWidth: Math.floor(width / root.gridColumns)
                cellHeight: root.gridColumns >= 3 ? 118 : 132
                model: root.filteredItems
                ScrollBar.vertical: ScrollBar {}

                delegate: Item {
                    id: gSlot
                    required property var modelData
                    width: shelfGridView.cellWidth
                    height: shelfGridView.cellHeight

                    Rectangle {
                        id: gCard
                        readonly property bool isImage: gSlot.modelData.kind === "image"
                        readonly property bool isFile: gSlot.modelData.kind === "file" || gSlot.modelData.kind === "image"
                        readonly property bool isUrl: gSlot.modelData.kind === "url"
                        readonly property bool isText: gSlot.modelData.kind === "text"
                        readonly property bool isPinned: !!gSlot.modelData.pinned
                        readonly property bool isMissing: !!gSlot.modelData.missing
                        readonly property bool selected: root.isSelected(gSlot.modelData.id)
                        readonly property bool hasFb: root.feedbackId !== "" && root.feedbackId === gSlot.modelData.id
                        readonly property bool hovered: gHover.hovered

                        anchors.fill: parent
                        anchors.margins: 3
                        radius: hasFb || selected ? 20 : 16
                        color: hasFb || selected
                            ? LivePalette.color.primaryContainer
                            : (isMissing
                                ? Qt.alpha(LivePalette.color.errorContainer, 0.45)
                                : (isPinned ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer))
                        border.width: selected ? 1.5 : 0
                        border.color: selected ? LivePalette.color.primary : "transparent"
                        scale: gDragM.pressed ? 0.96 : 1.0
                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                        HoverHandler { id: gHover }

                        MouseArea {
                            id: gDragM
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.OpenHandCursor
                            property real sx: 0
                            property real sy: 0
                            property bool dragStarted: false
                            onPressed: function(e) {
                                if (e.button === Qt.RightButton) {
                                    root.toggleSelect(gSlot.modelData.id, false);
                                    return;
                                }
                                sx = e.x; sy = e.y; dragStarted = false;
                            }
                            onPositionChanged: function(e) {
                                if ((e.buttons & Qt.LeftButton) && !dragStarted && (Math.abs(e.x - sx) > 7 || Math.abs(e.y - sy) > 7)) {
                                    dragStarted = true;
                                    if (gCard.selected && root.selectedItems.length > 1) {
                                        root.beginDrag(root.selectedItems, offscreenFanSnapshot, function() { return gDragM.pressed; });
                                    } else {
                                        root.beginDrag([gSlot.modelData], gCard, function() { return gDragM.pressed; });
                                    }
                                }
                            }
                            onReleased: {
                                if (!multiDragProxy.Drag.active && root.shellState) root.shellState.shelfDraggingOut = false;
                            }
                            onCanceled: {
                                dragStarted = false;
                                if (root.shellState) root.shellState.shelfDraggingOut = false;
                            }
                            onClicked: function(e) {
                                if (e.button !== Qt.LeftButton || dragStarted) return;
                                if ((e.modifiers & Qt.ControlModifier) || (e.modifiers & Qt.ShiftModifier)) {
                                    root.toggleSelect(gSlot.modelData.id, !!(e.modifiers & Qt.ShiftModifier));
                                    return;
                                }
                                root.copyItem(gSlot.modelData);
                            }
                            onDoubleClicked: function(e) {
                                if (e.button !== Qt.LeftButton) return;
                                if (gCard.isImage && !gCard.isMissing) root.openQuickLook(gSlot.modelData);
                                else if (gCard.isText) {
                                    if (root.shellState) root.shellState.setShelfViewMode("list");
                                    root.startInlineEdit(gSlot.modelData);
                                } else if ((gCard.isFile || gCard.isUrl) && !gCard.isMissing) {
                                    Quickshell.execDetached(["xdg-open", String(gSlot.modelData.path || gSlot.modelData.value || "")]);
                                }
                            }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 5

                            // Upper visual preview area
                            ClippingRectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 12
                                color: gCard.isMissing ? LivePalette.color.errorContainer : LivePalette.color.surface

                                Image {
                                    visible: gCard.isImage && !gCard.isMissing && status === Image.Ready
                                    anchors.fill: parent
                                    source: gCard.isImage && !gCard.isMissing && gSlot.modelData.path ? root.pathToFileUrl(gSlot.modelData.path) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: false
                                    smooth: true
                                }

                                Column {
                                    visible: !gCard.isImage || gCard.isMissing
                                    anchors.centerIn: parent
                                    spacing: 3
                                    SymbolIcon {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        implicitWidth: 22; implicitHeight: 22
                                        iconName: root.iconFor(gSlot.modelData)
                                        tint: gCard.isMissing ? LivePalette.color.error : LivePalette.color.primary
                                    }
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: gCard.isMissing
                                            ? "リンク切れ"
                                            : (gSlot.modelData.sizeText || (gCard.isUrl ? (gSlot.modelData.subtitle || "URL") : (gSlot.modelData.subtitle || "")))
                                        font.pixelSize: 9; font.weight: Font.Medium
                                        color: gCard.isMissing ? LivePalette.color.error : LivePalette.color.onSurfaceVariant
                                    }
                                }

                                // Resolution pill on image hover
                                Rectangle {
                                    visible: gCard.isImage && !gCard.isMissing && !!gSlot.modelData.dimText && gCard.hovered
                                    anchors { left: parent.left; bottom: parent.bottom; margins: 4 }
                                    implicitHeight: 16; implicitWidth: gDimTxt.implicitWidth + 8; radius: 8
                                    color: Qt.alpha("#000000", 0.68)
                                    Text { id: gDimTxt; anchors.centerIn: parent; text: gSlot.modelData.dimText || ""; font.pixelSize: 8; font.weight: Font.DemiBold; color: "#ffffff" }
                                }
                            }

                            // Bottom caption
                            Text {
                                Layout.fillWidth: true
                                text: gCard.hasFb ? root.feedbackText : String(gSlot.modelData.title || gSlot.modelData.value || "")
                                textFormat: Text.PlainText
                                font.pixelSize: 10
                                font.weight: gCard.hasFb ? Font.DemiBold : Font.Medium
                                color: gCard.isMissing ? LivePalette.color.error : (gCard.hasFb ? LivePalette.color.primary : LivePalette.color.onSurface)
                                elide: Text.ElideRight
                            }
                        }

                        // Top-left selection check badge
                        Rectangle {
                            readonly property bool showCheck: gCard.selected || gCard.hovered || root.selectedIds.length > 0
                            anchors { left: parent.left; top: parent.top; margins: 9 }
                            width: 18; height: 18; radius: 9
                            color: gCard.selected ? LivePalette.color.primary : Qt.alpha(LivePalette.color.surface, 0.86)
                            border.width: gCard.selected ? 0 : 1
                            border.color: Qt.alpha(LivePalette.color.onSurfaceVariant, 0.5)
                            opacity: showCheck ? 1.0 : 0.0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: 110 } }
                            SymbolIcon { visible: gCard.selected; anchors.centerIn: parent; implicitWidth: 10; implicitHeight: 10; iconName: "object-select-symbolic"; tint: LivePalette.color.onPrimary }
                            MouseArea { anchors.fill: parent; anchors.margins: -3; cursorShape: Qt.PointingHandCursor; onClicked: function(e) { root.toggleSelect(gSlot.modelData.id, !!(e.modifiers & Qt.ShiftModifier)); } }
                        }

                        // Top-right hover actions pill (Pin / Look-or-Open / Delete)
                        Rectangle {
                            anchors { right: parent.right; top: parent.top; margins: 8 }
                            implicitHeight: 22; implicitWidth: gActRow.implicitWidth + 6; radius: 11
                            color: Qt.alpha(LivePalette.color.surfaceContainerHigh, 0.92)
                            opacity: gCard.hovered ? 1.0 : 0.0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: 110 } }

                            Row {
                                id: gActRow; anchors.centerIn: parent; spacing: 1
                                Rectangle {
                                    visible: (gCard.isImage && !gCard.isMissing) || gCard.isText || ((gCard.isFile || gCard.isUrl) && !gCard.isMissing)
                                    width: 20; height: 20; radius: 10
                                    color: gLookM.containsMouse ? LivePalette.color.primaryContainer : "transparent"
                                    SymbolIcon {
                                        anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11
                                        iconName: gCard.isImage ? "zoom-in-symbolic" : (gCard.isText ? "document-edit-symbolic" : "document-open-symbolic")
                                        tint: gLookM.containsMouse ? LivePalette.color.primary : LivePalette.color.onSurface
                                    }
                                    MouseArea {
                                        id: gLookM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (gCard.isImage) root.openQuickLook(gSlot.modelData);
                                            else if (gCard.isText) {
                                                if (root.shellState) root.shellState.setShelfViewMode("list");
                                                root.startInlineEdit(gSlot.modelData);
                                            } else Quickshell.execDetached(["xdg-open", String(gSlot.modelData.path || gSlot.modelData.value || "")]);
                                        }
                                    }
                                }
                                Rectangle {
                                    width: 20; height: 20; radius: 10
                                    color: gPinM.containsMouse ? LivePalette.color.primaryContainer : "transparent"
                                    SymbolIcon { anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11; iconName: "view-pin-symbolic"; rotation: gCard.isPinned ? 0 : 40; tint: gCard.isPinned ? LivePalette.color.primary : LivePalette.color.onSurface }
                                    MouseArea { id: gPinM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.shellState) root.shellState.togglePinShelfItem(gSlot.modelData.id) }
                                }
                                Rectangle {
                                    width: 20; height: 20; radius: 10
                                    color: gDelM.containsMouse ? LivePalette.color.errorContainer : "transparent"
                                    SymbolIcon { anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11; iconName: "window-close-symbolic"; tint: gDelM.containsMouse ? LivePalette.color.error : LivePalette.color.onSurface }
                                    MouseArea { id: gDelM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.shellState) root.shellState.removeShelfItem(gSlot.modelData.id) }
                                }
                            }
                        }

                        // Subtle resting pin dot when not hovered
                        Rectangle {
                            visible: gCard.isPinned && !gCard.hovered
                            anchors { right: parent.right; top: parent.top; margins: 10 }
                            width: 6; height: 6; radius: 3
                            color: LivePalette.color.primary
                        }
                    }
                }
            }

            // Empty filtered state
            Label {
                anchors.centerIn: parent
                visible: root.filteredItems.length === 0 && root.rawItems.length > 0
                text: root.searchQuery ? "検索に一致する項目がありません" : "条件に一致する項目がありません"
                font.pixelSize: 12
                color: LivePalette.color.onSurfaceVariant
            }
        }
    }

    // ================= 4-SECOND UNDO SNACKBAR & STATUS TOAST =================
    Rectangle {
        id: undoSnackbar
        readonly property bool isUndo: !!(root.shellState && root.shellState.shelfUndoVisible)
        readonly property bool shown: isUndo || root.statusBannerVisible
        z: 30
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            bottomMargin: shown ? 4 : -14
        }
        implicitHeight: 40
        radius: 16
        clip: true
        color: isUndo ? LivePalette.color.surfaceContainerHigh : LivePalette.color.primaryContainer
        opacity: shown ? 1.0 : 0.0
        scale: shown ? 1.0 : 0.94
        visible: opacity > 0.01
        Behavior on anchors.bottomMargin { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

        property real undoProgress: 1.0
        Connections {
            target: root.shellState || null
            function onShelfUndoNonceChanged() {
                undoProgressAnim.stop();
                undoSnackbar.undoProgress = 1.0;
                if (root.shellState && root.shellState.shelfUndoVisible) undoProgressAnim.start();
            }
        }
        NumberAnimation {
            id: undoProgressAnim
            target: undoSnackbar
            property: "undoProgress"
            from: 1.0; to: 0.0
            duration: 4000
            easing.type: Easing.Linear
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 8
            spacing: 8

            SymbolIcon {
                implicitWidth: 14; implicitHeight: 14
                iconName: undoSnackbar.isUndo ? "edit-undo-symbolic" : "object-select-symbolic"
                tint: LivePalette.color.primary
            }
            Text {
                Layout.fillWidth: true
                text: undoSnackbar.isUndo ? (root.shellState?.shelfUndoLabel ?? "") : root.statusBannerText
                textFormat: Text.PlainText
                font.pixelSize: 11
                font.weight: Font.Medium
                color: undoSnackbar.isUndo ? LivePalette.color.onSurface : LivePalette.color.primary
                elide: Text.ElideRight
            }
            Rectangle {
                visible: undoSnackbar.isUndo
                implicitWidth: undoBtnTxt.implicitWidth + 18
                implicitHeight: 26
                radius: 13
                color: LivePalette.color.primary
                scale: undoBtnM.pressed ? 0.92 : 1.0
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                Text {
                    id: undoBtnTxt
                    anchors.centerIn: parent
                    text: "Undo"
                    font.pixelSize: 11; font.weight: Font.Bold
                    color: LivePalette.color.onPrimary
                }
                MouseArea {
                    id: undoBtnM
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (root.shellState) root.shellState.undoShelfRemove()
                }
            }
        }

        // 4s countdown accent bar along bottom of Undo snackbar
        Rectangle {
            visible: undoSnackbar.isUndo
            anchors { left: parent.left; bottom: parent.bottom }
            height: 2.5
            width: parent.width * undoSnackbar.undoProgress
            color: LivePalette.color.primary
        }
    }

    // ================= MACOS QUICK LOOK IMAGE LIGHTBOX =================
    PanelWindow {
        id: quickLookWin
        screen: root.hostScreen
        visible: root.quickLookOpen && !!root.hostScreen
        anchors { left: true; right: true; top: true; bottom: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.quickLookOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        Item {
            id: qlFocusRoot
            anchors.fill: parent
            focus: root.quickLookOpen
            Keys.onEscapePressed: root.quickLookItem = null
            Keys.onSpacePressed: root.quickLookItem = null
            Keys.onLeftPressed: root.stepQuickLook(-1)
            Keys.onRightPressed: root.stepQuickLook(1)

            // Dark blurred-feel scrim backdrop
            Rectangle {
                anchors.fill: parent
                color: Qt.alpha("#000000", 0.72)
                opacity: root.quickLookOpen ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: 160 } }
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.quickLookItem = null
                }
            }

            // Centered Quick Look card
            Rectangle {
                id: qlCard
                anchors.centerIn: parent
                width: Math.min(parent.width - 96, 1080)
                height: Math.min(parent.height - 96, 780)
                radius: 26
                color: LivePalette.color.surface
                scale: root.quickLookOpen ? 1.0 : 0.92
                opacity: root.quickLookOpen ? 1.0 : 0.0
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }

                MouseArea { anchors.fill: parent } // absorb clicks inside lightbox

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 12

                    // Quick Look top header
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                Layout.fillWidth: true
                                text: root.quickLookItem ? String(root.quickLookItem.title || "") : ""
                                textFormat: Text.PlainText
                                font.pixelSize: 15; font.weight: Font.DemiBold
                                color: LivePalette.color.onSurface
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                text: root.quickLookItem
                                    ? ([root.quickLookItem.dimText, root.quickLookItem.sizeText, root.quickLookItem.path].filter(Boolean).join(" · "))
                                    : ""
                                textFormat: Text.PlainText
                                font.pixelSize: 11
                                color: LivePalette.color.onSurfaceVariant
                                elide: Text.ElideMiddle
                            }
                        }

                        SettingsActionButton {
                            implicitHeight: 32; horizontalPadding: 12
                            iconName: "edit-copy-symbolic"
                            primary: true
                            text: "Copy Image"
                            onClicked: {
                                if (root.quickLookItem) root.copyItem(root.quickLookItem);
                            }
                        }
                        SettingsActionButton {
                            implicitHeight: 32; horizontalPadding: 12
                            iconName: "document-open-symbolic"
                            text: "Open"
                            onClicked: {
                                if (root.quickLookItem && root.quickLookItem.path) {
                                    Quickshell.execDetached(["xdg-open", root.quickLookItem.path]);
                                }
                            }
                        }
                        SettingsActionButton {
                            implicitHeight: 32; horizontalPadding: 12
                            iconName: "folder-open-symbolic"
                            text: "Folder"
                            onClicked: {
                                if (root.quickLookItem && root.quickLookItem.path) {
                                    Quickshell.execDetached(["xdg-open", root.parentDirOf(root.quickLookItem.path)]);
                                }
                            }
                        }
                        HeaderIconButton {
                            iconName: "window-close-symbolic"
                            label: "Close Quick Look"
                            onClicked: root.quickLookItem = null
                        }
                    }

                    // Full-resolution GPU-rounded image canvas
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        ClippingRectangle {
                            anchors.fill: parent
                            radius: 18
                            color: LivePalette.color.surfaceContainer

                            Image {
                                anchors.fill: parent
                                anchors.margins: 10
                                source: root.quickLookItem && root.quickLookItem.path ? root.pathToFileUrl(root.quickLookItem.path) : ""
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                cache: false
                                smooth: true
                            }
                        }

                        // Previous / Next image navigation pills (when >= 2 images in shelf)
                        Rectangle {
                            visible: root.imageItems.length > 1
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter; leftMargin: 12 }
                            width: 38; height: 38; radius: 19
                            color: Qt.alpha(LivePalette.color.surfaceContainerHigh, qlPrevM.containsMouse ? 0.98 : 0.78)
                            scale: qlPrevM.pressed ? 0.90 : 1.0
                            Behavior on scale { NumberAnimation { duration: 120 } }
                            Text { anchors.centerIn: parent; text: "‹"; font.pixelSize: 22; color: LivePalette.color.onSurface }
                            MouseArea { id: qlPrevM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.stepQuickLook(-1) }
                        }
                        Rectangle {
                            visible: root.imageItems.length > 1
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: 12 }
                            width: 38; height: 38; radius: 19
                            color: Qt.alpha(LivePalette.color.surfaceContainerHigh, qlNextM.containsMouse ? 0.98 : 0.78)
                            scale: qlNextM.pressed ? 0.90 : 1.0
                            Behavior on scale { NumberAnimation { duration: 120 } }
                            Text { anchors.centerIn: parent; text: "›"; font.pixelSize: 22; color: LivePalette.color.onSurface }
                            MouseArea { id: qlNextM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.stepQuickLook(1) }
                        }
                    }
                }
            }
        }
    }
}
