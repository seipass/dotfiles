import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "Theme.js" as Theme

PanelWindow {
    id: root
    property var shellState
    property var launcherController
    property var clipboardController
    property var overviewController

    property bool opened: false
    property bool closing: false
    property bool searchMode: false
    property string searchText: ""
    property int selectedIndex: 0
    property bool powerExpanded: false
    property string pendingPower: ""

    readonly property string activeScreenName: (screen && screen.name) ? screen.name : "DP-3"
    readonly property string query: searchText.trim().toLowerCase()

    readonly property var actionGroups: [
        {
            title: "キャプチャ & AI",
            items: [
                {
                    id: "ocr", key: "O", title: "画面 OCR", subtitle: "範囲選択して文字を読み取り",
                    icon: "document-edit-symbolic", accent: true,
                    keywords: "ocr text copy テキスト 文字 認識 読み取り"
                },
                {
                    id: "translate", key: "T", title: "画面翻訳", subtitle: "選択領域のテキストを翻訳",
                    icon: "accessories-text-editor-symbolic", accent: true,
                    keywords: "translate 翻訳 英語 日本語"
                },
                {
                    id: "screenshot", key: "S", title: "スクリーンショット", subtitle: "範囲指定・注釈キャプチャ",
                    icon: "camera-photo-symbolic", accent: false,
                    keywords: "screenshot capture スクショ 撮影"
                },
                {
                    id: "record", key: "R",
                    title: (root.shellState && root.shellState.recordingActive)
                        ? ("録画を停止 (" + (root.shellState.recordingSeconds || 0) + "s)")
                        : "画面録画",
                    subtitle: (root.shellState && root.shellState.recordingActive)
                        ? "現在録画中 · クリックで停止" : "録画を開始 / 停止",
                    icon: "media-record-symbolic",
                    danger: !!(root.shellState && root.shellState.recordingActive),
                    keywords: "record video 録画 動画 キャプチャ"
                },
                {
                    id: "imageSearch", key: "I", title: "画像検索", subtitle: "画面の一部から類似画像を検索",
                    icon: "edit-find-symbolic", accent: false,
                    keywords: "image search lens 画像検索 検索"
                },
                {
                    id: "quicksave", key: "K", title: "クイック保存", subtitle: "選択範囲をそのまま画像保存",
                    icon: "folder-open-symbolic", accent: false,
                    keywords: "quicksave save screenshot 保存 スクショ"
                }
            ]
        },
        {
            title: "ツール & ワークスペース",
            items: [
                {
                    id: "dropshelf", key: "D", title: "Drop Shelf", subtitle: "一時ファイル置き場を開閉",
                    icon: "folder-open-symbolic", accent: true,
                    keywords: "drop shelf file drag ファイル 一時 置き場"
                },
                {
                    id: "quicktools", key: "Q", title: "Quick Tools", subtitle: "サイドバーツール (Note / Daily / Deck)",
                    icon: "view-grid-symbolic", accent: false,
                    keywords: "sidebar tools note daily streamdeck サイドバー メモ"
                },
                {
                    id: "clipboard", key: "V", title: "クリップボード", subtitle: "コピー履歴から貼り付け",
                    icon: "edit-paste-symbolic", accent: false,
                    keywords: "clipboard history paste クリップボード 履歴"
                },
                {
                    id: "alerts", key: "A", title: "通知センター", subtitle: (root.shellState && root.shellState.unreadNotifications > 0)
                        ? ("未読 " + root.shellState.unreadNotifications + " 件") : "通知履歴を確認",
                    icon: "dialog-warning-symbolic", accent: false,
                    keywords: "notification alerts 通知 アラート"
                },
                {
                    id: "launcher", key: "L", title: "アプリランチャー", subtitle: "アプリ・計算・天気・QR (/calc等)",
                    icon: "system-search-symbolic", accent: false,
                    keywords: "launcher app calc weather qr ランチャー アプリ"
                },
                {
                    id: "emoji", key: "E", title: "絵文字ピッカー", subtitle: "絵文字を検索してコピー",
                    icon: "face-smile-symbolic", accent: false,
                    keywords: "emoji 絵文字 顔文字"
                }
            ]
        },
        {
            title: "ナビゲーション & システム",
            items: [
                {
                    id: "overview", key: "W", title: "Workspace Overview", subtitle: "全モニターのウィンドウを俯瞰",
                    icon: "focus-windows-symbolic", accent: true,
                    keywords: "overview window workspace ウィンドウ ワークスペース 一覧"
                },
                {
                    id: "settings", key: ",", title: "設定", subtitle: "Wi-Fi・ディスプレイ・システム設定",
                    icon: "preferences-system-symbolic", accent: false,
                    keywords: "settings wifi bluetooth display 設定"
                },
                {
                    id: "dnd", key: "N",
                    title: (root.shellState && root.shellState.doNotDisturb) ? "通知ミュート: ON" : "通知ミュート (DND)",
                    subtitle: (root.shellState && root.shellState.doNotDisturb) ? "クリックで通知を再開" : "通知ポップアップを一時停止",
                    icon: "weather-clear-night-symbolic",
                    accent: !!(root.shellState && root.shellState.doNotDisturb),
                    keywords: "dnd do not disturb mute 通知 ミュート おやすみ"
                },
                {
                    id: "power", key: "P", title: "電源メニュー", subtitle: "スリープ・再起動・シャットダウン",
                    icon: "system-shutdown-symbolic", danger: false,
                    keywords: "power shutdown reboot suspend logout 電源 シャットダウン 再起動"
                }
            ]
        }
    ]

    readonly property var flatActions: {
        const out = [];
        for (let g = 0; g < actionGroups.length; ++g) {
            const grp = actionGroups[g];
            for (let i = 0; i < grp.items.length; ++i) {
                const it = grp.items[i];
                out.push({
                    id: it.id, key: it.key, title: it.title, subtitle: it.subtitle,
                    icon: it.icon, accent: !!it.accent, danger: !!it.danger,
                    keywords: it.keywords || "", group: grp.title
                });
            }
        }
        return out;
    }

    readonly property var filteredActions: {
        if (!query) return flatActions;
        const q = query;
        return flatActions.filter(a =>
            a.title.toLowerCase().includes(q)
            || a.subtitle.toLowerCase().includes(q)
            || a.keywords.toLowerCase().includes(q)
            || a.key.toLowerCase() === q
        );
    }

    function callIpc(target, method) {
        Quickshell.execDetached(["qs", "ipc", "--config", "main", "call", target, method]);
    }

    function runAction(id) {
        const scrName = activeScreenName;
        const scrObj = screen;

        if (id === "power") {
            powerExpanded = !powerExpanded;
            pendingPower = "";
            powerResetTimer.stop();
            return;
        }
        if (id === "dnd") {
            if (shellState) shellState.doNotDisturb = !shellState.doNotDisturb;
            return;
        }

        closeHub();

        if (id === "ocr") { if (shellState) shellState.openCapture("ocr"); }
        else if (id === "translate") { if (shellState) shellState.openCapture("translate"); }
        else if (id === "screenshot") { if (shellState) shellState.openCapture("screenshot"); }
        else if (id === "record") { if (shellState) shellState.toggleRecording(); }
        else if (id === "imageSearch") { if (shellState) shellState.openCapture("search"); }
        else if (id === "quicksave") { if (shellState) shellState.openCapture("quicksave"); }
        else if (id === "dropshelf") { callIpc("quickTools_" + scrName, "toggleDropShelf"); }
        else if (id === "quicktools") { callIpc("quickTools_" + scrName, "toggle"); }
        else if (id === "alerts") { callIpc("alerts_" + scrName, "toggle"); }
        else if (id === "clipboard") { if (clipboardController) clipboardController.togglePopup(); }
        else if (id === "launcher") { if (launcherController) launcherController.toggleLauncher(false); }
        else if (id === "emoji") { if (launcherController) launcherController.toggleLauncher(true); }
        else if (id === "overview") { if (overviewController) overviewController.openOverview(); }
        else if (id === "settings") { if (shellState) shellState.openSettings(scrObj); }
    }

    function runPower(actionId) {
        if (!actionId) return;
        if (actionId !== "suspend" && pendingPower !== actionId) {
            pendingPower = actionId;
            powerResetTimer.restart();
            return;
        }
        closeHub();
        if (actionId === "poweroff") Quickshell.execDetached(["systemctl", "poweroff"]);
        else if (actionId === "reboot") Quickshell.execDetached(["systemctl", "reboot"]);
        else if (actionId === "suspend") Quickshell.execDetached(["systemctl", "suspend"]);
        else if (actionId === "logout") Hyprland.dispatch(Hyprland.usingLua ? "hl.dsp.exit()" : "exit");
    }

    function handleHotkey(event) {
        if (event.key === Qt.Key_Escape) {
            if (powerExpanded) { powerExpanded = false; pendingPower = ""; }
            else closeHub();
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Slash || event.key === Qt.Key_Space) {
            searchMode = true;
            Qt.callLater(() => searchInput.forceActiveFocus());
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Tab && overviewController) {
            closeHub();
            overviewController.openOverview();
            event.accepted = true;
            return;
        }
        if (event.modifiers !== Qt.NoModifier && event.modifiers !== Qt.ShiftModifier) return;
        const ch = (event.text || "").toUpperCase();
        if (!ch) return;
        for (let i = 0; i < flatActions.length; ++i) {
            if (flatActions[i].key === ch) {
                runAction(flatActions[i].id);
                event.accepted = true;
                return;
            }
        }
    }

    function toggle() {
        if (opened) closeHub();
        else openHub();
    }

    function openHub() {
        if (launcherController && launcherController.launcherOpen) launcherController.closeLauncher();
        if (overviewController && overviewController.opened) overviewController.closeOverview();
        closeTimer.stop();
        powerResetTimer.stop();
        powerExpanded = false;
        pendingPower = "";
        searchMode = false;
        searchText = "";
        selectedIndex = 0;

        for (let i = 0; i < Quickshell.screens.length; ++i) {
            const candidate = Quickshell.screens[i];
            const monitor = Hyprland.monitorFor(candidate);
            if (monitor !== null && monitor.focused) {
                screen = candidate;
                break;
            }
        }

        opened = true;
        closing = false;
        Qt.callLater(() => hubCard.forceActiveFocus());
    }

    function closeHub() {
        if (!opened) return;
        powerExpanded = false;
        pendingPower = "";
        searchMode = false;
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
    Timer { id: powerResetTimer; interval: 3500; onTriggered: root.pendingPower = "" }

    IpcHandler {
        target: "actionhub"
        function toggle(): void { root.toggle(); }
        function open(): void { root.openHub(); }
        function close(): void { root.closeHub(); }
        function isOpen(): bool { return root.opened; }
    }

    // Backdrop
    Rectangle {
        anchors.fill: parent
        color: LivePalette.color.scrim
        opacity: root.opened ? 0.56 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.closeHub()
            onWheel: function(w) { w.accepted = true; }
        }
    }

    // Center M3 Expressive Action Hub Card
    Rectangle {
        id: hubCard
        anchors.centerIn: parent
        width: Math.min(760, parent.width - 48)
        height: Math.min(hubCol.implicitHeight + 44, parent.height - 56)
        radius: Theme.shape.dialogRadius
        color: LivePalette.color.surface
        opacity: root.opened ? 1 : 0
        scale: root.opened ? 1.0 : 0.92
        clip: true
        enabled: root.opened
        focus: root.opened && !root.searchMode

        Keys.onPressed: function(event) {
            if (!root.searchMode) root.handleHotkey(event);
        }

        Behavior on opacity { NumberAnimation { duration: root.opened ? Theme.motion.fast : Theme.motion.exit; easing.type: Easing.OutCubic } }
        Behavior on scale {
            NumberAnimation {
                duration: root.opened ? Theme.motion.spatial : Theme.motion.exit
                easing.type: root.opened ? Easing.OutBack : Easing.OutCubic
                easing.overshoot: root.opened ? Theme.motion.overshootStandard : 0
            }
        }
        Behavior on height { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: {}
        }

        ColumnLayout {
            id: hubCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 22 }
            spacing: 16

            // === HEADER ===
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ColumnLayout {
                    spacing: 2
                    Text {
                        text: "Action Hub"
                        font.family: Theme.font.display
                        font.pixelSize: 22
                        color: LivePalette.color.onSurface
                    }
                    Text {
                        text: root.searchMode
                            ? "検索モード · ↑↓ 選択 · Enter 実行 · Esc で1キーモードへ戻る"
                            : "キー1つで即実行 · / で検索 · Tab で Overview へ切替"
                        font.pixelSize: 11
                        color: LivePalette.color.onSurfaceVariant
                    }
                }

                Item { Layout.fillWidth: true }

                // Search Bar Pill (click or press / to enter search mode)
                Rectangle {
                    Layout.preferredWidth: 230
                    Layout.preferredHeight: 40
                    radius: height / 2
                    color: LivePalette.color.surfaceContainerHigh
                    border.width: root.searchMode ? 1.5 : 0
                    border.color: LivePalette.color.primary

                    SymbolIcon {
                        anchors.left: parent.left
                        anchors.leftMargin: 13
                        anchors.verticalCenter: parent.verticalCenter
                        iconName: "system-search-symbolic"
                        tint: root.searchMode ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                        implicitWidth: 16; implicitHeight: 16
                    }

                    TextInput {
                        id: searchInput
                        anchors.fill: parent
                        anchors.leftMargin: 36
                        anchors.rightMargin: 14
                        verticalAlignment: TextInput.AlignVCenter
                        color: LivePalette.color.onSurface
                        selectionColor: LivePalette.color.primaryContainer
                        selectedTextColor: LivePalette.color.onSurface
                        font.family: Theme.font.ui
                        font.pixelSize: 13
                        clip: true
                        text: root.searchText
                        onActiveFocusChanged: {
                            if (activeFocus) root.searchMode = true;
                        }
                        onTextChanged: {
                            root.searchText = text;
                            root.selectedIndex = 0;
                        }
                        Keys.onPressed: function(event) {
                            if (event.key === Qt.Key_Escape) {
                                if (root.searchText.length > 0) {
                                    searchInput.text = "";
                                } else {
                                    root.searchMode = false;
                                    hubCard.forceActiveFocus();
                                }
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Down) {
                                if (root.filteredActions.length > 0)
                                    root.selectedIndex = (root.selectedIndex + 1) % root.filteredActions.length;
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Up) {
                                if (root.filteredActions.length > 0)
                                    root.selectedIndex = (root.selectedIndex + root.filteredActions.length - 1) % root.filteredActions.length;
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                if (root.filteredActions.length > 0) {
                                    const idx = Math.max(0, Math.min(root.selectedIndex, root.filteredActions.length - 1));
                                    root.runAction(root.filteredActions[idx].id);
                                }
                                event.accepted = true;
                            }
                        }
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 36
                        anchors.verticalCenter: parent.verticalCenter
                        text: "/ で検索…"
                        color: LivePalette.color.onSurfaceVariant
                        font.pixelSize: 12
                        visible: searchInput.text.length === 0
                        enabled: false
                    }
                }

                HeaderIconButton {
                    visible: !!root.overviewController
                    iconName: "focus-windows-symbolic"
                    label: "Overview へ切替 (Tab)"
                    onClicked: {
                        root.closeHub();
                        root.overviewController.openOverview();
                    }
                }

                HeaderIconButton {
                    iconName: "window-close-symbolic"
                    label: "閉じる"
                    onClicked: root.closeHub()
                }
            }

            // === SEARCH FILTERED LIST ===
            ColumnLayout {
                Layout.fillWidth: true
                visible: root.searchMode && root.query.length > 0
                spacing: 4

                Repeater {
                    model: root.filteredActions.slice(0, 8)
                    delegate: Rectangle {
                        id: fRow
                        required property var modelData
                        required property int index
                        readonly property bool selected: root.selectedIndex === index
                        Layout.fillWidth: true
                        height: 48
                        radius: height / 2
                        color: selected ? LivePalette.color.primaryContainer
                            : (fRowMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent")

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 12

                            SymbolIcon {
                                iconName: fRow.modelData.icon
                                tint: fRow.modelData.danger ? LivePalette.color.error : LivePalette.color.primary
                                implicitWidth: 18; implicitHeight: 18
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    text: fRow.modelData.title
                                    color: LivePalette.color.onSurface
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                }
                                Text {
                                    text: fRow.modelData.subtitle
                                    color: LivePalette.color.onSurfaceVariant
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                            Rectangle {
                                width: 26; height: 24; radius: 8
                                color: LivePalette.color.surfaceContainer
                                Text {
                                    anchors.centerIn: parent
                                    text: fRow.modelData.key
                                    font.family: Theme.font.mono
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: LivePalette.color.primary
                                }
                            }
                        }

                        MouseArea {
                            id: fRowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.selectedIndex = fRow.index
                            onClicked: root.runAction(fRow.modelData.id)
                        }
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 24
                    Layout.bottomMargin: 24
                    visible: root.filteredActions.length === 0
                    text: "一致するアクションが見つかりません"
                    color: LivePalette.color.onSurfaceVariant
                    font.pixelSize: 13
                }
            }

            // === CATEGORY ACTION GRID (Default 1-key mode) ===
            ColumnLayout {
                Layout.fillWidth: true
                visible: !(root.searchMode && root.query.length > 0)
                spacing: 14

                Repeater {
                    model: root.actionGroups
                    delegate: ColumnLayout {
                        id: grpSection
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            Layout.leftMargin: 4
                            text: grpSection.modelData.title
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: LivePalette.color.primary
                        }

                        Grid {
                            Layout.fillWidth: true
                            columns: 3
                            spacing: 8
                            readonly property real cellW: Math.floor((width - spacing * (columns - 1)) / columns)

                            Repeater {
                                model: grpSection.modelData.items
                                delegate: Rectangle {
                                    id: tile
                                    required property var modelData
                                    width: parent.cellW
                                    height: 68
                                    radius: tileMouse.pressed ? 12 : 18
                                    color: modelData.danger
                                        ? LivePalette.color.errorContainer
                                        : (tileMouse.containsMouse
                                            ? LivePalette.color.primaryContainer
                                            : LivePalette.color.surfaceContainer)
                                    scale: tileMouse.pressed ? 0.94 : (tileMouse.containsMouse ? 1.02 : 1.0)
                                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 10
                                        spacing: 10

                                        Rectangle {
                                            width: 38; height: 38; radius: 13
                                            color: tile.modelData.danger
                                                ? Qt.alpha(LivePalette.color.error, 0.22)
                                                : (tile.modelData.accent || tileMouse.containsMouse
                                                    ? LivePalette.color.primary
                                                    : LivePalette.color.surfaceContainerHigh)
                                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                            SymbolIcon {
                                                anchors.centerIn: parent
                                                iconName: tile.modelData.icon
                                                tint: tile.modelData.danger
                                                    ? LivePalette.color.error
                                                    : (tile.modelData.accent || tileMouse.containsMouse
                                                        ? LivePalette.color.onPrimary
                                                        : LivePalette.color.onSurface)
                                                implicitWidth: 18; implicitHeight: 18
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text {
                                                Layout.fillWidth: true
                                                text: tile.modelData.title
                                                color: tile.modelData.danger ? LivePalette.color.error : LivePalette.color.onSurface
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: tile.modelData.subtitle
                                                color: LivePalette.color.onSurfaceVariant
                                                font.pixelSize: 10
                                                elide: Text.ElideRight
                                            }
                                        }

                                        // 1-key shortcut badge
                                        Rectangle {
                                            Layout.alignment: Qt.AlignTop
                                            Layout.topMargin: 8
                                            width: 22; height: 20; radius: 6
                                            color: tileMouse.containsMouse
                                                ? Qt.alpha(LivePalette.color.surface, 0.72)
                                                : LivePalette.color.surfaceContainerHigh
                                            Text {
                                                anchors.centerIn: parent
                                                text: tile.modelData.key
                                                font.family: Theme.font.mono
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: LivePalette.color.primary
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: tileMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.runAction(tile.modelData.id)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // === INLINE POWER ACTIONS DRAWER (when [P] clicked) ===
            Rectangle {
                visible: root.powerExpanded
                Layout.fillWidth: true
                implicitHeight: 54
                radius: Theme.shape.cardRadius
                color: LivePalette.color.surfaceContainerHigh

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 8

                    Repeater {
                        model: [
                            { id: "suspend",  label: "スリープ",       icon: "weather-clear-night-symbolic", danger: false },
                            { id: "reboot",   label: "再起動",         icon: "system-reboot-symbolic",       danger: false },
                            { id: "logout",   label: "ログアウト",     icon: "system-log-out-symbolic",      danger: false },
                            { id: "poweroff", label: "シャットダウン", icon: "system-shutdown-symbolic",     danger: true  }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool confirming: root.pendingPower === modelData.id
                            Layout.fillWidth: true
                            height: 36
                            radius: 12
                            color: confirming
                                ? (modelData.danger ? LivePalette.color.errorContainer : LivePalette.color.primaryContainer)
                                : (pwrMouse.containsMouse ? LivePalette.color.surfaceContainer : "transparent")

                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 6
                                SymbolIcon {
                                    iconName: modelData.icon
                                    tint: modelData.danger ? LivePalette.color.error : LivePalette.color.onSurface
                                    implicitWidth: 15; implicitHeight: 15
                                }
                                Text {
                                    text: confirming ? "もう一度押して実行" : modelData.label
                                    color: modelData.danger ? LivePalette.color.error : LivePalette.color.onSurface
                                    font.pixelSize: 12
                                    font.weight: confirming ? Font.DemiBold : Font.Medium
                                }
                            }

                            MouseArea {
                                id: pwrMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.runPower(modelData.id)
                            }
                        }
                    }
                }
            }
        }
    }
}
