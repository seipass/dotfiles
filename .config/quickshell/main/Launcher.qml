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
    id: launcherWindow
    property var taskbarController
    property var shellState

    property bool launcherOpen: false
    property bool closing: false
    property bool emojiMode: false
    property bool searchMode: false
    property string searchTab: "all" // "all" | "apps" | "files" | "settings"
    property bool allAppsMode: false
    property bool powerPopupOpen: false
    property int pinnedPage: 0
    property var recentFiles: []
    property var toolResult: ({})
    readonly property var settingsShortcuts: [
        { name: "システム設定", sub: "サウンド、ディスプレイ、通知、電源", icon: "display", page: 0, kw: "system sound audio volume display brightness night light システム サウンド 音量 明るさ 通知" },
        { name: "Bluetooth とデバイス", sub: "Bluetooth、Stream Deck MK.2", icon: "bluetooth", page: 1, kw: "bluetooth device stream deck ブルートゥース デバイス" },
        { name: "ネットワークとインターネット", sub: "Wi-Fi、イーサネット接続", icon: "wifi-4", page: 2, kw: "wifi network internet ethernet ネットワーク インターネット" },
        { name: "個人用設定", sub: "背景、Wallpaper Engine、タスクバー、デスクトップ", icon: "personalize", page: 3, kw: "wallpaper background theme taskbar desktop weather 壁紙 個人用設定 タスクバー デスクトップ 天気" },
        { name: "時刻と言語 (MS-IME)", sub: "日本語 IME、日付と時刻", icon: "timer", page: 4, kw: "time language ime fcitx5 keyboard 時刻 言語 日本語 入力" },
        { name: "バージョン情報", sub: "PC の仕様、ハードウェア、OS 情報", icon: "info", page: 5, kw: "about version spec cpu gpu memory バージョン 情報 スペック" }
    ]
    readonly property var matchedSettings: {
        const q = searchInput.text.trim().toLowerCase();
        if (!q) return settingsShortcuts;
        return settingsShortcuts.filter(s => s.name.toLowerCase().includes(q) || s.sub.toLowerCase().includes(q) || s.kw.toLowerCase().includes(q));
    }
    readonly property var matchedFiles: {
        const q = searchInput.text.trim().toLowerCase();
        if (!q) return recentFiles;
        return recentFiles.filter(f => (f.name || "").toLowerCase().includes(q));
    }
    readonly property var toolMatch: searchInput.text.match(/^\/(calc|time|color|qr|weather)[ \t]+(.*)$/i)
    readonly property string mode: emojiMode ? "emoji" : toolMatch ? toolMatch[1].toLowerCase() : ""
    readonly property string argument: emojiMode ? searchInput.text.trim() : toolMatch ? toolMatch[2].trim() : ""
    readonly property string requestKey: mode + "\n" + argument
    readonly property var commands: [["/calc", "電卓"], ["/time", "時刻・タイムゾーン"],
        ["/color", "カラー変換"], ["/qr", "QRコード生成"], ["/weather", "天気予報"], ["/web", "Web検索"]]
    readonly property bool commandPicker: !emojiMode && /^\/[a-z]*$/i.test(searchInput.text)
    readonly property var commandResults: commands.filter(item => item[0].startsWith(searchInput.text.toLowerCase()))
    readonly property bool webSearch: !emojiMode && /^\/web\s+\S/i.test(searchInput.text)
    readonly property bool showingHomeGrid: !emojiMode && !searchMode && !allAppsMode && !mode && !commandPicker && searchInput.text.trim().length === 0
    readonly property bool showingSearchHome: !emojiMode && searchMode && !allAppsMode && !mode && !commandPicker && searchInput.text.trim().length === 0
    readonly property string userName: Quickshell.env("USER") || "User"

    function completeCommand(index) {
        const item = commandResults[index];
        if (item) searchInput.text = item[0] + " ";
    }

    readonly property var hints: ({
        calc: "/calc 2π + sqrt(9)",
        time: "/time tokyo to london  ·  /time 23:30 + 2h",
        color: "/color #60cdff  ·  /color rgb(96, 205, 255)",
        qr: "/qr https://example.com",
        weather: "/weather Tokyo  ·  Enter で取得"
    })

    onRequestKeyChanged: {
        toolResult = {};
        toolDelay.stop();
        if (launcherOpen && mode && mode !== "weather" && (argument || emojiMode))
            toolDelay.restart();
    }

    function requestTool() {
        if (toolProcess.running || !mode || (!argument && !emojiMode)) return;
        toolProcess.key = requestKey;
        toolProcess.command = ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/launcher-tools.py", mode, argument];
        toolProcess.running = true;
    }

    Timer { id: toolDelay; interval: 120; onTriggered: launcherWindow.requestTool() }

    Process {
        id: toolProcess
        property string key: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (toolProcess.key !== launcherWindow.requestKey || !launcherWindow.launcherOpen) return;
                try { launcherWindow.toolResult = JSON.parse(text); }
                catch (_) { launcherWindow.toolResult = { error: "結果を取得できませんでした" }; }
            }
        }
        onExited: {
            if (launcherWindow.launcherOpen && key !== launcherWindow.requestKey && launcherWindow.mode !== "weather")
                toolDelay.restart();
        }
    }

    TextEdit { id: clipboard; visible: false }
    function copyResult(value) {
        clipboard.text = value;
        clipboard.selectAll();
        clipboard.copy();
        clipboard.text = "";
        closeLauncher();
    }

    ListModel { id: appListModel }
    onFilteredEntriesChanged: syncAppListModel()

    function syncAppListModel(): void {
        const target = filteredEntries;
        const targetIds = new Set();
        for (let i = 0; i < target.length; ++i) targetIds.add(target[i].id);

        for (let i = appListModel.count - 1; i >= 0; --i) {
            const entry = appListModel.get(i).entry;
            if (!entry || !targetIds.has(entry.id)) appListModel.remove(i);
        }
        for (let i = 0; i < target.length; ++i) {
            const t = target[i];
            let foundIdx = -1;
            for (let j = i; j < appListModel.count; ++j) {
                const item = appListModel.get(j).entry;
                if (item && item.id === t.id) { foundIdx = j; break; }
            }
            if (foundIdx === -1) appListModel.insert(i, { entry: t });
            else if (foundIdx !== i) appListModel.move(foundIdx, i, 1);
        }
    }

    property var allApplications: {
        return DesktopEntries.applications.values
            .slice()
            .sort((a, b) => (a.name || "").localeCompare(b.name || ""));
    }

    // All pinned-eligible apps ordered with taskbar pins first (supports pagination 18 per page)
    property var pinnedAllEntries: {
        const list = [];
        const seen = {};
        if (taskbarController && taskbarController.pinnedIds) {
            for (const id of taskbarController.pinnedIds) {
                const d = DesktopEntries.byId(id) || DesktopEntries.heuristicLookup(id);
                if (d && !seen[d.id]) { seen[d.id] = true; list.push(d); }
            }
        }
        for (const app of allApplications) {
            if (list.length >= 36) break;
            if (app && !seen[app.id]) { seen[app.id] = true; list.push(app); }
        }
        return list;
    }

    readonly property int pinnedPageCount: Math.max(1, Math.ceil(pinnedAllEntries.length / 18))
    readonly property var pinnedGridEntries: {
        const p = Math.max(0, Math.min(pinnedPageCount - 1, pinnedPage));
        return pinnedAllEntries.slice(p * 18, p * 18 + 18);
    }

    // Load real recent files from Desktop/Downloads/Documents for authentic Windows 11 "Recommended" list
    Process {
        id: recentFilesProc
        command: ["python3", "-c",
            "import os, json, time\n"
            + "now = time.time()\n"
            + "dirs = [os.path.expanduser(d) for d in ('~/Desktop', '~/Downloads', '~/Documents', '~/Pictures')]\n"
            + "items = []\n"
            + "for d in dirs:\n"
            + "  if not os.path.isdir(d): continue\n"
            + "  try:\n"
            + "    for name in os.listdir(d):\n"
            + "      if name.startswith('.'): continue\n"
            + "      p = os.path.join(d, name)\n"
            + "      if os.path.isfile(p):\n"
            + "        st = os.stat(p)\n"
            + "        items.append((st.st_mtime, name, p))\n"
            + "  except OSError: pass\n"
            + "items.sort(reverse=True)\n"
            + "out = []\n"
            + "for mt, name, p in items[:6]:\n"
            + "  diff = max(0, int(now - mt))\n"
            + "  if diff < 60: ago = 'たった今'\n"
            + "  elif diff < 3600: ago = f'{diff // 60} 分前'\n"
            + "  elif diff < 86400: ago = f'{diff // 3600} 時間前'\n"
            + "  elif diff < 172800: ago = '昨日'\n"
            + "  else: ago = time.strftime('%Y/%m/%d', time.localtime(mt))\n"
            + "  ext = os.path.splitext(name)[1].lower()\n"
            + "  icon = 'image-x-generic' if ext in ('.png','.jpg','.jpeg','.webp','.gif') else ('video-x-generic' if ext in ('.mp4','.mkv','.webm') else ('application-pdf' if ext=='.pdf' else 'text-x-generic'))\n"
            + "  out.append({'kind':'file', 'name':name, 'sub':ago, 'path':p, 'icon':icon})\n"
            + "print(json.dumps(out))\n"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(this.text.trim());
                    if (Array.isArray(parsed)) launcherWindow.recentFiles = parsed;
                } catch (_) {}
            }
        }
    }

    property var recommendedEntries: {
        const res = [];
        for (const f of recentFiles) {
            if (res.length >= 6) break;
            res.push(f);
        }
        const pinnedSet = {};
        for (const p of pinnedAllEntries.slice(0, 18)) pinnedSet[p.id] = true;
        for (const app of allApplications) {
            if (res.length >= 6) break;
            if (app && !pinnedSet[app.id]) {
                res.push({ kind: "app", name: app.name || "", sub: "最近追加", icon: app.icon || "application-x-executable", entry: app });
            }
        }
        return res;
    }

    property var filteredEntries: {
        const query = searchInput.text.trim().toLowerCase();
        return DesktopEntries.applications.values.map(entry => {
            const name = (entry.name || "").toLowerCase();
            const keywords = [entry.id, entry.genericName, ...(entry.keywords || [])].join(" ").toLowerCase();
            const score = !query || name === query ? 0
                : name.startsWith(query) ? 1
                : name.includes(query) ? 2
                : keywords.includes(query) ? 3
                : (entry.comment || "").toLowerCase().includes(query) ? 4 : -1;
            return { entry, score };
        }).filter(result => result.score >= 0)
          .sort((a, b) => a.score - b.score || a.entry.name.localeCompare(b.entry.name))
          .map(result => result.entry);
    }

    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    visible: motion.windowVisible
    focusable: launcherOpen
    color: "transparent"

    anchors { bottom: true }
    margins.bottom: Theme.shape.taskbarHeight
    implicitWidth: Math.min(664, (screen ? screen.width : 1920) - 16)
    implicitHeight: Math.min(738, (screen ? screen.height : 1080) - Theme.shape.taskbarHeight)

    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "win11-acrylic"
    WlrLayershell.keyboardFocus: launcherOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // Zero-blur click-outside dismiss scrim (leaves taskbar directly clickable like real Win11!)
    PanelWindow {
        id: scrimWin
        screen: launcherWindow.screen
        visible: launcherWindow.launcherOpen
        anchors { left: true; right: true; top: true; bottom: true }
        margins.bottom: Theme.shape.taskbarHeight
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "win11-scrim"

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: launcherWindow.closeLauncher()
            onWheel: function(wheel) { wheel.accepted = true; }
        }
    }

    Win11Motion {
        id: motion
        enterDuration: 290
        exitDuration: 180
        onEntered: {
            if (!recentFilesProc.running) recentFilesProc.running = true;
            searchInput.forceActiveFocus();
        }
        onExited: {
            launcherWindow.closing = false;
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: launcherWindow.closeLauncher()
        onWheel: function(wheel) { wheel.accepted = true; }
    }

    IpcHandler {
        target: "launcher"
        function toggle(): void { launcherWindow.toggleLauncher(false); }
        function search(): void { launcherWindow.toggleSearch(); }
        function emoji(): void { launcherWindow.toggleLauncher(true); }
        function open(): void { if (!launcherWindow.launcherOpen) launcherWindow.toggleLauncher(false); }
        function close(): void { launcherWindow.closeLauncher(); }
        function isOpen(): bool { return launcherWindow.launcherOpen; }
    }

    function openPanel(emoji, asSearch): void {
        emojiMode = !!emoji;
        searchMode = !!asSearch;
        searchTab = "all";
        allAppsMode = false;
        powerPopupOpen = false;
        pinnedPage = 0;

        for (let i = 0; i < Quickshell.screens.length; ++i) {
            const candidate = Quickshell.screens[i];
            const monitor = Hyprland.monitorFor(candidate);
            if (monitor !== null && monitor.focused) {
                if (screen !== candidate) screen = candidate;
                break;
            }
        }

        if (searchInput.text !== "") searchInput.text = "";
        if (appListModel.count === 0) syncAppListModel();
        appList.currentIndex = 0;
        closing = false;
        launcherOpen = true;
        motion.open();
        if (emoji) toolDelay.restart();
        Qt.callLater(() => searchInput.forceActiveFocus());
    }

    function toggleLauncher(emoji): void {
        if (launcherOpen && emojiMode === !!emoji && !searchMode) {
            closeLauncher();
            return;
        }
        openPanel(emoji, false);
    }

    function toggleSearch(): void {
        if (launcherOpen && searchMode && !emojiMode) {
            closeLauncher();
            return;
        }
        openPanel(false, true);
    }

    function closeLauncher(): void {
        if (!launcherOpen && !motion.windowVisible) return;
        powerPopupOpen = false;
        launcherOpen = false;
        closing = true;
        motion.close();
    }

    function launchEntry(entry): void {
        if (!entry) return;
        closeLauncher();
        entry.execute();
    }

    function launchSelected(): void {
        if (commandPicker) { completeCommand(appList.currentIndex); return; }
        if (webSearch) {
            Qt.openUrlExternally("https://duckduckgo.com/?q=" + encodeURIComponent(searchInput.text.replace(/^\/web\s+/i, "").trim()));
            closeLauncher();
            return;
        }
        if (emojiMode) {
            const selected = (toolResult.emoji || [])[appList.currentIndex];
            if (selected) copyResult(selected[0]);
            return;
        }
        if (mode) {
            if (mode === "weather" || !toolResult.text) requestTool();
            else if (mode !== "qr") copyResult(toolResult.text);
            return;
        }
        if (showingHomeGrid && pinnedGridEntries.length > 0) {
            launchEntry(pinnedGridEntries[0]);
            return;
        }
        if (appList.currentIndex >= 0 && appList.currentIndex < appList.count) {
            const item = appListModel.get(appList.currentIndex);
            if (item && item.entry) launchEntry(item.entry);
            else if (appList.currentIndex < filteredEntries.length) launchEntry(filteredEntries[appList.currentIndex]);
        }
    }

    function runPowerAction(id): void {
        closeLauncher();
        if (id === "poweroff") Quickshell.execDetached(["systemctl", "poweroff"]);
        else if (id === "reboot") Quickshell.execDetached(["systemctl", "reboot"]);
        else if (id === "suspend") Quickshell.execDetached(["systemctl", "suspend"]);
        else if (id === "logout") Hyprland.dispatch(Hyprland.usingLua ? "hl.dsp.exit()" : "exit");
    }

    // Authentic Windows 11 Start Menu Floating Panel (640x714, emerges cleanly from behind Taskbar seam!)
    Rectangle {
        id: startCard
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        width: Math.min(640, parent.width - 16)
        height: Math.min(714, parent.height - 20)
        radius: Theme.shape.flyoutRadius
        color: Theme.color.surfaceContainer
        border.width: 1
        border.color: Theme.color.outline
        clip: true
        enabled: launcherWindow.launcherOpen

        // Full Acrylic alpha throughout slide -> ZERO Hyprland ignore_alpha blur popping!
        transform: Translate {
            y: (1.0 - motion.progress) * (startCard.height + 24)
        }

        MouseArea {
            anchors.fill: parent
            onClicked: launcherWindow.powerPopupOpen = false
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // Top Main Area
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: 32
                Layout.rightMargin: 32
                Layout.topMargin: 28
                Layout.bottomMargin: 18
                spacing: 20

                // Windows 11 Start Search Pill (Authentic 32px translucent glass pill)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    Layout.alignment: Qt.AlignTop
                    radius: 17
                    color: Theme.color.surfaceInput
                    border.width: 1
                    border.color: searchInput.activeFocus ? "#48ffffff" : "#24ffffff"
                    clip: true

                    FluentIcon {
                        anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                        implicitWidth: 15; implicitHeight: 15
                        name: "search"
                        tint: Theme.color.onSurface
                    }

                    TextInput {
                        id: searchInput
                        anchors.fill: parent
                        anchors.leftMargin: 40
                        anchors.rightMargin: searchInput.text.length > 0 ? 36 : 16
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.color.onSurface
                        selectionColor: Theme.color.primaryContainer
                        selectedTextColor: Theme.color.onSurface
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.type.body
                        clip: true
                        onTextChanged: appList.currentIndex = 0
                        onAccepted: launcherWindow.launchSelected()
                        Keys.onTabPressed: if (launcherWindow.commandPicker) launcherWindow.completeCommand(appList.currentIndex)
                        Keys.onPressed: function(event) {
                            if (event.key === Qt.Key_Escape) {
                                if (launcherWindow.powerPopupOpen) launcherWindow.powerPopupOpen = false;
                                else if (launcherWindow.allAppsMode) launcherWindow.allAppsMode = false;
                                else launcherWindow.closeLauncher();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Down) {
                                if (appList.count > 0) {
                                    appList.currentIndex = Math.min(appList.count - 1, appList.currentIndex + 1);
                                    appList.positionViewAtIndex(appList.currentIndex, ListView.Contain);
                                }
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Up) {
                                if (appList.count > 0) {
                                    appList.currentIndex = Math.max(0, appList.currentIndex - 1);
                                    appList.positionViewAtIndex(appList.currentIndex, ListView.Contain);
                                }
                                event.accepted = true;
                            }
                        }
                    }

                    Text {
                        anchors { left: parent.left; leftMargin: 40; verticalCenter: parent.verticalCenter }
                        text: launcherWindow.emojiMode ? "絵文字を検索" : "アプリ、設定、ドキュメントを検索"
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.type.body
                        color: Theme.color.onSurfaceMuted
                        visible: searchInput.text.length === 0
                        enabled: false
                    }

                    Rectangle {
                        visible: searchInput.text.length > 0
                        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        width: 24; height: 24; radius: 12
                        color: clearSearchMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                        FluentIcon {
                            anchors.centerIn: parent
                            implicitWidth: 11; implicitHeight: 11
                            name: "close"
                            tint: Theme.color.onSurfaceVariant
                        }
                        MouseArea {
                            id: clearSearchMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { searchInput.text = ""; searchInput.forceActiveFocus(); }
                        }
                    }
                }

                // Windows 11 Search Home View (when opened from Taskbar Search Bar with empty query)
                ColumnLayout {
                    visible: launcherWindow.showingSearchHome
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 16

                    // Authentic Windows 11 Search Scope Tabs (すべて / アプリ / ドキュメント / 設定)
                    Row {
                        Layout.alignment: Qt.AlignTop | Qt.AlignLeft
                        spacing: 6
                        Repeater {
                            model: [
                                { id: "all", label: "すべて" },
                                { id: "apps", label: "アプリ" },
                                { id: "files", label: "ドキュメント" },
                                { id: "settings", label: "設定" }
                            ]
                            delegate: Rectangle {
                                id: sTab
                                required property var modelData
                                readonly property bool active: launcherWindow.searchTab === modelData.id
                                height: 30
                                width: sTabTxt.implicitWidth + 20
                                radius: Theme.shape.controlRadius
                                color: active ? Theme.color.surfaceActive : (sTabM.containsMouse ? Theme.color.surfaceHover : "transparent")
                                Text {
                                    id: sTabTxt
                                    anchors.centerIn: parent
                                    text: sTab.modelData.label
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.type.body
                                    font.weight: sTab.active ? Font.DemiBold : Font.Normal
                                    color: sTab.active ? Theme.color.onSurface : Theme.color.onSurfaceVariant
                                }
                                Rectangle {
                                    visible: sTab.active
                                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 1 }
                                    width: 18; height: 3; radius: 1.5
                                    color: Theme.color.primary
                                }
                                MouseArea {
                                    id: sTabM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: launcherWindow.searchTab = sTab.modelData.id
                                }
                            }
                        }
                    }

                    // Top Apps 5-Card Strip
                    ColumnLayout {
                        visible: launcherWindow.searchTab === "all" || launcherWindow.searchTab === "apps"
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: 10

                        Text {
                            text: "よく使うアプリ"
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.type.bodyStrong
                            font.weight: Font.DemiBold
                            color: Theme.color.onSurface
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Repeater {
                                model: launcherWindow.pinnedAllEntries.slice(0, 5)
                                delegate: Rectangle {
                                    id: topAppCard
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: 90
                                    radius: Theme.shape.cardRadius
                                    color: topAppM.containsMouse ? Theme.color.surfaceCardHover : Theme.color.surfaceCard
                                    border.width: 1
                                    border.color: Theme.color.outlineVariant
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                    Column {
                                        anchors.centerIn: parent
                                        width: parent.width - 12
                                        spacing: 8
                                        IconImage {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            source: Quickshell.iconPath(topAppCard.modelData.icon, "application-x-executable")
                                            implicitSize: 32
                                        }
                                        Text {
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            text: topAppCard.modelData.name || ""
                                            font.family: Theme.font.ui
                                            font.pixelSize: Theme.type.caption
                                            color: Theme.color.onSurface
                                            elide: Text.ElideRight
                                        }
                                    }
                                    MouseArea {
                                        id: topAppM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: launcherWindow.launchEntry(topAppCard.modelData)
                                    }
                                }
                            }
                        }
                    }

                    // Quick Settings Links
                    ColumnLayout {
                        visible: launcherWindow.searchTab === "all" || launcherWindow.searchTab === "settings"
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: 8

                        Text {
                            text: "クイック設定"
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.type.bodyStrong
                            font.weight: Font.DemiBold
                            color: Theme.color.onSurface
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 8
                            rowSpacing: 6

                            Repeater {
                                model: launcherWindow.settingsShortcuts.slice(0, launcherWindow.searchTab === "settings" ? 6 : 4)
                                delegate: Rectangle {
                                    id: setQuick
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: 46
                                    radius: Theme.shape.cardRadius
                                    color: setQuickM.containsMouse ? Theme.color.surfaceCardHover : Theme.color.surfaceCard
                                    border.width: 1
                                    border.color: Theme.color.outlineVariant
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                        FluentIcon { implicitWidth: 16; implicitHeight: 16; name: setQuick.modelData.icon; tint: Theme.color.primary }
                                        Text {
                                            Layout.fillWidth: true
                                            text: setQuick.modelData.name
                                            font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface
                                            elide: Text.ElideRight
                                        }
                                    }
                                    MouseArea {
                                        id: setQuickM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            launcherWindow.closeLauncher();
                                            if (launcherWindow.shellState) launcherWindow.shellState.openSettingsPage(launcherWindow.screen, setQuick.modelData.page);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Recent Files List
                    ColumnLayout {
                        visible: launcherWindow.searchTab === "all" || launcherWindow.searchTab === "files"
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: 6

                        Text {
                            text: "最近のファイル"
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.type.bodyStrong
                            font.weight: Font.DemiBold
                            color: Theme.color.onSurface
                        }

                        Repeater {
                            model: launcherWindow.recentFiles.slice(0, launcherWindow.searchTab === "files" ? 6 : 4)
                            delegate: Rectangle {
                                id: sRecRow
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 40
                                radius: Theme.shape.controlRadius
                                color: sRecM.containsMouse ? Theme.color.surfaceHover : "transparent"
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                                    IconImage {
                                        source: Quickshell.iconPath(sRecRow.modelData.icon || "text-x-generic", "text-x-generic")
                                        implicitSize: 20
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: sRecRow.modelData.name || ""
                                        font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        text: sRecRow.modelData.sub || ""
                                        font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; color: Theme.color.onSurfaceMuted
                                    }
                                }
                                MouseArea {
                                    id: sRecM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        launcherWindow.closeLauncher();
                                        if (sRecRow.modelData.path) Quickshell.execDetached(["xdg-open", sRecRow.modelData.path]);
                                    }
                                }
                            }
                        }

                        Text {
                            visible: launcherWindow.recentFiles.length === 0
                            Layout.topMargin: 4
                            Layout.leftMargin: 4
                            text: "最近のファイルはありません"
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.type.body
                            color: Theme.color.onSurfaceMuted
                        }
                    }

                    // Always-visible bottom spacer so content ALWAYS stays pinned to the top across every tab!
                    Item { Layout.fillHeight: true }
                }

                // HOME VIEW: Pinned 6x3 Grid (+ Pagination Dots) & Recommended 2x3 Grid
                ColumnLayout {
                    visible: launcherWindow.showingHomeGrid
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 14

                    // Pinned Header Row
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 12
                        Layout.rightMargin: 12
                        Text {
                            text: "ピン留め済み"
                            font.family: Theme.font.ui
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            color: Theme.color.onSurface
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            implicitWidth: allAppsRow.implicitWidth + 18
                            implicitHeight: 26
                            radius: Theme.shape.controlRadius
                            color: allAppsBtnMouse.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                            border.width: 1
                            border.color: Theme.color.outlineVariant
                            Row {
                                id: allAppsRow
                                anchors.centerIn: parent
                                spacing: 5
                                Text { text: "すべて"; font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface }
                                FluentIcon { anchors.verticalCenter: parent.verticalCenter; implicitWidth: 11; implicitHeight: 11; name: "chevron-right"; tint: Theme.color.onSurface }
                            }
                            MouseArea {
                                id: allAppsBtnMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: launcherWindow.allAppsMode = true
                            }
                        }
                    }

                    // Pinned 6-col Grid + Right-edge Vertical Pagination Dots
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 256

                        WheelHandler {
                            onWheel: event => {
                                if (launcherWindow.pinnedPageCount <= 1) return;
                                const dir = event.angleDelta.y < 0 ? 1 : -1;
                                launcherWindow.pinnedPage = Math.max(0, Math.min(launcherWindow.pinnedPageCount - 1, launcherWindow.pinnedPage + dir));
                            }
                        }

                        GridLayout {
                            anchors.fill: parent
                            anchors.rightMargin: 12
                            columns: 6
                            columnSpacing: 4
                            rowSpacing: 4

                            Repeater {
                                model: launcherWindow.pinnedGridEntries
                                delegate: Rectangle {
                                    id: pinTile
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 82
                                    radius: Theme.shape.controlRadius
                                    color: pinMouse.pressed ? Theme.color.surfacePressed : (pinMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        spacing: 6

                                        Item { Layout.fillHeight: true }
                                        IconImage {
                                            Layout.alignment: Qt.AlignHCenter
                                            source: Quickshell.iconPath(pinTile.modelData.icon, "application-x-executable")
                                            implicitSize: 32
                                            scale: pinMouse.pressed ? 0.88 : 1.0
                                            Behavior on scale { NumberAnimation { duration: Theme.motion.fast } }
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: pinTile.modelData.name || ""
                                            font.family: Theme.font.ui
                                            font.pixelSize: 11
                                            color: Theme.color.onSurface
                                            elide: Text.ElideRight
                                            maximumLineCount: 2
                                            wrapMode: Text.Wrap
                                        }
                                        Item { Layout.fillHeight: true }
                                    }

                                    TaskbarMenu {
                                        id: gridMenu
                                        pinned: !!(launcherWindow.taskbarController && launcherWindow.taskbarController.isPinned(pinTile.modelData.id))
                                        onToggleRequested: if (launcherWindow.taskbarController) launcherWindow.taskbarController.togglePin(pinTile.modelData.id)
                                    }

                                    MouseArea {
                                        id: pinMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: function(event) {
                                            if (event.button === Qt.RightButton) gridMenu.popup();
                                            else launcherWindow.launchEntry(pinTile.modelData);
                                        }
                                    }
                                }
                            }
                        }

                        // Authentic Win11 Right-Edge Vertical Pagination Dots
                        Column {
                            visible: launcherWindow.pinnedPageCount > 1
                            anchors { right: parent.right; rightMargin: -18; verticalCenter: parent.verticalCenter }
                            spacing: 6
                            Repeater {
                                model: launcherWindow.pinnedPageCount
                                delegate: Rectangle {
                                    required property int index
                                    readonly property bool active: index === launcherWindow.pinnedPage
                                    width: active ? 6 : 4
                                    height: active ? 10 : 4
                                    radius: 3
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    color: active ? Theme.color.onSurfaceVariant : Theme.color.onSurfaceMuted
                                    Behavior on height { NumberAnimation { duration: Theme.motion.fast } }
                                    MouseArea {
                                        anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                                        onClicked: launcherWindow.pinnedPage = index
                                    }
                                }
                            }
                        }
                    }

                    // Recommended Header Row
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 12
                        Layout.rightMargin: 12
                        Layout.topMargin: 8
                        Text {
                            text: "おすすめ"
                            font.family: Theme.font.ui
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            color: Theme.color.onSurface
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            implicitWidth: moreRecRow.implicitWidth + 18
                            implicitHeight: 26
                            radius: Theme.shape.controlRadius
                            color: moreRecMouse.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                            border.width: 1
                            border.color: Theme.color.outlineVariant
                            Row {
                                id: moreRecRow
                                anchors.centerIn: parent
                                spacing: 5
                                Text { text: "その他"; font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface }
                                FluentIcon { anchors.verticalCenter: parent.verticalCenter; implicitWidth: 11; implicitHeight: 11; name: "chevron-right"; tint: Theme.color.onSurface }
                            }
                            MouseArea {
                                id: moreRecMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: launcherWindow.allAppsMode = true
                            }
                        }
                    }

                    // Recommended 2-col Grid
                    GridLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        Layout.rightMargin: 4
                        columns: 2
                        columnSpacing: 14
                        rowSpacing: 4

                        Repeater {
                            model: launcherWindow.recommendedEntries
                            delegate: Rectangle {
                                id: recTile
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 50
                                radius: Theme.shape.controlRadius
                                color: recMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 12

                                    IconImage {
                                        source: Quickshell.iconPath(recTile.modelData.icon, "application-x-executable")
                                        implicitSize: 28
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text {
                                            Layout.fillWidth: true
                                            text: recTile.modelData.name || ""
                                            font.family: Theme.font.ui
                                            font.pixelSize: 12
                                            font.weight: Font.Normal
                                            color: Theme.color.onSurface
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: recTile.modelData.sub || "最近使用"
                                            font.family: Theme.font.ui
                                            font.pixelSize: 11
                                            color: Theme.color.onSurfaceMuted
                                            elide: Text.ElideRight
                                        }
                                    }
                                }

                                MouseArea {
                                    id: recMouse
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (recTile.modelData.kind === "file" && recTile.modelData.path) {
                                            launcherWindow.closeLauncher();
                                            Quickshell.execDetached(["xdg-open", recTile.modelData.path]);
                                        } else if (recTile.modelData.entry) {
                                            launcherWindow.launchEntry(recTile.modelData.entry);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }

                // ALL APPS / SEARCH / EMOJI VIEW
                ColumnLayout {
                    visible: !launcherWindow.showingHomeGrid && !launcherWindow.showingSearchHome && (!launcherWindow.mode || launcherWindow.emojiMode)
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    // Direct Web Search fallback item when typing a query (authentic Windows 11 Search)
                    Rectangle {
                        visible: !launcherWindow.emojiMode && !launcherWindow.allAppsMode && searchInput.text.trim().length > 0 && !launcherWindow.commandPicker && !launcherWindow.webSearch
                        Layout.fillWidth: true
                        implicitHeight: 40
                        radius: Theme.shape.controlRadius
                        color: webFallbackM.containsMouse ? Theme.color.surfaceHover : Theme.color.surfaceCard
                        border.width: 1
                        border.color: Theme.color.outlineVariant
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                            FluentIcon { implicitWidth: 15; implicitHeight: 15; name: "globe"; tint: Theme.color.primary }
                            Text {
                                Layout.fillWidth: true
                                text: "Web で検索: 「" + searchInput.text.trim() + "」"
                                font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface
                                elide: Text.ElideRight
                            }
                            Text { text: "検索結果を開く"; font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; color: Theme.color.onSurfaceMuted }
                        }
                        MouseArea {
                            id: webFallbackM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Qt.openUrlExternally("https://www.google.com/search?q=" + encodeURIComponent(searchInput.text.trim()));
                                launcherWindow.closeLauncher();
                            }
                        }
                    }

                    // Instant Settings matches when searching
                    ColumnLayout {
                        visible: !launcherWindow.emojiMode && !launcherWindow.allAppsMode && searchInput.text.trim().length > 0 && launcherWindow.matchedSettings.length > 0
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                            text: "設定"
                            font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; font.weight: Font.DemiBold; color: Theme.color.onSurfaceMuted
                            Layout.leftMargin: 8
                        }

                        Repeater {
                            model: launcherWindow.matchedSettings.slice(0, 2)
                            delegate: Rectangle {
                                id: mSetRow
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 42
                                radius: Theme.shape.controlRadius
                                color: mSetM.containsMouse ? Theme.color.surfaceHover : "transparent"
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 12
                                    FluentIcon { implicitWidth: 16; implicitHeight: 16; name: mSetRow.modelData.icon; tint: Theme.color.primary }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 1
                                        Text { text: mSetRow.modelData.name; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                                        Text { text: mSetRow.modelData.sub; font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; color: Theme.color.onSurfaceMuted; elide: Text.ElideRight; Layout.fillWidth: true }
                                    }
                                    Text { text: "システム設定"; font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; color: Theme.color.onSurfaceMuted }
                                }
                                MouseArea {
                                    id: mSetM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        launcherWindow.closeLauncher();
                                        if (launcherWindow.shellState) launcherWindow.shellState.openSettingsPage(launcherWindow.screen, mSetRow.modelData.page);
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        visible: launcherWindow.allAppsMode && searchInput.text.trim().length === 0
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        Layout.rightMargin: 8
                        Text {
                            text: "すべて"
                            font.family: Theme.font.ui
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            color: Theme.color.onSurface
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            implicitWidth: backRow.implicitWidth + 18
                            implicitHeight: 26
                            radius: Theme.shape.controlRadius
                            color: backBtnMouse.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                            border.width: 1
                            border.color: Theme.color.outlineVariant
                            Row {
                                id: backRow
                                anchors.centerIn: parent
                                spacing: 5
                                FluentIcon { anchors.verticalCenter: parent.verticalCenter; implicitWidth: 11; implicitHeight: 11; name: "chevron-left"; tint: Theme.color.onSurface }
                                Text { text: "戻る"; font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface }
                            }
                            MouseArea {
                                id: backBtnMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: launcherWindow.allAppsMode = false
                            }
                        }
                    }

                    ListView {
                        id: appList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 2
                        model: launcherWindow.commandPicker ? launcherWindow.commandResults
                            : launcherWindow.emojiMode ? (launcherWindow.toolResult.emoji || []) : appListModel
                        currentIndex: 0
                        onCountChanged: if (count && currentIndex < 0) currentIndex = 0

                        delegate: Rectangle {
                            id: appRow
                            required property var model
                            required property var modelData
                            required property int index

                            readonly property var appEntry: launcherWindow.emojiMode ? null : (model.entry || modelData)
                            readonly property bool selected: appList.currentIndex === index

                            width: appList.width
                            height: 42
                            radius: Theme.shape.controlRadius
                            color: selected ? Theme.color.surfaceActive : (appMouse.containsMouse ? Theme.color.surfaceHover : "transparent")

                            // WinUI 3 Left Selection Pill
                            Rectangle {
                                visible: appRow.selected
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter; leftMargin: 2 }
                                width: 3; height: 16; radius: 1.5
                                color: Theme.color.primary
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 12

                                IconImage {
                                    visible: !launcherWindow.emojiMode && !!appRow.appEntry
                                    source: visible ? Quickshell.iconPath(appRow.appEntry.icon, "application-x-executable") : ""
                                    implicitSize: 22
                                }
                                Text {
                                    visible: launcherWindow.emojiMode
                                    text: visible ? (appRow.modelData ? appRow.modelData[0] : "") : ""
                                    font.family: Theme.font.emoji
                                    font.pixelSize: 22
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        Layout.fillWidth: true
                                        text: launcherWindow.commandPicker && appRow.modelData ? appRow.modelData.join("  ·  ")
                                            : launcherWindow.emojiMode ? (appRow.modelData ? appRow.modelData[1] : "") : (appRow.appEntry ? appRow.appEntry.name : "")
                                        font.family: Theme.font.ui
                                        font.pixelSize: 13
                                        color: Theme.color.onSurface
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        visible: !launcherWindow.emojiMode && !!appRow.appEntry && text.length > 0
                                        text: visible ? (appRow.appEntry.genericName || appRow.appEntry.comment || "") : ""
                                        font.family: Theme.font.ui
                                        font.pixelSize: 11
                                        color: Theme.color.onSurfaceMuted
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            TaskbarMenu {
                                id: appMenu
                                pinned: !launcherWindow.emojiMode && !!appRow.appEntry && launcherWindow.taskbarController && launcherWindow.taskbarController.isPinned(appRow.appEntry.id)
                                onToggleRequested: if (appRow.appEntry && launcherWindow.taskbarController) launcherWindow.taskbarController.togglePin(appRow.appEntry.id)
                            }

                            MouseArea {
                                id: appMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                cursorShape: Qt.PointingHandCursor
                                onEntered: appList.currentIndex = appRow.index
                                onClicked: function(event) {
                                    if (launcherWindow.commandPicker) {
                                        if (event.button === Qt.LeftButton) launcherWindow.completeCommand(appRow.index);
                                    } else if (launcherWindow.emojiMode) {
                                        if (event.button === Qt.LeftButton && appRow.modelData) launcherWindow.copyResult(appRow.modelData[0]);
                                    } else if (event.button === Qt.RightButton) {
                                        appMenu.popup();
                                    } else if (appRow.appEntry) {
                                        launcherWindow.launchEntry(appRow.appEntry);
                                    }
                                }
                            }
                        }

                        Text {
                            anchors { top: parent.top; topMargin: 24; left: parent.left; leftMargin: 12 }
                            visible: appList.count === 0
                            text: launcherWindow.webSearch ? "Enter キーで Web を検索" : "一致するアプリは見つかりません"
                            font.family: Theme.font.ui
                            font.pixelSize: 13
                            color: Theme.color.onSurfaceMuted
                        }
                    }
                }

                // SLASH TOOL RESULT CARD (/calc, /time, /color, /qr, /weather)
                Rectangle {
                    visible: !!launcherWindow.mode && !launcherWindow.emojiMode
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Theme.shape.cardRadius
                    color: Theme.color.surfaceCard
                    border.width: 1
                    border.color: Theme.color.outlineVariant

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 20
                        spacing: 12

                        Image {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 200
                            Layout.preferredHeight: 200
                            visible: !!launcherWindow.toolResult.image
                            source: launcherWindow.toolResult.image || ""
                            fillMode: Image.PreserveAspectFit
                            smooth: false
                        }
                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 44
                            radius: Theme.shape.controlRadius
                            visible: !!launcherWindow.toolResult.color
                            color: launcherWindow.toolResult.color || "transparent"
                        }
                        Text {
                            Layout.fillWidth: true
                            text: toolProcess.running ? "計算中..." : (launcherWindow.toolResult.error
                                || launcherWindow.toolResult.text || launcherWindow.hints[launcherWindow.mode] || "")
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            font.family: Theme.font.ui
                            color: launcherWindow.toolResult.error ? Theme.color.error : Theme.color.onSurface
                            font.pixelSize: 16
                            font.weight: Font.Medium
                        }
                        Item { Layout.fillHeight: true }
                    }
                }
            }

            // Windows 11 Start Menu Bottom Slab (64px; hidden in Search mode like real Windows 11)
            Rectangle {
                visible: !launcherWindow.searchMode
                Layout.fillWidth: true
                Layout.preferredHeight: 64
                color: Theme.color.surfaceFooter

                Rectangle {
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 1
                    color: Theme.color.outlineVariant
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 48
                    anchors.rightMargin: 48
                    spacing: 8

                    // User Account Button
                    Rectangle {
                        implicitWidth: userRow.implicitWidth + 18
                        implicitHeight: 42
                        radius: Theme.shape.controlRadius
                        color: userMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                        RowLayout {
                            id: userRow
                            anchors.centerIn: parent
                            spacing: 11

                            // Windows 11 Default User Avatar Circle
                            Rectangle {
                                width: 32; height: 32; radius: 16
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: "#4da3e8" }
                                    GradientStop { position: 1.0; color: "#1d5fa3" }
                                }
                                border.width: 1
                                border.color: "#38ffffff"
                                clip: true

                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 7; width: 10; height: 10; radius: 5
                                    color: "#e8f4ff"
                                }
                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 19; width: 19; height: 14; radius: 8
                                    color: "#e8f4ff"
                                }
                            }
                            Text {
                                text: launcherWindow.userName
                                font.family: Theme.font.ui
                                font.pixelSize: 12
                                color: Theme.color.onSurface
                            }
                        }

                        MouseArea {
                            id: userMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                launcherWindow.closeLauncher();
                                if (launcherWindow.shellState) launcherWindow.shellState.openSettings(launcherWindow.screen);
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Authentic Windows 11 Start Footer: Clean Power Button Only
                    Rectangle {
                        width: 40; height: 40; radius: Theme.shape.controlRadius
                        color: launcherWindow.powerPopupOpen ? Theme.color.surfaceActive : (powerBtnMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                        FluentIcon { anchors.centerIn: parent; implicitWidth: 17; implicitHeight: 17; name: "power"; tint: Theme.color.onSurface }
                        MouseArea {
                            id: powerBtnMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: launcherWindow.powerPopupOpen = !launcherWindow.powerPopupOpen
                        }
                    }
                }
            }
        }

        // Authentic Windows 11 Compact Power MenuFlyout (WinUI 3 vertical unfurl)
        Rectangle {
            readonly property real fullH: powerMenuCol.implicitHeight + 8
            visible: launcherWindow.powerPopupOpen || height > 4
            anchors {
                right: parent.right
                bottom: parent.bottom
                rightMargin: 28
                bottomMargin: 68
            }
            width: 184
            height: launcherWindow.powerPopupOpen ? fullH : 0
            clip: true
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceFlyout
            border.width: 1
            border.color: Theme.color.outline
            z: 20

            Behavior on height {
                NumberAnimation {
                    duration: launcherWindow.powerPopupOpen ? Theme.motion.menuEnter : Theme.motion.menuExit
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: launcherWindow.powerPopupOpen ? Theme.motion.enterCurve : Theme.motion.exitCurve
                }
            }

            ColumnLayout {
                id: powerMenuCol
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 4 }
                spacing: 2
                transform: Translate { y: launcherWindow.powerPopupOpen ? 0 : 10 }

                Repeater {
                    model: [
                        { id: "suspend", label: "スリープ", icon: "night-light" },
                        { id: "poweroff", label: "シャットダウン", icon: "power" },
                        { id: "reboot", label: "再起動", icon: "restart" },
                        { id: "logout", label: "サインアウト", icon: "signout" }
                    ]
                    delegate: Rectangle {
                        id: pItem
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: Theme.shape.controlRadius
                        color: pMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                            FluentIcon { implicitWidth: 16; implicitHeight: 16; name: pItem.modelData.icon; tint: Theme.color.onSurface }
                            Text { text: pItem.modelData.label; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                        }

                        MouseArea {
                            id: pMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: launcherWindow.runPowerAction(pItem.modelData.id)
                        }
                    }
                }
            }
        }
    }
}
