import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtCore
import "Theme.js" as Theme

Window {
    id: root
    property var shellState: null
    readonly property string uiFont: Theme.font.ui
    property string settingsQuery: ""

    // Live audio state passed from shell.qml
    property int volumePercent: 0
    property bool volumeMuted: false
    property bool volumeAvailable: false

    // Shared dotfiles/shell settings (persisted in dashboard.ini — single source of truth)
    property alias weatherCity: saved.weatherCity
    property alias wallpaper: saved.wallpaper
    property alias wallpaperMuted: saved.wallpaperMuted
    property alias wallpaperFps: saved.wallpaperFps
    property var resolvedWallpaper: ({ kind: "none", source: "", preview: "", title: "", project: "", manifest: null })
    readonly property string wallpaperPreview: (resolvedWallpaper && resolvedWallpaper.preview)
        ? resolvedWallpaper.preview
        : (resolvedWallpaper && resolvedWallpaper.kind === "image" ? resolvedWallpaper.source : "")
    property alias desktopClock: saved.desktopClock
    property alias desktopIcons: saved.desktopIcons
    property alias showTray: saved.showTray
    property alias showTaskbar: saved.showTaskbar
    property alias taskbarCurrentMonitorOnly: saved.taskbarCurrentMonitorOnly
    property alias paletteMode: saved.paletteMode
    property alias islandDisplay: saved.islandDisplay
    property alias islandPlugin: saved.islandPlugin
    property alias quotaInterval: saved.quotaInterval
    property alias quotaProvider: saved.quotaProvider
    property alias earthquakeInterval: saved.earthquakeInterval
    property alias superKeyAction: saved.superKeyAction
    property alias imeCenterOsd: saved.imeCenterOsd
    property alias page: persisted.page

    property string pendingPaletteMode: ""
    property string pendingPaletteSeed: ""
    property bool paletteQueued: false
    property bool paletteFailed: false

    // System Settings states
    property string wifiStatus: ""
    property string wifiError: ""
    property var wifiProfiles: []
    property string bluetoothStatus: ""
    property var bluetoothDevices: []
    property var connectedBluetooth: []
    property string bluetoothError: ""
    property int brightness: -1
    property int pendingBrightness: -1

    readonly property bool bluetoothPowered: /Powered:\s+yes/.test(bluetoothStatus)
    readonly property bool isCompact: width < 720
    readonly property int safePage: Math.max(0, Math.min(5, root.page))
    readonly property var searchCatalog: [
        { label: "サウンド・音量・音量ミキサー", page: 0, kw: "sound audio volume mixer サウンド 音量 ミキサー" },
        { label: "ディスプレイ・明るさ・夜間モード", page: 0, kw: "display brightness night light ディスプレイ 明るさ 夜間" },
        { label: "通知・応答不可・スリープ防止", page: 0, kw: "notification dnd focus caffeine sleep 通知 応答不可 スリープ" },
        { label: "クリップボード・ファイル置き場設定", page: 0, kw: "clipboard drop shelf capture クリップボード ファイル置き場" },
        { label: "タスク マネージャー・イベント ログ・更新", page: 0, kw: "task manager log update タスク マネージャー ログ 更新" },
        { label: "Bluetooth デバイス", page: 1, kw: "bluetooth device pair ブルートゥース デバイス" },
        { label: "Stream Deck MK.2 キー設定", page: 1, kw: "stream deck button brightness key ストリームデック" },
        { label: "Wi-Fi・ネットワークとインターネット", page: 2, kw: "wifi network internet ethernet ネットワーク インターネット" },
        { label: "背景・壁紙・Wallpaper Engine", page: 3, kw: "wallpaper background engine video fps 壁紙 背景" },
        { label: "タスクバー・デスクトップ・天気の地域", page: 3, kw: "taskbar desktop icon clock tray weather city タスクバー デスクトップ 時計 天気" },
        { label: "日本語 MS-IME (fcitx5)・時刻と言語", page: 4, kw: "ime fcitx5 japanese language time osd 入力 日本語 言語 時刻" },
        { label: "バージョン情報・PC の仕様", page: 5, kw: "about version spec cpu gpu memory バージョン 情報 スペック" }
    ]
    readonly property var filteredSearchCatalog: {
        const q = settingsQuery.trim().toLowerCase();
        if (!q) return [];
        return searchCatalog.filter(it => it.label.toLowerCase().includes(q) || it.kw.toLowerCase().includes(q));
    }

    readonly property var parsedWifiNetworks: {
        if (!wifiStatus) return [];
        const bySsid = new Map();
        for (const raw of wifiStatus.split("\n")) {
            if (!raw.trim()) continue;
            const parts = raw.replace(/\\:/g, "\u0000").split(":").map(s => s.replace(/\u0000/g, ":"));
            if (parts.length < 4) continue;
            const inUse = parts[0].trim() === "*";
            const ssid = parts[1].trim();
            const signal = Number(parts[2]) || 0;
            const security = parts.slice(3).join(":").trim();
            if (!ssid) continue;
            const existing = bySsid.get(ssid);
            if (!existing || inUse || (!existing.inUse && signal > existing.signal)) {
                bySsid.set(ssid, { inUse, ssid, signal, security });
            }
        }
        return Array.from(bySsid.values()).sort((a, b) => {
            if (a.inUse !== b.inUse) return a.inUse ? -1 : 1;
            return b.signal - a.signal;
        });
    }

    function isBluetoothConnected(address) {
        return connectedBluetooth.some(item => item.address.toLowerCase() === address.toLowerCase());
    }

    function connectToSsid(ssid) {
        wifiError = "";
        const savedProf = wifiProfiles.find(item => item[2] === ssid);
        if (savedProf) {
            connectWifi.uuid = savedProf[1];
            connectWifi.running = true;
        } else {
            Quickshell.execDetached(["kitty", "--hold", "--title", "Join Wi-Fi",
                "nmcli", "--ask", "device", "wifi", "connect", ssid]);
        }
    }

    function requestBrightness(percent) {
        const clamped = Math.max(1, Math.min(100, Math.round(percent)));
        brightness = clamped;
        pendingBrightness = clamped;
        brightnessDebounce.restart();
    }

    function refreshCurrentPage() {
        if (safePage === 0) {
            if (!readBrightness.running) readBrightness.running = true;
        } else if (safePage === 1) {
            if (!bluetooth.running) bluetooth.running = true;
            if (!pairedDevices.running) pairedDevices.running = true;
            if (!connectedDevices.running) connectedDevices.running = true;
        } else if (safePage === 2) {
            if (!wifiScan.running) wifiScan.running = true;
            if (!savedWifi.running) savedWifi.running = true;
        }
    }

    Component.onCompleted: {
        if (saved.paletteColors) LivePalette.apply(saved.paletteColors);
        if (saved.paletteMode !== "auto" || !root.wallpaper) root.applyPalette(saved.paletteMode);
        if (persisted.page > 5) persisted.page = 0;
        Qt.callLater(root.resolveWallpaper);
    }

    // ── Shared dotfiles helpers (used by Quick Tools) ────────────────────────
    property string pickerKind: ""
    property string pickerError: ""
    readonly property bool pickingFile: filePicker.running
    function chooseFile(kind) {
        if (filePicker.running) return;
        pickerError = "";
        pickerKind = kind;
        filePicker.command = ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/portal-file-picker.py", kind];
        filePicker.running = true;
    }

    Process {
        id: filePicker
        stdout: StdioCollector {
            onStreamFinished: {
                const uri = this.text.trim();
                if (!uri.startsWith("file://")) return;
                if (root.pickerKind === "wallpaper") root.setWallpaper(uri);
                else if (root.pickerKind === "plugin") {
                    saved.islandPlugin = uri;
                    saved.islandDisplay = "custom";
                    saved.sync();
                }
            }
        }
        onExited: function(exitCode) {
            if (exitCode !== 0) root.pickerError = "File selection was cancelled or failed.";
        }
    }

    property var citySuggestions: []
    property bool searchingCities: false
    function searchCity(query) {
        if (!query || query.trim().length < 2) {
            citySuggestions = [];
            searchingCities = false;
            return;
        }
        citySearchProcess.command = ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/city-search.py", query.trim()];
        citySearchProcess.running = true;
        searchingCities = true;
    }

    Process {
        id: citySearchProcess
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.citySuggestions = JSON.parse(this.text.trim()); }
                catch (_) { root.citySuggestions = []; }
                root.searchingCities = false;
            }
        }
        onExited: root.searchingCities = false
    }

    function runPalette() {
        paletteQueued = false;
        paletteProcess.command = ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/apply-palette.py", pendingPaletteMode, pendingPaletteSeed, "--sync-desktop"];
        paletteProcess.running = true;
    }

    IpcHandler {
        target: "palette"
        function status(): string { return saved.paletteMode + "|" + LivePalette.color.primary + "|" + saved.value("paletteMode", "?"); }
        function select(mode: string): void {
            if (["auto", "pink", "blue", "green"].includes(mode)) root.applyPalette(mode);
        }
    }

    function applyPalette(mode) {
        saved.paletteMode = mode;
        saved.setValue("paletteMode", mode);
        saved.sync();
        let seed = "#ffb0ca";
        let bestScore = -1;
        for (const c of wallpaperColors.colors) {
            const high = Math.max(c.r, c.g, c.b);
            const low = Math.min(c.r, c.g, c.b);
            const score = (high - low) * (1 - Math.abs((high + low) / 2 - 0.5));
            if (score > bestScore) { bestScore = score; seed = c.toString(); }
        }
        pendingPaletteMode = mode;
        pendingPaletteSeed = seed;
        paletteQueued = true;
        if (!paletteProcess.running) runPalette();
    }

    Process {
        id: paletteProcess
        property string resultText: ""
        stdout: StdioCollector { onStreamFinished: paletteProcess.resultText = this.text.trim() }
        stderr: StdioCollector { onStreamFinished: if (this.text.trim()) console.warn("Could not generate palette: " + this.text.trim()) }
        onExited: function(exitCode) {
            if (!root.paletteQueued) {
                root.paletteFailed = exitCode !== 0 || !LivePalette.apply(resultText);
                if (!root.paletteFailed) {
                    saved.paletteColors = resultText;
                    saved.setValue("paletteColors", resultText);
                    saved.sync();
                }
            }
            resultText = "";
            if (root.paletteQueued) Qt.callLater(root.runPalette);
        }
    }

    property string pendingWallpaperTarget: ""
    property bool wallpaperQueued: false
    function resolveWallpaper() {
        const target = saved.wallpaper || "";
        if (!target) {
            resolvedWallpaper = { kind: "none", source: "", preview: "", title: "", project: "", manifest: null };
            return;
        }
        const low = target.toLowerCase();
        // Fast-path for plain static images
        if (/\.(png|jpe?g|webp|bmp|gif)$/.test(low)) {
            resolvedWallpaper = { kind: "image", source: target, preview: target, title: "", project: "", manifest: null };
            return;
        }
        pendingWallpaperTarget = target;
        wallpaperQueued = true;
        if (!wallpaperResolver.running) runWallpaperResolver();
    }
    function runWallpaperResolver() {
        wallpaperQueued = false;
        wallpaperResolver.command = ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/we-helper.py", "prepare", pendingWallpaperTarget];
        wallpaperResolver.running = true;
    }
    Process {
        id: wallpaperResolver
        property string resultText: ""
        stdout: StdioCollector { onStreamFinished: wallpaperResolver.resultText = this.text.trim() }
        stderr: StdioCollector { onStreamFinished: if (this.text.trim()) console.warn("[we-helper]", this.text.trim()) }
        onExited: {
            if (!root.wallpaperQueued && resultText) {
                try {
                    const parsed = JSON.parse(resultText);
                    root.resolvedWallpaper = parsed;
                } catch (e) {
                    console.warn("[we-helper] JSON parse error:", e);
                }
            }
            resultText = "";
            if (root.wallpaperQueued) Qt.callLater(root.runWallpaperResolver);
        }
    }

    function setWallpaper(path) {
        saved.wallpaper = path;
        saved.setValue("wallpaper", path);
        saved.sync();
        resolveWallpaper();
    }
    function setWallpaperMuted(muted) {
        saved.wallpaperMuted = muted;
        saved.setValue("wallpaperMuted", muted);
        saved.sync();
    }
    function setWallpaperFps(fps) {
        const v = Math.max(10, Math.min(120, Number(fps) || 30));
        saved.wallpaperFps = v;
        saved.setValue("wallpaperFps", v);
        saved.sync();
    }
    function setWeatherCity(city) { saved.weatherCity = city; saved.setValue("weatherCity", city); saved.sync(); }
    function setIslandDisplay(mode) { saved.islandDisplay = mode; saved.setValue("islandDisplay", mode); saved.sync(); }
    function setQuotaInterval(seconds) { saved.quotaInterval = seconds; saved.setValue("quotaInterval", seconds); saved.sync(); }
    function setQuotaProvider(providerId) { saved.quotaProvider = providerId; saved.setValue("quotaProvider", providerId); saved.sync(); }
    function setEarthquakeInterval(seconds) { saved.earthquakeInterval = seconds; saved.setValue("earthquakeInterval", seconds); saved.sync(); }
    function setSuperKeyAction(mode) { saved.superKeyAction = mode; saved.setValue("superKeyAction", mode); saved.sync(); }

    // ── System Settings processes ────────────────────────────────────────────
    Process {
        id: wifiScan
        command: ["nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "device", "wifi", "list", "--rescan", "auto"]
        stdout: StdioCollector { onStreamFinished: root.wifiStatus = text.trim() }
    }
    Process {
        id: savedWifi
        command: ["nmcli", "-t", "--escape", "no", "-f", "UUID,TYPE,NAME", "connection", "show"]
        stdout: StdioCollector {
            onStreamFinished: root.wifiProfiles = text.split("\n").map(line =>
                line.match(/^([a-f0-9-]{36}):(?:802-11-wireless|wifi):(.+)$/i)).filter(Boolean)
        }
    }
    Process {
        id: connectWifi
        property string uuid: ""
        command: ["nmcli", "--wait", "20", "connection", "up", "uuid", uuid]
        onExited: code => {
            root.wifiError = code === 0 ? "" : "Could not connect. Check the saved profile in Connections.";
            wifiScan.running = true;
        }
    }
    Process {
        id: bluetooth
        command: ["bluetoothctl", "show"]
        stdout: StdioCollector { onStreamFinished: root.bluetoothStatus = text.trim() }
    }
    Process {
        id: pairedDevices
        command: ["bluetoothctl", "devices", "Paired"]
        stdout: StdioCollector {
            onStreamFinished: root.bluetoothDevices = text.split("\n").map(line =>
                line.match(/^Device ([0-9a-f:]{17}) (.+)$/i)).filter(Boolean)
        }
    }
    Process {
        id: connectedDevices
        command: ["bluetoothctl", "devices", "Connected"]
        stdout: StdioCollector {
            onStreamFinished: root.connectedBluetooth = text.split("\n").map(line => {
                const m = line.match(/^Device ([0-9a-f:]{17}) (.+)$/i);
                return m ? { address: m[1], name: m[2] } : null;
            }).filter(Boolean)
        }
    }
    Process {
        id: bluetoothPower
        property bool enable: false
        command: ["bluetoothctl", "power", enable ? "on" : "off"]
        onExited: { bluetooth.running = true; connectedDevices.running = true; }
    }
    Process {
        id: connectBluetooth
        property string address: ""
        property string action: "connect"
        command: ["timeout", "20s", "bluetoothctl", action, address]
        onExited: code => {
            root.bluetoothError = code === 0 ? "" : "Could not " + action + " the selected device.";
            connectedDevices.running = true;
        }
    }
    Process {
        id: readBrightness
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/monitor-brightness.py", root.screen?.name ?? "", "read"]
        stdout: StdioCollector {
            onStreamFinished: {
                const match = text.trim().match(/^(\d+)$/);
                root.brightness = match ? Number(match[1]) : -1;
            }
        }
        onExited: code => { if (code !== 0) root.brightness = -1; }
    }
    Timer {
        id: brightnessDebounce
        interval: 180
        onTriggered: {
            if (root.pendingBrightness < 0) return;
            setBrightness.step = "set";
            setBrightness.targetValue = String(root.pendingBrightness);
            setBrightness.running = true;
        }
    }
    Process {
        id: setBrightness
        property string step: ""
        property string targetValue: ""
        command: step === "set"
            ? ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/monitor-brightness.py", root.screen?.name ?? "", "set", targetValue]
            : ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/monitor-brightness.py", root.screen?.name ?? "", step]
        onExited: readBrightness.running = true
    }

    property int lastPage: 0
    property int pageDirection: 1
    onPageChanged: {
        pageDirection = safePage >= lastPage ? 1 : -1;
        lastPage = safePage;
        pageAnim.restart();
        if (visible) refreshCurrentPage();
    }

    ParallelAnimation {
        id: pageAnim
        NumberAnimation { target: pageContent; property: "opacity"; from: 0.0; to: 1; duration: 150; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.enterCurve }
        NumberAnimation { target: pageContent; property: "y"; from: 26; to: 0; duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.enterCurve }
    }

    PersistentProperties {
        id: persisted
        reloadableId: "settingsWindowState"
        property int page: 0
    }

    function open(targetScreen) {
        const target = targetScreen && Array.from(Qt.application.screens).find(display => display.name === targetScreen.name);
        if (target && screen !== target) screen = target;
        show();
        requestActivate();
        refreshCurrentPage();
    }

    IpcHandler {
        target: "settings"
        function open(): void { root.open(null); }
        function openPage(pageIndex: int): void {
            root.page = Math.max(0, Math.min(5, pageIndex));
            root.open(null);
        }
        function togglePage(pageIndex: int): void {
            const idx = Math.max(0, Math.min(5, pageIndex));
            if (root.visible && root.page === idx) {
                root.close();
            } else {
                root.page = idx;
                root.open(null);
            }
        }
        function close(): void { root.close(); }
    }

    Settings {
        id: saved
        location: "file://" + Quickshell.env("HOME") + "/.config/quickshell/main/dashboard.ini"
        category: "Dashboard"
        property string weatherCity: ""
        property string wallpaper: ""
        property bool wallpaperMuted: true
        property int wallpaperFps: 30
        property bool desktopClock: false
        property bool desktopIcons: true
        property bool showTray: true
        property bool showTaskbar: true
        property bool taskbarCurrentMonitorOnly: false
        property string paletteMode: "pink"
        property string paletteColors: ""
        property string islandDisplay: "music"
        property string islandPlugin: ""
        property int quotaInterval: 60
        property string quotaProvider: "auto"
        property int earthquakeInterval: 0
        property string superKeyAction: "overview"
        property bool imeCenterOsd: false
    }

    ColorQuantizer {
        id: wallpaperColors
        source: root.wallpaperPreview
        depth: 3
        rescaleSize: 64
        onColorsChanged: if (saved.paletteMode === "auto" && root.wallpaperPreview && colors.length) root.applyPalette("auto")
    }
    onWallpaperChanged: {
        resolveWallpaper();
        if (saved.paletteMode === "auto" && !wallpaper) applyPalette("auto");
    }

    visible: false
    title: "設定"
    width: 1020
    height: 680
    minimumWidth: 560
    minimumHeight: 460
    color: Theme.color.surfaceSolid

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Authentic Windows 11 App Titlebar (Back arrow + Settings icon + "設定" + Win11 Caption Buttons ─ □ ×)
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            color: Theme.color.surfaceMicaAlt

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                spacing: 6

                Rectangle {
                    width: 30; height: 28; radius: Theme.shape.controlRadius
                    color: titleBackM.containsMouse ? Theme.color.surfaceHover : "transparent"
                    FluentIcon { anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13; name: "chevron-left"; tint: Theme.color.onSurfaceVariant }
                    MouseArea { id: titleBackM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.page = Math.max(0, root.safePage - 1) }
                }

                FluentIcon { implicitWidth: 15; implicitHeight: 15; name: "settings"; tint: Theme.color.primary }
                Text {
                    text: "設定"
                    font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface
                }

                Item { Layout.fillWidth: true }

                // Windows 11 Caption Buttons (Minimize, Maximize, Close)
                Row {
                    Layout.fillHeight: true
                    spacing: 0

                    Rectangle {
                        width: 46; height: parent.height
                        color: minCapM.containsMouse ? Theme.color.surfaceHover : "transparent"
                        FluentIcon { anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13; name: "minimize"; tint: Theme.color.onSurface }
                        MouseArea { id: minCapM; anchors.fill: parent; hoverEnabled: true; onClicked: root.showMinimized() }
                    }
                    Rectangle {
                        width: 46; height: parent.height
                        color: maxCapM.containsMouse ? Theme.color.surfaceHover : "transparent"
                        FluentIcon { anchors.centerIn: parent; implicitWidth: 12; implicitHeight: 12; name: "maximize"; tint: Theme.color.onSurface }
                        MouseArea {
                            id: maxCapM; anchors.fill: parent; hoverEnabled: true
                            onClicked: root.visibility === Window.Maximized ? root.showNormal() : root.showMaximized()
                        }
                    }
                    Rectangle {
                        width: 46; height: parent.height
                        color: closeCapM.containsMouse ? Theme.color.errorFill : "transparent"
                        FluentIcon { anchors.centerIn: parent; implicitWidth: 12; implicitHeight: 12; name: "close"; tint: "#ffffff" }
                        MouseArea { id: closeCapM; anchors.fill: parent; hoverEnabled: true; onClicked: root.close() }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

        // ================= Sidebar (Authentic Windows 11 Settings NavigationView) =================
        Rectangle {
            Layout.preferredWidth: root.isCompact ? 64 : 280
            Layout.fillHeight: true
            color: Theme.color.surfaceMicaAlt

            Behavior on Layout.preferredWidth { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: root.isCompact ? 6 : 12
                anchors.rightMargin: root.isCompact ? 6 : 12
                anchors.topMargin: 16
                anchors.bottomMargin: 16
                spacing: 12

                // Windows 11 User Profile Account Header Card
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.isCompact ? 48 : 68
                    radius: Theme.shape.controlRadius
                    color: acctMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: root.isCompact ? 0 : 10
                        anchors.rightMargin: root.isCompact ? 0 : 10
                        spacing: 12

                        Rectangle {
                            Layout.alignment: root.isCompact ? Qt.AlignCenter : Qt.AlignVCenter
                            width: root.isCompact ? 34 : 46
                            height: root.isCompact ? 34 : 46
                            radius: width / 2
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#4da3e8" }
                                GradientStop { position: 1.0; color: "#1d5fa3" }
                            }
                            border.width: 1; border.color: "#38ffffff"
                            clip: true
                            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.22; width: parent.width * 0.32; height: width; radius: width / 2; color: "#e8f4ff" }
                            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.58; width: parent.width * 0.62; height: parent.height * 0.45; radius: width / 2; color: "#e8f4ff" }
                        }

                        ColumnLayout {
                            visible: !root.isCompact
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                text: Quickshell.env("USER") || "User"
                                font.family: Theme.font.ui
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                color: Theme.color.onSurface
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: "ローカル アカウント"
                                font.family: Theme.font.ui
                                font.pixelSize: 12
                                color: Theme.color.onSurfaceMuted
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }
                    MouseArea { id: acctMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.page = 5 }
                }

                // Authentic Live Windows 11 Settings Search Box (filters & jumps to any setting!)
                ColumnLayout {
                    visible: !root.isCompact
                    Layout.fillWidth: true
                    spacing: 4

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        radius: Theme.shape.controlRadius
                        color: "#292929"
                        border.width: 1
                        border.color: settingsSearchInput.activeFocus ? Theme.color.outlineStrong : Theme.color.outlineVariant

                        Rectangle {
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                            height: settingsSearchInput.activeFocus ? 2 : 1
                            color: settingsSearchInput.activeFocus ? Theme.color.primary : Theme.color.outlineStrong
                        }

                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 8
                            TextInput {
                                id: settingsSearchInput
                                Layout.fillWidth: true
                                text: root.settingsQuery
                                onTextChanged: root.settingsQuery = text
                                font.family: Theme.font.ui
                                font.pixelSize: 13
                                color: Theme.color.onSurface
                                verticalAlignment: TextInput.AlignVCenter
                                clip: true
                                Keys.onEscapePressed: { text = ""; focus = false; }
                                Text {
                                    anchors.fill: parent; verticalAlignment: TextInput.AlignVCenter
                                    text: "設定の検索"
                                    font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurfaceMuted
                                    visible: parent.text.length === 0
                                }
                            }
                            FluentIcon { implicitWidth: 14; implicitHeight: 14; name: "search"; tint: Theme.color.onSurfaceVariant }
                        }
                    }

                    Rectangle {
                        visible: root.filteredSearchCatalog.length > 0
                        Layout.fillWidth: true
                        implicitHeight: sResCol.implicitHeight + 8
                        radius: Theme.shape.controlRadius
                        color: "#2b2b2b"
                        border.width: 1
                        border.color: Theme.color.outline

                        ColumnLayout {
                            id: sResCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 }
                            spacing: 2
                            Repeater {
                                model: root.filteredSearchCatalog.slice(0, 6)
                                delegate: Rectangle {
                                    id: sHit
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: 30
                                    radius: Theme.shape.controlRadius
                                    color: sHitM.containsMouse ? Theme.color.surfaceHover : "transparent"
                                    Text {
                                        anchors { verticalCenter: parent.verticalCenter; left: parent.left; right: parent.right; leftMargin: 8; rightMargin: 8 }
                                        text: sHit.modelData.label
                                        font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface; elide: Text.ElideRight
                                    }
                                    MouseArea {
                                        id: sHitM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: { root.page = sHit.modelData.page; settingsSearchInput.text = ""; }
                                    }
                                }
                            }
                        }
                    }
                }

                // NavigationView Items with WinUI 3 3px Left Accent Indicator Bar (Authentic Win11 Order!)
                Column {
                    id: navCol
                    Layout.fillWidth: true
                    spacing: 3

                    Repeater {
                        id: navRepeater
                        model: [
                            { name: "システム", icon: "display" },
                            { name: "Bluetooth とデバイス", icon: "bluetooth" },
                            { name: "ネットワークとインターネット", icon: "wifi-4" },
                            { name: "個人用設定", icon: "personalize" },
                            { name: "時刻と言語", icon: "timer" },
                            { name: "バージョン情報", icon: "info" }
                        ]
                        delegate: Rectangle {
                            id: nav
                            required property int index
                            required property var modelData
                            readonly property bool selected: root.safePage === nav.index
                            width: navCol.width
                            height: 38
                            radius: Theme.shape.controlRadius
                            color: selected
                                ? Theme.color.surfaceHover
                                : (navMouse.containsMouse ? "#0bffffff" : "transparent")
                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                            // Signature Windows 11 NavigationView 3px Left Accent Bar
                            Rectangle {
                                visible: nav.selected
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                width: 3
                                height: 16
                                radius: 1.5
                                color: Theme.color.primary
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: root.isCompact ? 0 : 14
                                anchors.rightMargin: root.isCompact ? 0 : 12
                                spacing: 14

                                FluentIcon {
                                    Layout.alignment: root.isCompact ? Qt.AlignCenter : Qt.AlignVCenter
                                    implicitWidth: 16
                                    implicitHeight: 16
                                    name: nav.modelData.icon
                                    tint: nav.selected ? Theme.color.primary : Theme.color.onSurface
                                }

                                Text {
                                    visible: !root.isCompact
                                    Layout.fillWidth: true
                                    font.family: Theme.font.ui
                                    text: nav.modelData.name
                                    color: Theme.color.onSurface
                                    font.pixelSize: 14
                                    font.weight: nav.selected ? Font.Medium : Font.Normal
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.page = nav.index
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }
            }

            Rectangle {
                anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                width: 1; color: Theme.color.outlineVariant
            }
        }

        // ================= Detail Content Area =================
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Flickable {
                id: pageScroll
                anchors.fill: parent
                clip: true
                contentHeight: pageContent.implicitHeight + 64
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { active: true; policy: ScrollBar.AsNeeded }

                Connections {
                    target: root
                    function onPageChanged() { pageScroll.contentY = 0; }
                }

                ColumnLayout {
                    id: pageContent
                    readonly property real maxW: Math.min(760, pageScroll.width - (root.isCompact ? 32 : 64))
                    x: Math.round((pageScroll.width - maxW) / 2)
                    y: 0
                    width: maxW
                    spacing: 20

                    Item { height: root.isCompact ? 12 : 20 }

                    // Windows 11 Settings Page Title
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                            font.family: Theme.font.ui
                            text: ["システム", "Bluetooth とデバイス", "ネットワークとインターネット", "個人用設定", "時刻と言語", "バージョン情報"][root.safePage]
                            color: Theme.color.onSurface
                            font.pixelSize: root.isCompact ? 24 : Theme.type.title
                            font.weight: Font.DemiBold
                        }
                        Text {
                            font.family: Theme.font.ui
                            Layout.fillWidth: true
                            text: [
                                "サウンド、ディスプレイ、通知、電源、クリップボードとシステム管理",
                                "Bluetooth デバイス、Stream Deck MK.2 のキー割り当てと輝度",
                                "Wi-Fi ネットワーク、保存済みプロファイル、接続設定",
                                "背景・Wallpaper Engine、タスクバー、デスクトップ、天気の地域",
                                "日本語 MS-IME (fcitx5)、時刻・言語とバックグラウンド更新",
                                "デバイスの仕様、ハードウェア、OS のバージョン情報"
                            ][root.safePage]
                            color: Theme.color.onSurfaceMuted
                            font.pixelSize: 13
                            wrapMode: Text.Wrap
                        }
                    }

                    // ================= PAGE 2: NETWORK & INTERNET =================
                    ColumnLayout {
                        visible: root.safePage === 2
                        Layout.fillWidth: true
                        spacing: 18

                        // Quick Join & Actions Card
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3

                            Rectangle {
                                Layout.fillWidth: true
                                radius: Theme.shape.controlRadius
                                color: Theme.color.surfaceCard
                                border.width: 1
                                border.color: Theme.color.outlineVariant
                                implicitHeight: joinRow.implicitHeight + 24

                                RowLayout {
                                    id: joinRow
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 16; rightMargin: 16 }
                                    spacing: 10

                                    TextField {
                                        id: newSsid
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 34
                                        font.family: Theme.font.ui
                                        font.pixelSize: 13
                                        placeholderText: "SSID を入力してネットワークに接続"
                                        color: Theme.color.onSurface
                                        placeholderTextColor: Theme.color.onSurfaceMuted
                                        leftPadding: 12
                                        background: Rectangle {
                                            radius: Theme.shape.controlRadius
                                            color: "#1c1c1c"
                                            border.width: 1
                                            border.color: newSsid.activeFocus ? Theme.color.outlineStrong : Theme.color.outlineVariant
                                            Rectangle {
                                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                                height: newSsid.activeFocus ? 2 : 1
                                                color: newSsid.activeFocus ? Theme.color.primary : Theme.color.outline
                                            }
                                        }
                                    }

                                    SettingsActionButton {
                                        text: "接続"
                                        primary: true
                                        enabled: newSsid.text.length > 0 && !newSsid.text.startsWith("-") && !connectWifi.running
                                        onClicked: root.connectToSsid(newSsid.text)
                                    }
                                }
                            }

                            SettingsCard {
                                Layout.fillWidth: true
                                position: "middle"
                                fontFamily: Theme.font.ui
                                iconName: "view-refresh-symbolic"
                                title: wifiScan.running ? "ネットワークをスキャン中..." : "Wi-Fi ネットワークをスキャン"
                                subtitle: "近くのアクセス ポイントと保存済みプロファイルを更新"
                                busy: wifiScan.running
                                showChevron: true
                                onClicked: { wifiScan.running = true; savedWifi.running = true; }
                            }

                            SettingsCard {
                                Layout.fillWidth: true
                                position: "bottom"
                                fontFamily: Theme.font.ui
                                iconName: "preferences-system-network-symbolic"
                                title: "ネットワークの詳細設定"
                                subtitle: "VPN、イーサネット、NetworkManager プロファイルを管理"
                                showChevron: true
                                onClicked: Quickshell.execDetached(["nm-connection-editor"])
                            }
                        }

                        Text {
                            visible: !!root.wifiError
                            Layout.fillWidth: true
                            text: root.wifiError
                            color: LivePalette.color.error
                            font.family: root.uiFont
                            font.pixelSize: 13
                            wrapMode: Text.Wrap
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                Layout.leftMargin: 2
                                text: "利用可能なネットワーク"
                                font.family: Theme.font.ui
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: Theme.color.onSurface
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 3

                                Repeater {
                                    model: root.parsedWifiNetworks
                                    delegate: SettingsCard {
                                        required property var modelData
                                        required property int index
                                        readonly property int totalCount: root.parsedWifiNetworks.length
                                        Layout.fillWidth: true
                                        fontFamily: root.uiFont
                                        position: totalCount === 1 ? "single"
                                            : index === 0 ? "top"
                                            : index === totalCount - 1 ? "bottom" : "middle"
                                        iconName: modelData.signal >= 65 ? "network-wireless-signal-excellent-symbolic"
                                                : modelData.signal >= 40 ? "network-wireless-signal-good-symbolic"
                                                : "network-wireless-signal-weak-symbolic"
                                        title: modelData.ssid
                                        subtitle: (modelData.security || "オープン") + " · 電波強度 " + modelData.signal + "%"
                                        badge: modelData.inUse ? "接続済み" : ""
                                        showChevron: !modelData.inUse
                                        active: modelData.inUse
                                        busy: connectWifi.running
                                        onClicked: if (!modelData.inUse) root.connectToSsid(modelData.ssid)
                                    }
                                }
                            }

                            Text {
                                visible: root.parsedWifiNetworks.length === 0
                                Layout.leftMargin: 2
                                text: wifiScan.running ? "近くの Wi-Fi ネットワークを検索しています..." : "Wi-Fi ネットワークが見つかりません。"
                                font.family: Theme.font.ui
                                font.pixelSize: 13
                                color: Theme.color.onSurfaceMuted
                            }
                        }
                    }

                    // ================= PAGE 1: BLUETOOTH =================
                    ColumnLayout {
                        visible: root.safePage === 1
                        Layout.fillWidth: true
                        spacing: 18

                        // Windows 11 Bluetooth Master Toggle Card
                        Rectangle {
                            id: btHero
                            Layout.fillWidth: true
                            implicitHeight: 68
                            radius: Theme.shape.controlRadius
                            color: btHeroMouse.containsMouse ? Theme.color.surfaceCardHover : Theme.color.surfaceCard
                            border.width: 1
                            border.color: Theme.color.outlineVariant
                            opacity: (!!root.bluetoothStatus && !bluetooth.running && !bluetoothPower.running) ? 1.0 : 0.55
                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                            RowLayout {
                                anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                                spacing: 14

                                FluentIcon {
                                    implicitWidth: 19; implicitHeight: 19
                                    name: "bluetooth"
                                    tint: root.bluetoothPowered ? Theme.color.primary : Theme.color.onSurface
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Text {
                                        Layout.fillWidth: true
                                        text: "Bluetooth"
                                        font.family: Theme.font.ui
                                        font.pixelSize: 14
                                        color: Theme.color.onSurface
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: bluetooth.running ? "アダプターを確認中..."
                                            : !root.bluetoothStatus ? "Bluetooth アダプターが見つかりません"
                                            : root.bluetoothPowered ? "ペアリング済みデバイスから検出可能" : "オフ"
                                        font.family: Theme.font.ui
                                        font.pixelSize: 12
                                        color: Theme.color.onSurfaceMuted
                                        elide: Text.ElideRight
                                    }
                                }

                                Text {
                                    text: root.bluetoothPowered ? "オン" : "オフ"
                                    font.family: Theme.font.ui
                                    font.pixelSize: 14
                                    color: Theme.color.onSurface
                                }

                                // Authentic WinUI 3 40x20 ToggleSwitch
                                Rectangle {
                                    Layout.preferredWidth: 40; Layout.preferredHeight: 20; radius: 10
                                    color: root.bluetoothPowered ? Theme.color.primary : "transparent"
                                    border.width: root.bluetoothPowered ? 0 : 1
                                    border.color: "#9e9e9e"
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                    Rectangle {
                                        width: btHeroMouse.containsMouse ? 14 : 12
                                        height: width
                                        radius: width / 2
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: root.bluetoothPowered ? (parent.width - width - 4) : 4
                                        color: root.bluetoothPowered ? Theme.color.onPrimary : "#cccccc"
                                        Behavior on x { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
                                    }
                                }
                            }

                            MouseArea {
                                id: btHeroMouse
                                anchors.fill: parent
                                enabled: !!root.bluetoothStatus && !bluetooth.running && !bluetoothPower.running
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: {
                                    bluetoothPower.enable = !root.bluetoothPowered;
                                    bluetoothPower.running = true;
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            SettingsCard {
                                Layout.fillWidth: true
                                fontFamily: Theme.font.ui
                                iconName: "list-add-symbolic"
                                title: "デバイスの追加"
                                subtitle: "新しい Bluetooth デバイスをペアリング"
                                showChevron: true
                                onClicked: Quickshell.execDetached(["kitty", "--title", "Bluetooth ペアリング",
                                    "bluetoothctl", "--agent", "KeyboardDisplay"])
                            }

                            SettingsCard {
                                Layout.fillWidth: true
                                fontFamily: Theme.font.ui
                                iconName: "view-refresh-symbolic"
                                title: "デバイスの一覧を更新"
                                subtitle: "アダプター状態とペアリング済み周辺機器を再取得"
                                busy: bluetooth.running
                                showChevron: true
                                onClicked: { bluetooth.running = true; pairedDevices.running = true; connectedDevices.running = true; }
                            }
                        }

                        Text {
                            visible: !!root.bluetoothError
                            Layout.fillWidth: true
                            text: root.bluetoothError
                            color: Theme.color.error
                            font.family: Theme.font.ui
                            font.pixelSize: 12
                            wrapMode: Text.Wrap
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                Layout.leftMargin: 2
                                text: "ペアリング済みのデバイス"
                                font.family: Theme.font.ui
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: Theme.color.onSurface
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                Repeater {
                                    model: root.bluetoothDevices
                                    delegate: SettingsCard {
                                        required property var modelData
                                        required property int index
                                        readonly property bool isConnected: root.isBluetoothConnected(modelData[1])
                                        readonly property bool isWorking: connectBluetooth.running && connectBluetooth.address === modelData[1]
                                        Layout.fillWidth: true
                                        fontFamily: Theme.font.ui
                                        iconName: "bluetooth-active-symbolic"
                                        title: modelData[2]
                                        subtitle: isConnected ? "接続済み · クリックで切断" : modelData[1]
                                        badge: isWorking ? (connectBluetooth.action === "disconnect" ? "切断中..." : "接続中...")
                                             : isConnected ? "接続済み" : ""
                                        showChevron: !isConnected && !isWorking
                                        active: isConnected
                                        busy: connectBluetooth.running
                                        onClicked: {
                                            root.bluetoothError = "";
                                            connectBluetooth.address = modelData[1];
                                            connectBluetooth.action = isConnected ? "disconnect" : "connect";
                                            connectBluetooth.running = true;
                                        }
                                    }
                                }
                            }

                            Text {
                                visible: root.bluetoothDevices.length === 0
                                Layout.leftMargin: 2
                                text: "ペアリング済みのデバイスはありません。"
                                font.family: Theme.font.ui
                                font.pixelSize: 13
                                color: Theme.color.onSurfaceMuted
                            }
                        }

                        // Unified Stream Deck MK.2 Device Management (moved from SidebarTools into Settings!)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                Layout.leftMargin: 2
                                text: "Stream Deck MK.2"
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.type.bodyStrong
                                font.weight: Font.DemiBold
                                color: Theme.color.onSurface
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 540
                                radius: Theme.shape.cardRadius
                                color: Theme.color.surfaceCard
                                border.width: 1
                                border.color: Theme.color.outlineVariant
                                clip: true

                                Loader {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    active: root.visible && root.safePage === 1
                                    sourceComponent: StreamDeckPanel {
                                        shellState: root.shellState
                                        panelWidth: width
                                        hostScreen: root.screen
                                    }
                                }
                            }
                        }
                    }

                    // ================= PAGE 0: SYSTEM (Sound, Display, Focus, Drop Shelf, System Tools) =================
                    ColumnLayout {
                        visible: root.safePage === 0
                        Layout.fillWidth: true
                        spacing: 16

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                Layout.leftMargin: 2
                                text: "サウンド"
                                font.family: Theme.font.ui
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: Theme.color.onSurface
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                Rectangle {
                                    Layout.fillWidth: true
                                    radius: Theme.shape.controlRadius
                                    border.width: 1
                                    border.color: Theme.color.outlineVariant
                                    color: Theme.color.surfaceCard
                                    implicitHeight: audioCardCol.implicitHeight + 32

                                    ColumnLayout {
                                        id: audioCardCol
                                        anchors { fill: parent; margins: 16 }
                                        spacing: 12

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 14

                                            FluentIcon {
                                                implicitWidth: 19; implicitHeight: 19
                                                name: root.volumeMuted ? "volume-mute" : "volume-3"
                                                tint: Theme.color.onSurface
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Text {
                                                    Layout.fillWidth: true
                                                    font.family: Theme.font.ui
                                                    text: "音量"
                                                    color: Theme.color.onSurface
                                                    font.pixelSize: 14
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    font.family: Theme.font.ui
                                                    text: root.volumeMuted ? "ミュート" : root.volumePercent + "%"
                                                    color: Theme.color.onSurfaceMuted
                                                    font.pixelSize: 12
                                                }
                                            }
                                            Item { Layout.fillWidth: true }
                                            SettingsActionButton {
                                                text: root.volumeMuted ? "ミュート解除" : "ミュート"
                                                onClicked: Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
                                            }
                                        }

                                        BarSlider {
                                            Layout.fillWidth: true
                                            from: 0; to: 100
                                            value: root.volumePercent
                                            enabled: root.volumeAvailable
                                            onMoved: Quickshell.execDetached(["wpctl", "set-volume", "-l", "1", "@DEFAULT_AUDIO_SINK@", (value / 100).toFixed(2)])
                                        }
                                    }
                                }

                                SettingsCard {
                                    Layout.fillWidth: true
                                    fontFamily: Theme.font.ui
                                    iconName: "audio-volume-high-symbolic"
                                    title: "音量ミキサー"
                                    subtitle: "出力デバイス、入力マイク、アプリごとの音量を設定"
                                    showChevron: true
                                    onClicked: Quickshell.execDetached(["pavucontrol"])
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                Layout.leftMargin: 2
                                text: "ディスプレイ"
                                font.family: Theme.font.ui
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: Theme.color.onSurface
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                radius: Theme.shape.controlRadius
                                border.width: 1
                                border.color: Theme.color.outlineVariant
                                color: Theme.color.surfaceCard
                                implicitHeight: dispCardCol.implicitHeight + 32

                                ColumnLayout {
                                    id: dispCardCol
                                    anchors { fill: parent; margins: 16 }
                                    spacing: 14

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 14

                                        FluentIcon {
                                            implicitWidth: 19; implicitHeight: 19
                                            name: "brightness"
                                            tint: Theme.color.onSurface
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                font.family: Theme.font.ui
                                                text: "明るさ (" + (root.screen?.name ?? "ディスプレイ") + ")"
                                                color: Theme.color.onSurface
                                                font.pixelSize: 14
                                            }
                                            Text {
                                                font.family: Theme.font.ui
                                                text: readBrightness.running && root.brightness < 0 ? "ディスプレイの輝度制御を確認中..."
                                                    : root.brightness >= 0 ? root.brightness + "%" : "このディスプレイでは利用できません"
                                                color: Theme.color.onSurfaceMuted
                                                font.pixelSize: 12
                                            }
                                        }
                                    }

                                    BarSlider {
                                        visible: root.brightness >= 0
                                        Layout.fillWidth: true
                                        from: 1; to: 100
                                        value: Math.max(1, root.brightness)
                                        onMoved: root.requestBrightness(value)
                                    }

                                    RowLayout {
                                        visible: root.brightness >= 0
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Repeater {
                                            model: [25, 50, 75, 100]
                                            delegate: SettingsActionButton {
                                                required property int modelData
                                                Layout.fillWidth: true
                                                primary: Math.abs(root.brightness - modelData) <= 2
                                                text: modelData + "%"
                                                onClicked: root.requestBrightness(modelData)
                                            }
                                        }
                                    }
                                }
                            }

                            ToggleRow {
                                Layout.fillWidth: true
                                iconName: "night-light-symbolic"
                                title: "夜間モード"
                                subtitle: "画面の色温度を暖色にして目の疲れを軽減"
                                checked: !!(root.shellState && root.shellState.nightLightActive)
                                onToggled: if (root.shellState) root.shellState.toggleNightLight()
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.leftMargin: 2
                                text: "通知・電源・クリップボード"
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.type.bodyStrong
                                font.weight: Font.DemiBold
                                color: Theme.color.onSurface
                            }

                            ToggleRow {
                                Layout.fillWidth: true
                                iconName: "notifications-disabled-symbolic"
                                title: "応答不可"
                                subtitle: "デスクトップ通知のポップアップを一時停止"
                                checked: !!(root.shellState && root.shellState.doNotDisturb)
                                onToggled: if (root.shellState) root.shellState.doNotDisturb = !root.shellState.doNotDisturb
                            }

                            ToggleRow {
                                Layout.fillWidth: true
                                iconName: "caffeine-cup-full"
                                title: "スリープ防止 (画面をオンのままにする)"
                                subtitle: "アイドル状態でもスリープに移行しないように抑制"
                                checked: !!(root.shellState && root.shellState.caffeineActive)
                                onToggled: if (root.shellState) root.shellState.toggleCaffeine()
                            }

                            ToggleRow {
                                Layout.fillWidth: true
                                iconName: "document-save-symbolic"
                                title: "切り取り・録画をファイル置き場へ自動追加"
                                subtitle: "Snipping Tool の結果を自動的にファイル置き場へ保存"
                                checked: !!(root.shellState && root.shellState.shelfAutoAddCapture)
                                onToggled: if (root.shellState) root.shellState.setShelfAutoAddCapture(!root.shellState.shelfAutoAddCapture)
                            }

                            ToggleRow {
                                Layout.fillWidth: true
                                iconName: "edit-paste-symbolic"
                                title: "ドラッグ後にファイル置き場から自動削除"
                                subtitle: "ピン留めされていない項目を他アプリへドロップ後に自動整理"
                                checked: !!(root.shellState && root.shellState.shelfAutoPop)
                                onToggled: if (root.shellState) root.shellState.setShelfAutoPop(!root.shellState.shelfAutoPop)
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.leftMargin: 2
                                text: "システム ツール"
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.type.bodyStrong
                                font.weight: Font.DemiBold
                                color: Theme.color.onSurface
                            }

                            SettingsCard {
                                Layout.fillWidth: true
                                fontFamily: Theme.font.ui
                                iconName: "utilities-system-monitor-symbolic"
                                title: "タスク マネージャー"
                                subtitle: "CPU、メモリ、実行中のプロセスを表示 (btop)"
                                showChevron: true
                                onClicked: Quickshell.execDetached(["kitty", "--title", "タスク マネージャー", "btop"])
                            }
                            SettingsCard {
                                Layout.fillWidth: true
                                fontFamily: Theme.font.ui
                                iconName: "dialog-warning-symbolic"
                                title: "イベント ログ"
                                subtitle: "最近のシステム警告とセッションエラーを確認"
                                showChevron: true
                                onClicked: Quickshell.execDetached(["kitty", "--hold", "--title", "イベント ログ",
                                    "journalctl", "--user", "-b", "-p", "warning", "-n", "80", "--no-pager"])
                            }
                            SettingsCard {
                                Layout.fillWidth: true
                                fontFamily: Theme.font.ui
                                iconName: "view-refresh-symbolic"
                                title: "Windows Update / パッケージ更新の確認"
                                subtitle: "利用可能なシステム更新を確認"
                                showChevron: true
                                onClicked: Quickshell.execDetached(["kitty", "--hold", "--title", "更新の確認", "sh", "-c",
                                    "if command -v checkupdates >/dev/null; then checkupdates; else echo 'checkupdates が見つかりません。'; fi"])
                            }
                        }
                    }

                    // ================= PAGE 3: PERSONALIZATION (Wallpaper Engine, Taskbar, Desktop, Weather) =================
                    ColumnLayout {
                        visible: root.safePage === 3
                        Layout.fillWidth: true
                        spacing: 16

                        // Background & Wallpaper Engine (Unified from SidebarTools!)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.leftMargin: 2
                                    text: "背景と Wallpaper Engine"
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.type.bodyStrong
                                    font.weight: Font.DemiBold
                                    color: Theme.color.onSurface
                                }
                                Item { Layout.fillWidth: true }
                                SettingsActionButton {
                                    text: "画像ファイルを参照"
                                    onClicked: root.chooseFile("wallpaper")
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: wpBrowserWrap.implicitHeight + 24
                                radius: Theme.shape.cardRadius
                                color: Theme.color.surfaceCard
                                border.width: 1
                                border.color: Theme.color.outlineVariant

                                ColumnLayout {
                                    id: wpBrowserWrap
                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                                    spacing: 10

                                    WallpaperBrowser {
                                        Layout.fillWidth: true
                                        selected: root.wallpaper
                                        muted: root.wallpaperMuted
                                        targetFps: root.wallpaperFps
                                        onChosen: path => root.setWallpaper(path)
                                        onMuteToggled: muted => root.setWallpaperMuted(muted)
                                        onFpsChosen: fps => root.setWallpaperFps(fps)
                                    }
                                }
                            }
                        }

                        // Taskbar & Desktop
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.leftMargin: 2
                                text: "タスクバーとデスクトップ"
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.type.bodyStrong
                                font.weight: Font.DemiBold
                                color: Theme.color.onSurface
                            }

                            ToggleRow {
                                Layout.fillWidth: true
                                iconName: "folder-symbolic"
                                title: "デスクトップ アイコンを表示"
                                subtitle: "デスクトップ上にファイルやショートカットを表示"
                                checked: root.desktopIcons
                                onToggled: root.desktopIcons = !root.desktopIcons
                            }
                            ToggleRow {
                                Layout.fillWidth: true
                                iconName: "preferences-system-time-symbolic"
                                title: "デスクトップ時計を表示"
                                subtitle: "壁紙上に大型クロックを表示"
                                checked: root.desktopClock
                                onToggled: root.desktopClock = !root.desktopClock
                            }
                            ToggleRow {
                                Layout.fillWidth: true
                                iconName: "preferences-system-notifications-symbolic"
                                title: "システム トレイ アイコンを表示"
                                subtitle: "タスクバー右端の隠れたインジケーターを有効にする"
                                checked: root.showTray
                                onToggled: root.showTray = !root.showTray
                            }
                            ToggleRow {
                                Layout.fillWidth: true
                                iconName: "display-brightness-symbolic"
                                title: "このモニターのウィンドウのみ表示"
                                subtitle: "マルチモニター環境で各ディスプレイごとにタスクバー項目を分離"
                                checked: root.taskbarCurrentMonitorOnly
                                onToggled: root.taskbarCurrentMonitorOnly = !root.taskbarCurrentMonitorOnly
                            }

                            // Weather City Selector Card
                            Rectangle {
                                Layout.fillWidth: true
                                radius: Theme.shape.cardRadius
                                color: Theme.color.surfaceCard
                                border.width: 1
                                border.color: Theme.color.outlineVariant
                                implicitHeight: cityCol.implicitHeight + 24

                                ColumnLayout {
                                    id: cityCol
                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 10
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 2
                                            Text { Layout.fillWidth: true; text: "天気ウィジェットの地域"; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface; elide: Text.ElideRight }
                                            Text { Layout.fillWidth: true; text: root.weatherCity ? ("現在の設定: " + root.weatherCity) : "都市名を入力して設定"; font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; color: Theme.color.onSurfaceMuted; elide: Text.ElideRight }
                                        }
                                        TextField {
                                            id: cityField
                                            Layout.preferredWidth: 200
                                            Layout.preferredHeight: 32
                                            text: root.weatherCity
                                            placeholderText: "例: Nagoya, Tokyo"
                                            font.family: Theme.font.ui; font.pixelSize: 13
                                            color: Theme.color.onSurface
                                            placeholderTextColor: Theme.color.onSurfaceMuted
                                            leftPadding: 10
                                            onTextEdited: root.searchCity(text)
                                            onAccepted: { root.setWeatherCity(text.trim()); root.citySuggestions = []; }
                                            background: Rectangle {
                                                radius: Theme.shape.controlRadius
                                                color: "#1b1b1b"
                                                border.width: 1; border.color: cityField.activeFocus ? Theme.color.outlineStrong : Theme.color.outlineVariant
                                                Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: cityField.activeFocus ? 2 : 1; color: cityField.activeFocus ? Theme.color.primary : Theme.color.outline }
                                            }
                                        }
                                        SettingsActionButton {
                                            text: "適用"
                                            primary: true
                                            onClicked: { root.setWeatherCity(cityField.text.trim()); root.citySuggestions = []; }
                                        }
                                    }

                                    ColumnLayout {
                                        visible: root.citySuggestions.length > 0
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Repeater {
                                            model: root.citySuggestions.slice(0, 5)
                                            delegate: Rectangle {
                                                id: citySug
                                                required property var modelData
                                                Layout.fillWidth: true; implicitHeight: 32; radius: Theme.shape.controlRadius
                                                color: citySugM.containsMouse ? Theme.color.surfaceHover : "transparent"
                                                Text {
                                                    anchors { verticalCenter: parent.verticalCenter; left: parent.left; leftMargin: 10 }
                                                    text: citySug.modelData.name + (citySug.modelData.admin ? ", " + citySug.modelData.admin : "") + (citySug.modelData.country ? " (" + citySug.modelData.country + ")" : "")
                                                    font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurface
                                                }
                                                MouseArea {
                                                    id: citySugM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        cityField.text = citySug.modelData.name;
                                                        root.setWeatherCity(citySug.modelData.name);
                                                        root.citySuggestions = [];
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ================= PAGE 4: TIME & LANGUAGE (MS-IME / fcitx5) =================
                    ColumnLayout {
                        visible: root.safePage === 4
                        Layout.fillWidth: true
                        spacing: 16

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.leftMargin: 2
                                text: "日本語入力 (MS-IME / fcitx5)"
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.type.bodyStrong
                                font.weight: Font.DemiBold
                                color: Theme.color.onSurface
                            }

                            ToggleRow {
                                Layout.fillWidth: true
                                iconName: "input-keyboard-symbolic"
                                title: "入力モード切替時に画面中央へ「あ / A」を表示"
                                subtitle: "Windows 11 標準ではオフ（タスクバーの「あ / A」のみ更新）"
                                checked: root.imeCenterOsd
                                onToggled: root.imeCenterOsd = !root.imeCenterOsd
                            }

                            SettingsCard {
                                Layout.fillWidth: true
                                fontFamily: Theme.font.ui
                                iconName: "preferences-desktop-locale-symbolic"
                                title: "fcitx5 詳細設定を開く"
                                subtitle: "変換候補、キー割り当て、辞書、Mozc 詳細設定"
                                showChevron: true
                                onClicked: Quickshell.execDetached(["fcitx5-configtool"])
                            }

                            SettingsCard {
                                Layout.fillWidth: true
                                fontFamily: Theme.font.ui
                                iconName: "view-refresh-symbolic"
                                title: "MS-IME テーマを再読み込み"
                                subtitle: "Windows 11 ダークテーマ (win11-dark) を即時反映"
                                showChevron: true
                                onClicked: Quickshell.execDetached(["fcitx5-remote", "-r"])
                            }
                        }
                    }

                    // ================= PAGE 5: ABOUT =================
                    SystemAbout {
                        Layout.fillWidth: true
                        visible: root.safePage === 5
                        fontFamily: Theme.font.ui
                    }

                    Item { height: 24 }
                }
            }
        }
        }
    }
}
