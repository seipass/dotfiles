import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

// Authentic Windows 11 Clipboard History Flyout (Win + V)
PanelWindow {
    id: root
    property var shellState
    property bool opened: false
    property bool closing: false
    property real cursorX: 120
    property real cursorY: 120
    property int selectedIndex: 0

    readonly property real cardWidth: 360
    readonly property real cardHeight: 444
    readonly property var rawHistory: root.shellState ? (root.shellState.clipboardHistory || []) : []
    readonly property var filteredHistory: {
        const q = searchInput.text.trim().toLowerCase();
        if (!q) return rawHistory;
        return rawHistory.filter(item => {
            if (item.type === "image") {
                const meta = ("image " + (item.mime || "") + " " + (item.width || "") + "x" + (item.height || "")).toLowerCase();
                return meta.includes(q);
            }
            return (item.text || "").toLowerCase().includes(q);
        });
    }

    function formatSize(bytes) {
        const b = Number(bytes) || 0;
        if (b >= 1048576) return (b / 1048576).toFixed(1) + " MB";
        if (b >= 1024) return Math.round(b / 1024) + " KB";
        return b + " B";
    }
    function formatMime(mime) {
        const parts = String(mime || "image/png").split("/");
        return (parts.length > 1 ? parts[1] : parts[0]).toUpperCase();
    }

    onFilteredHistoryChanged: {
        if (selectedIndex >= filteredHistory.length) selectedIndex = Math.max(0, filteredHistory.length - 1);
    }

    function togglePopup() {
        if (opened) { closePopup(); return; }
        if (!cursorProcess.running) cursorProcess.running = true;
    }

    function openAt(targetScreen, localX, localY) {
        if (targetScreen) root.screen = targetScreen;
        const sw = (root.screen ? root.screen.width : 1920);
        const sh = (root.screen ? root.screen.height : 1080);
        cursorX = Math.max(12, Math.min(sw - cardWidth - 12, localX + 12));
        cursorY = Math.max(12, Math.min(sh - cardHeight - Theme.shape.taskbarHeight - 12, localY + 12));
        searchInput.text = "";
        selectedIndex = 0;
        closeTimer.stop();
        closing = false;
        opened = true;
        Qt.callLater(() => searchInput.forceActiveFocus());
    }

    function closePopup() {
        if (!opened) return;
        opened = false;
        closing = true;
        closeTimer.restart();
    }

    function selectCurrent() {
        if (selectedIndex >= 0 && selectedIndex < filteredHistory.length) {
            const item = filteredHistory[selectedIndex];
            if (item && root.shellState) root.shellState.copyClipboardEntry(item);
            closePopup();
        }
    }

    IpcHandler {
        target: "clipboard"
        function toggle(): void { root.togglePopup(); }
        function open(): void { if (!root.opened) root.togglePopup(); }
        function close(): void { root.closePopup(); }
    }

    Process {
        id: cursorProcess
        command: ["python3", "-c",
            "import json,subprocess\n"
            + "def get(*a): return json.loads(subprocess.check_output(a, timeout=2))\n"
            + "p=get('hyprctl','cursorpos','-j'); ms=get('hyprctl','monitors','-j')\n"
            + "for m in ms:\n"
            + " w,h=m['width'],m['height']\n"
            + " if m.get('transform',0)%2: w,h=h,w\n"
            + " w/=m['scale']; h/=m['scale']\n"
            + " if m['x']<=p['x']<m['x']+w and m['y']<=p['y']<m['y']+h:\n"
            + "  print(f\"{m['name']}|{round(p['x']-m['x'])}|{round(p['y']-m['y'])}\"); break\n"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.trim().split("|");
                let match = Quickshell.screens.length ? Quickshell.screens[0] : null;
                let lx = 780, ly = 320;
                if (parts.length === 3) {
                    const found = Quickshell.screens.find(s => s.name === parts[0]);
                    if (found) match = found;
                    lx = Number(parts[1]) || 780;
                    ly = Number(parts[2]) || 320;
                }
                root.openAt(match, lx, ly);
            }
        }
        onExited: code => {
            if (code !== 0 && !root.opened) root.openAt(Quickshell.screens[0] || null, 780, 320);
        }
    }

    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    visible: opened || closing
    focusable: opened
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "win11-acrylic"
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    mask: root.opened ? null : emptyRegion
    Region { id: emptyRegion; width: 0; height: 0 }
    anchors { left: true; right: true; top: true; bottom: true }

    Timer { id: closeTimer; interval: Theme.motion.fast + 20; onTriggered: root.closing = false }

    MouseArea {
        anchors.fill: parent
        enabled: root.opened
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: root.closePopup()
    }

    // Windows 11 Win+V Acrylic Flyout
    Rectangle {
        id: card
        x: root.cursorX
        y: root.cursorY
        width: root.cardWidth
        height: root.cardHeight
        radius: Theme.shape.flyoutRadius
        color: Theme.color.surfaceContainer
        border.width: 1
        border.color: Theme.color.outline
        clip: true
        opacity: root.opened ? 1.0 : 0.0
        scale: root.opened ? 1.0 : 0.96
        transformOrigin: Item.TopLeft

        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Theme.motion.standard; easing.type: Easing.OutExpo } }

        MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // Top Win11 Emoji/Clipboard Tab Header Strip
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                color: Theme.color.surfaceFooter

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 6
                    spacing: 4

                    // Active Clipboard Tab Icon
                    Item {
                        width: 34; height: 34
                        Rectangle {
                            anchors.fill: parent; radius: Theme.shape.controlRadius
                            color: Theme.color.surfaceHover
                        }
                        FluentIcon { anchors.centerIn: parent; implicitWidth: 16; implicitHeight: 16; name: "clipboard"; tint: Theme.color.primary }
                        Rectangle {
                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                            width: 16; height: 2.5; radius: 1.25; color: Theme.color.primary
                        }
                    }

                    // Emoji Picker Shortcut Tab
                    Rectangle {
                        width: 34; height: 34; radius: Theme.shape.controlRadius
                        color: emojiTabMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                        FluentIcon { anchors.centerIn: parent; implicitWidth: 16; implicitHeight: 16; name: "emoji"; tint: Theme.color.onSurfaceVariant }
                        MouseArea {
                            id: emojiTabMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.closePopup();
                                Quickshell.execDetached(["qs", "ipc", "--config", "main", "call", "launcher", "emoji"]);
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        width: 30; height: 30; radius: Theme.shape.controlRadius
                        color: clipCloseMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                        FluentIcon { anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11; name: "close"; tint: Theme.color.onSurfaceVariant }
                        MouseArea {
                            id: clipCloseMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.closePopup()
                        }
                    }
                }

                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 1; color: Theme.color.outlineVariant
                }
            }

            // Content Body
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.margins: 12
                spacing: 10

                // Section Header ("クリップボード" + "すべてクリア")
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "クリップボード"
                        font.family: Theme.font.ui; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.color.onSurface
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        visible: root.rawHistory.length > 0
                        implicitWidth: clrAllTxt.implicitWidth + 16
                        implicitHeight: 26
                        radius: Theme.shape.controlRadius
                        color: clrAllMouse.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                        border.width: 1; border.color: Theme.color.outlineVariant
                        Text { id: clrAllTxt; anchors.centerIn: parent; text: "すべてクリア"; font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface }
                        MouseArea {
                            id: clrAllMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.shellState) root.shellState.clearClipboard()
                        }
                    }
                }

                // WinUI 3 Search Input
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: Theme.shape.controlRadius
                    color: "#1b1b1b"
                    border.width: 1; border.color: Theme.color.outlineVariant
                    clip: true

                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: searchInput.activeFocus ? 2 : 1
                        color: searchInput.activeFocus ? Theme.color.primary : Theme.color.outline
                    }

                    FluentIcon {
                        anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                        implicitWidth: 13; implicitHeight: 13; name: "search"; tint: Theme.color.onSurfaceVariant
                    }

                    TextInput {
                        id: searchInput
                        anchors.fill: parent
                        anchors.leftMargin: 32; anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.color.onSurface
                        selectionColor: Theme.color.primaryContainer
                        selectedTextColor: Theme.color.onSurface
                        font.family: Theme.font.ui; font.pixelSize: 12; clip: true
                        onAccepted: root.selectCurrent()
                        Keys.onPressed: function(event) {
                            if (event.key === Qt.Key_Escape) { root.closePopup(); event.accepted = true; }
                            else if (event.key === Qt.Key_Down && root.filteredHistory.length > 0) {
                                root.selectedIndex = Math.min(root.filteredHistory.length - 1, root.selectedIndex + 1);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Up && root.filteredHistory.length > 0) {
                                root.selectedIndex = Math.max(0, root.selectedIndex - 1);
                                event.accepted = true;
                            }
                        }
                    }
                    Text {
                        anchors { left: parent.left; leftMargin: 32; verticalCenter: parent.verticalCenter }
                        visible: searchInput.text.length === 0
                        text: "クリップボードを検索"
                        font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurfaceMuted
                    }
                }

                // Clipboard Cards List
                ListView {
                    id: clipList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 6
                    model: root.filteredHistory
                    currentIndex: root.selectedIndex
                    onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)

                    delegate: Rectangle {
                        id: clipCard
                        required property var modelData
                        required property int index
                        readonly property bool isImage: modelData.type === "image"
                        readonly property bool selected: root.selectedIndex === index
                        width: clipList.width
                        implicitHeight: isImage ? 92 : Math.max(54, clipText.implicitHeight + 22)
                        radius: Theme.shape.controlRadius
                        color: selected ? "#2e353b" : (rowMouse.containsMouse ? "#353535" : Theme.color.surfaceContainerHigh)
                        border.width: 1
                        border.color: selected ? "#6660cdff" : Theme.color.outlineVariant

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.selectedIndex = clipCard.index
                            onClicked: {
                                const item = clipCard.modelData;
                                const st = root.shellState;
                                root.closePopup();
                                if (st) st.copyClipboardEntry(item);
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 8

                            // Text entry
                            Text {
                                id: clipText
                                visible: !clipCard.isImage
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                text: (clipCard.modelData.text || "").replace(/\s+/g, " ")
                                textFormat: Text.PlainText
                                font.family: Theme.font.ui; font.pixelSize: 12
                                color: Theme.color.onSurface
                                wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                            }

                            // Image entry
                            RowLayout {
                                visible: clipCard.isImage
                                Layout.fillWidth: true
                                spacing: 10
                                Rectangle {
                                    Layout.preferredWidth: 104; Layout.preferredHeight: 72
                                    radius: Theme.shape.controlRadius; color: "#191919"; clip: true
                                    Image {
                                        anchors.fill: parent
                                        source: clipCard.isImage && clipCard.modelData.path ? ("file://" + clipCard.modelData.path) : ""
                                        fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false; smooth: true
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 3
                                    Text {
                                        text: root.formatMime(clipCard.modelData.mime) + " 画像"
                                        font.family: Theme.font.ui; font.pixelSize: 12; font.weight: Font.Medium; color: Theme.color.onSurface
                                    }
                                    Text {
                                        text: (clipCard.modelData.width > 0 ? (clipCard.modelData.width + "×" + clipCard.modelData.height + " · ") : "") + root.formatSize(clipCard.modelData.size)
                                        font.family: Theme.font.ui; font.pixelSize: 11; color: Theme.color.onSurfaceMuted
                                    }
                                }
                            }

                            // Pin & Delete Action Buttons (Authentic Win11 Clipboard Card top-right actions)
                            Column {
                                Layout.alignment: Qt.AlignTop
                                spacing: 2

                                Rectangle {
                                    width: 24; height: 24; radius: Theme.shape.controlRadius
                                    color: pinBtnM.containsMouse ? Theme.color.surfaceHover : "transparent"
                                    FluentIcon {
                                        anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13
                                        name: "pin"
                                        tint: clipCard.modelData.pinned ? Theme.color.primary : Theme.color.onSurfaceMuted
                                    }
                                    MouseArea {
                                        id: pinBtnM
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: if (root.shellState) root.shellState.togglePinClipboardEntry(clipCard.modelData)
                                    }
                                }

                                Rectangle {
                                    width: 24; height: 24; radius: Theme.shape.controlRadius
                                    color: delBtnM.containsMouse ? Theme.color.surfaceHover : "transparent"
                                    FluentIcon {
                                        anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13
                                        name: "delete"
                                        tint: delBtnM.containsMouse ? Theme.color.error : Theme.color.onSurfaceMuted
                                    }
                                    MouseArea {
                                        id: delBtnM
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: if (root.shellState) root.shellState.removeClipboardEntry(clipCard.modelData)
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: clipList.count === 0
                        text: root.rawHistory.length === 0 ? "コピーした項目がここに表示されます" : "一致する履歴がありません"
                        font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurfaceMuted
                    }
                }
            }
        }
    }
}
