import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

// Authentic Windows 11 (23H2/24H2) Win + V Clipboard / Emoji / Kaomoji / Symbols Flyout
PanelWindow {
    id: root
    property var shellState
    property bool opened: false
    property bool closing: false
    property real cursorX: 780
    property real cursorY: 320
    property int selectedIndex: 0
    property string activeTab: "clipboard" // "emoji" | "kaomoji" | "symbols" | "clipboard"
    property int menuOpenIndex: -1

    readonly property real cardWidth: 360
    readonly property real cardHeight: 438
    readonly property var rawHistory: root.shellState ? (root.shellState.clipboardHistory || []) : []

    readonly property var quickEmojis: [
        "😀","😂","🤣","😊","😍","🥰","😎","🤔","😅","😭",
        "🙏","👍","👎","👏","🔥","✨","🎉","❤️","💯","⭐",
        "🚀","💻","📱","⚡","✅","❌","⚠️","📌","📁","🔍",
        "🎵","🎮","☕","🍕","🌙","☀️","🌧️","🌸","🐱","🐶",
        "👀","🙌","💪","🤝","🫡","🤯","🥳","😴","🫠","🫶"
    ]

    readonly property var quickKaomoji: [
        "(・∀・)","(´・ω・`)","ヽ(^o^)丿","(*^^*)","(>_<)",
        "(T_T)","m(_ _)m","(^_-)-☆","(；一_一)","Σ(ﾟДﾟ)",
        "( ´ ▽ ` )ﾉ","( ˘ω˘ )","(´∀｀*)","(・_・;)","(ﾟ∀ﾟ)",
        "(╯°□°）╯︵ ┻━┻","¯\\_(ツ)_/¯","(ノд・。)","(*'▽')","(｀・ω・´)"
    ]

    readonly property var quickSymbols: [
        "→","←","↑","↓","↔","⇒","⇐","★","☆","♪",
        "✓","✕","×","÷","±","∞","≠","≈","≤","≥",
        "℃","°","¥","€","£","¢","§","¶","※","〒",
        "「","」","『","』","【","】","〈","〉","…","・",
        "●","○","■","□","▲","△","▼","▽","◆","◇",
        "©","®","™","①","②","③","④","⑤","⑥","⑦"
    ]

    function formatSize(bytes) {
        const b = Number(bytes) || 0;
        if (b >= 1048576) return (b / 1048576).toFixed(1) + " MB";
        if (b >= 1024) return Math.round(b / 1024) + " KB";
        return b + " B";
    }

    function togglePopup() {
        if (opened) { closePopup(); return; }
        if (!cursorProcess.running) cursorProcess.running = true;
    }

    function openAt(targetScreen, localX, localY) {
        if (targetScreen && root.screen !== targetScreen) root.screen = targetScreen;
        const sw = (root.screen ? root.screen.width : 1920);
        const sh = (root.screen ? root.screen.height : 1080);
        cursorX = Math.max(12, Math.min(sw - cardWidth - 12, Math.round(localX + 12)));
        cursorY = Math.max(12, Math.min(sh - cardHeight - Theme.shape.taskbarHeight - 12, Math.round(localY + 12)));
        selectedIndex = 0;
        menuOpenIndex = -1;
        closing = false;
        opened = true;
        motion.open();
        Qt.callLater(() => card.forceActiveFocus());
    }

    function closePopup() {
        if (!opened && !motion.windowVisible) return;
        menuOpenIndex = -1;
        opened = false;
        closing = true;
        motion.close();
    }

    function copyTextAndClose(str) {
        if (str && root.shellState) root.shellState.copyToClipboard(str);
        closePopup();
    }

    function selectCurrent() {
        if (activeTab === "clipboard" && selectedIndex >= 0 && selectedIndex < rawHistory.length) {
            const item = rawHistory[selectedIndex];
            if (item && root.shellState) root.shellState.copyClipboardEntry(item);
            closePopup();
        }
    }

    IpcHandler {
        target: "clipboard"
        function toggle(): void { root.activeTab = "clipboard"; root.togglePopup(); }
        function open(): void { root.activeTab = "clipboard"; if (!root.opened) root.togglePopup(); }
        function openEmoji(): void {
            if (root.opened && root.activeTab === "emoji") {
                root.closePopup();
            } else {
                root.activeTab = "emoji";
                if (!root.opened) root.togglePopup();
            }
        }
        function close(): void { root.closePopup(); }
    }

    // Ultra-fast single hyprctl cursorpos lookup (~3ms instead of spawning Python!)
    Process {
        id: cursorProcess
        command: ["hyprctl", "cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = this.text.trim().match(/^(-?\d+)\s*,\s*(-?\d+)/);
                let match = Quickshell.screens.length ? Quickshell.screens[0] : null;
                let lx = 780, ly = 320;
                if (m) {
                    const gx = parseInt(m[1], 10);
                    const gy = parseInt(m[2], 10);
                    for (let i = 0; i < Quickshell.screens.length; ++i) {
                        const s = Quickshell.screens[i];
                        const hm = Hyprland.monitorFor(s);
                        if (hm) {
                            const mx = hm.x || 0;
                            const my = hm.y || 0;
                            const mw = s.width || 1920;
                            const mh = s.height || 1080;
                            if (gx >= mx && gx < mx + mw && gy >= my && gy < my + mh) {
                                match = s;
                                lx = gx - mx;
                                ly = gy - my;
                                break;
                            }
                        }
                    }
                }
                root.openAt(match, lx, ly);
            }
        }
        onExited: code => {
            if (code !== 0 && !root.opened) root.openAt(Quickshell.screens[0] || null, 780, 320);
        }
    }

    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    visible: motion.windowVisible
    focusable: opened
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "win11-acrylic"
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    anchors { left: true; right: true; top: true; bottom: true }
    margins.bottom: Theme.shape.taskbarHeight

    Win11Motion {
        id: motion
        enterDuration: 195
        exitDuration: 120
        onEntered: card.forceActiveFocus()
        onExited: root.closing = false
    }

    // Stationary full-monitor root item: eliminates Wayland set_margin drag feedback loop!
    Item {
        id: popupRoot
        anchors.fill: parent

        MouseArea {
            anchors.fill: parent
            enabled: root.opened
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.closePopup()
        }

    // Exact Windows 11 Win+V Acrylic Flyout (WinUI 3 downward vertical unfurl, glitch-free 144Hz dragging!)
    Rectangle {
        id: card
        x: Math.max(8, Math.min(popupRoot.width - root.cardWidth - 8, root.cursorX))
        y: Math.max(8, Math.min(popupRoot.height - root.cardHeight - 8, root.cursorY))
        width: root.cardWidth
        height: Math.max(24, root.cardHeight * (0.28 + 0.72 * motion.progress))
        radius: Theme.shape.flyoutRadius
        color: Theme.color.surfaceContainer
        border.width: 1
        border.color: Theme.color.outline
        clip: true
        focus: root.opened

        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                if (root.menuOpenIndex >= 0) root.menuOpenIndex = -1;
                else root.closePopup();
                event.accepted = true;
            } else if (root.activeTab === "clipboard") {
                if (event.key === Qt.Key_Down && root.rawHistory.length > 0) {
                    root.selectedIndex = Math.min(root.rawHistory.length - 1, root.selectedIndex + 1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Up && root.rawHistory.length > 0) {
                    root.selectedIndex = Math.max(0, root.selectedIndex - 1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    root.selectCurrent();
                    event.accepted = true;
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.menuOpenIndex = -1
        }

        ColumnLayout {
            x: 0; y: 0
            width: root.cardWidth
            height: root.cardHeight
            spacing: 0
            transform: Translate { y: -(1.0 - motion.progress) * 14 }

            // Top Windows 11 Drag Grip Bar + Close Button
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 28
                Layout.maximumHeight: 28

                // Signature centered drag pill
                Rectangle {
                    anchors.centerIn: parent
                    width: 34; height: 3; radius: 1.5
                    color: dragBarM.pressed ? "#a0ffffff" : "#55ffffff"
                }

                MouseArea {
                    id: dragBarM
                    anchors.fill: parent
                    anchors.rightMargin: 32
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    preventStealing: true
                    property real startRootX: 0
                    property real startRootY: 0
                    property real startCardX: 0
                    property real startCardY: 0
                    onPressed: mouse => {
                        const pt = dragBarM.mapToItem(popupRoot, mouse.x, mouse.y);
                        startRootX = pt.x;
                        startRootY = pt.y;
                        startCardX = root.cursorX;
                        startCardY = root.cursorY;
                    }
                    onPositionChanged: mouse => {
                        if (!pressed) return;
                        const pt = dragBarM.mapToItem(popupRoot, mouse.x, mouse.y);
                        root.cursorX = Math.max(8, Math.min(popupRoot.width - root.cardWidth - 8, startCardX + (pt.x - startRootX)));
                        root.cursorY = Math.max(8, Math.min(popupRoot.height - root.cardHeight - 8, startCardY + (pt.y - startRootY)));
                    }
                }

                Rectangle {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: 4 }
                    width: 24; height: 24; radius: 4
                    color: closeM.containsMouse ? Theme.color.surfaceHover : "transparent"
                    FluentIcon { anchors.centerIn: parent; implicitWidth: 10; implicitHeight: 10; name: "close"; tint: Theme.color.onSurfaceVariant }
                    MouseArea {
                        id: closeM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: root.closePopup()
                    }
                }
            }

            // Authentic Windows 11 Picker Navigation Strip (Emoji / Kaomoji / Symbols / Clipboard)
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: 42
                Layout.minimumHeight: 42
                Layout.maximumHeight: 42
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                spacing: 4

                Repeater {
                    model: [
                        { id: "emoji", label: "絵文字", icon: "emoji", glyph: "" },
                        { id: "kaomoji", label: "顔文字", icon: "", glyph: ";)" },
                        { id: "symbols", label: "記号", icon: "", glyph: "Ω" },
                        { id: "clipboard", label: "クリップボード", icon: "clipboard", glyph: "" }
                    ]
                    delegate: Item {
                        id: tabBtn
                        required property var modelData
                        readonly property bool active: root.activeTab === modelData.id
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 2
                            anchors.bottomMargin: 4
                            radius: 4
                            color: tabM.containsMouse ? Theme.color.surfaceHover : "transparent"
                        }

                        FluentIcon {
                            visible: tabBtn.modelData.icon !== ""
                            anchors.centerIn: parent
                            implicitWidth: 17; implicitHeight: 17
                            name: tabBtn.modelData.icon
                            tint: tabBtn.active ? Theme.color.onSurface : Theme.color.onSurfaceVariant
                        }

                        Text {
                            visible: tabBtn.modelData.glyph !== ""
                            anchors.centerIn: parent
                            text: tabBtn.modelData.glyph
                            font.family: Theme.font.ui
                            font.pixelSize: 13
                            font.weight: tabBtn.active ? Font.DemiBold : Font.Normal
                            color: tabBtn.active ? Theme.color.onSurface : Theme.color.onSurfaceVariant
                        }

                        // Signature Win11 16x3 blue bottom accent indicator on active tab
                        Rectangle {
                            visible: tabBtn.active
                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 1 }
                            width: 18; height: 3; radius: 1.5
                            color: Theme.color.primary
                        }

                        MouseArea {
                            id: tabM
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.activeTab = tabBtn.modelData.id;
                                root.menuOpenIndex = -1;
                            }
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.color.outlineVariant }

            // TAB 1: CLIPBOARD HISTORY (Authentic Win11 layout — no search bar, clean #2c2c2c cards)
            ColumnLayout {
                visible: root.activeTab === "clipboard"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: 14
                Layout.rightMargin: 14
                Layout.topMargin: 12
                Layout.bottomMargin: 12
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    Layout.preferredHeight: 28
                    Layout.maximumHeight: 28

                    Text {
                        text: "クリップボード"
                        font.family: Theme.font.ui
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: Theme.color.onSurface
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        visible: root.rawHistory.length > 0
                        implicitWidth: clrAllTxt.implicitWidth + 16
                        implicitHeight: 26
                        radius: 4
                        color: clrAllMouse.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                        border.width: 1
                        border.color: "#1effffff"
                        Text {
                            id: clrAllTxt
                            anchors.centerIn: parent
                            text: "すべてクリア"
                            font.family: Theme.font.ui
                            font.pixelSize: 12
                            color: Theme.color.onSurface
                        }
                        MouseArea {
                            id: clrAllMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.shellState) root.shellState.clearClipboard()
                        }
                    }
                }

                // Empty State
                Item {
                    visible: root.rawHistory.length === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Column {
                        anchors.centerIn: parent
                        spacing: 8
                        FluentIcon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            implicitWidth: 34; implicitHeight: 34
                            name: "clipboard"
                            tint: Theme.color.onSurfaceMuted
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "ここには何もありません"
                            font.family: Theme.font.ui; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.color.onSurface
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "項目をコピーして履歴を表示します"
                            font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurfaceMuted
                        }
                    }
                }

                // Clipboard Cards
                ListView {
                    id: clipList
                    visible: root.rawHistory.length > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 8
                    model: root.rawHistory
                    currentIndex: root.selectedIndex
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    delegate: Rectangle {
                        id: clipCard
                        required property var modelData
                        required property int index
                        readonly property bool isImage: modelData.type === "image"
                        readonly property bool isHovered: cardHover.hovered
                        readonly property bool isPinned: !!modelData.pinned

                        width: clipList.width
                        implicitHeight: isImage ? 104 : Math.max(66, Math.min(92, clipText.implicitHeight + 24))
                        radius: 6
                        color: isHovered ? Theme.color.surfaceCardHover : Theme.color.surfaceCard
                        border.width: root.selectedIndex === index ? 1.5 : 1
                        border.color: root.selectedIndex === index ? "#ccffffff" : "#14ffffff"
                        Behavior on color { ColorAnimation { duration: 90 } }

                        HoverHandler { id: cardHover }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.menuOpenIndex = -1;
                                const item = clipCard.modelData;
                                const st = root.shellState;
                                root.closePopup();
                                if (st) st.copyClipboardEntry(item);
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 8
                            anchors.topMargin: 10
                            anchors.bottomMargin: 10
                            spacing: 8

                            // Text preview (left-aligned, crisp white, up to 3 lines)
                            Text {
                                id: clipText
                                visible: !clipCard.isImage
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignTop
                                text: (clipCard.modelData.text || "").trim()
                                textFormat: Text.PlainText
                                font.family: Theme.font.ui
                                font.pixelSize: 13
                                color: Theme.color.onSurface
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                            }

                            // Image preview
                            Rectangle {
                                visible: clipCard.isImage
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 4
                                color: "#3a000000"
                                clip: true
                                Image {
                                    anchors.fill: parent
                                    source: clipCard.isImage && clipCard.modelData.path ? ("file://" + clipCard.modelData.path) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true; cache: false; smooth: true
                                }
                            }

                            // Right action column: top "..." (delete) + bottom Pin (authentic Win11 layout!)
                            ColumnLayout {
                                Layout.fillHeight: true
                                spacing: 4

                                Rectangle {
                                    width: 26; height: 24; radius: 4
                                    color: delM.containsMouse ? "#1affffff" : "transparent"
                                    opacity: (clipCard.isHovered || delM.containsMouse) ? 1.0 : 0.45
                                    FluentIcon {
                                        anchors.centerIn: parent
                                        implicitWidth: 13; implicitHeight: 13
                                        name: "delete"
                                        tint: delM.containsMouse ? Theme.color.error : Theme.color.onSurfaceVariant
                                    }
                                    MouseArea {
                                        id: delM
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: if (root.shellState) root.shellState.removeClipboardEntry(clipCard.modelData)
                                    }
                                }

                                Item { Layout.fillHeight: true }

                                Rectangle {
                                    width: 26; height: 24; radius: 4
                                    color: pinM.containsMouse ? "#1affffff" : "transparent"
                                    opacity: (clipCard.isPinned || clipCard.isHovered || pinM.containsMouse) ? 1.0 : 0.0
                                    FluentIcon {
                                        anchors.centerIn: parent
                                        implicitWidth: 13; implicitHeight: 13
                                        name: "pin"
                                        tint: clipCard.isPinned ? Theme.color.primary : Theme.color.onSurfaceVariant
                                    }
                                    MouseArea {
                                        id: pinM
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: if (root.shellState) root.shellState.togglePinClipboardEntry(clipCard.modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // TAB 2: EMOJI GRID
            ColumnLayout {
                visible: root.activeTab === "emoji"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.margins: 12
                spacing: 8

                Text { text: "よく使う絵文字"; font.family: Theme.font.ui; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.color.onSurfaceVariant }

                GridView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    cellWidth: Math.floor(width / 7)
                    cellHeight: 44
                    model: root.quickEmojis
                    delegate: Rectangle {
                        required property string modelData
                        width: GridView.view.cellWidth - 2
                        height: 40
                        radius: 4
                        color: emM.containsMouse ? Theme.color.surfaceHover : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: modelData
                            font.family: Theme.font.emoji
                            font.pixelSize: 22
                        }
                        MouseArea {
                            id: emM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.copyTextAndClose(modelData)
                        }
                    }
                }
            }

            // TAB 3: KAOMOJI GRID
            ColumnLayout {
                visible: root.activeTab === "kaomoji"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.margins: 12
                spacing: 8

                Text { text: "顔文字"; font.family: Theme.font.ui; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.color.onSurfaceVariant }

                GridView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    cellWidth: Math.floor(width / 2)
                    cellHeight: 40
                    model: root.quickKaomoji
                    delegate: Rectangle {
                        required property string modelData
                        width: GridView.view.cellWidth - 6
                        height: 34
                        radius: 4
                        color: kmM.containsMouse ? Theme.color.surfaceCardHover : Theme.color.surfaceCard
                        border.width: 1; border.color: "#14ffffff"
                        Text {
                            anchors.centerIn: parent
                            text: modelData
                            font.family: Theme.font.ui
                            font.pixelSize: 12
                            color: Theme.color.onSurface
                        }
                        MouseArea {
                            id: kmM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.copyTextAndClose(modelData)
                        }
                    }
                }
            }

            // TAB 4: SYMBOLS GRID
            ColumnLayout {
                visible: root.activeTab === "symbols"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.margins: 12
                spacing: 8

                Text { text: "記号"; font.family: Theme.font.ui; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.color.onSurfaceVariant }

                GridView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    cellWidth: Math.floor(width / 8)
                    cellHeight: 40
                    model: root.quickSymbols
                    delegate: Rectangle {
                        required property string modelData
                        width: GridView.view.cellWidth - 2
                        height: 36
                        radius: 4
                        color: symM.containsMouse ? Theme.color.surfaceHover : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: modelData
                            font.family: Theme.font.ui
                            font.pixelSize: 15
                            color: Theme.color.onSurface
                        }
                        MouseArea {
                            id: symM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.copyTextAndClose(modelData)
                        }
                    }
                }
            }
        }
    }
    }
}
