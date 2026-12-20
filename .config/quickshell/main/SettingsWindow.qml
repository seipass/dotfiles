import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtCore
import "Theme.js" as Theme

Window {
    id: root
    FontLoader { id: settingsFont; source: "fonts/GoogleSansFlex.ttf" }
    readonly property string uiFont: settingsFont.status === FontLoader.Ready ? settingsFont.name : Qt.application.font.family

    // Live audio state passed from shell.qml
    property int volumePercent: 0
    property bool volumeMuted: false
    property bool volumeAvailable: false

    // Shared dotfiles/shell settings (edited from Quick Tools, persisted in dashboard.ini)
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
    readonly property int safePage: Math.max(0, Math.min(4, root.page))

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
            if (!wifiScan.running) wifiScan.running = true;
            if (!savedWifi.running) savedWifi.running = true;
        } else if (safePage === 1) {
            if (!bluetooth.running) bluetooth.running = true;
            if (!pairedDevices.running) pairedDevices.running = true;
            if (!connectedDevices.running) connectedDevices.running = true;
        } else if (safePage === 2) {
            if (!readBrightness.running) readBrightness.running = true;
        }
    }

    Component.onCompleted: {
        if (saved.paletteColors) LivePalette.apply(saved.paletteColors);
        if (saved.paletteMode !== "auto" || !root.wallpaper) root.applyPalette(saved.paletteMode);
        if (persisted.page > 4) persisted.page = 4;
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
        NumberAnimation { target: pageContent; property: "opacity"; from: 0.35; to: 1; duration: Theme.motion.fast; easing.type: Easing.OutCubic }
        NumberAnimation { target: pageContent; property: "y"; from: root.pageDirection * 18; to: 0; duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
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
            root.page = Math.max(0, Math.min(4, pageIndex));
            root.open(null);
        }
        function togglePage(pageIndex: int): void {
            const idx = Math.max(0, Math.min(4, pageIndex));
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
    title: "System Settings"
    width: 960
    height: 660
    minimumWidth: 540
    minimumHeight: 460
    color: LivePalette.color.surface

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ================= Sidebar (Android M3 Expressive Navigation Pane) =================
        Rectangle {
            Layout.preferredWidth: root.isCompact ? 82 : 272
            Layout.fillHeight: true
            color: LivePalette.color.surface

            Behavior on Layout.preferredWidth { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }

            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: root.isCompact ? 10 : 16
                anchors.rightMargin: root.isCompact ? 10 : 12
                anchors.topMargin: 22
                anchors.bottomMargin: 16
                spacing: 8

                RowLayout {
                    Layout.leftMargin: root.isCompact ? 0 : 12
                    Layout.bottomMargin: 12
                    Layout.alignment: root.isCompact ? Qt.AlignHCenter : Qt.AlignLeft
                    spacing: 12

                    Rectangle {
                        width: 40
                        height: 40
                        radius: 20
                        color: LivePalette.color.primaryContainer

                        SymbolIcon {
                            anchors.centerIn: parent
                            implicitWidth: 20
                            implicitHeight: 20
                            iconName: "preferences-system-symbolic"
                            tint: LivePalette.color.primary
                        }
                    }

                    Text {
                        visible: !root.isCompact
                        font.family: root.uiFont
                        text: "Settings"
                        color: LivePalette.color.onSurface
                        font.pixelSize: 22
                        font.weight: Font.Bold
                    }
                }

                Item {
                    id: navRailBox
                    Layout.fillWidth: true
                    Layout.preferredHeight: navCol.implicitHeight

                    Rectangle {
                        id: navHighlight
                        readonly property Item cur: navRepeater.itemAt(root.safePage)
                        readonly property real pillH: root.isCompact ? 34 : (cur ? cur.height : 60)
                        readonly property real targetTop: cur ? (cur.y + (cur.height - pillH) / 2) : 0
                        readonly property real targetBot: targetTop + pillH
                        property real headTop: targetTop
                        property real tailTop: targetTop
                        property real headBot: targetBot
                        property real tailBot: targetBot

                        Behavior on headTop { SpringAnimation { spring: Theme.motion.springLead; damping: Theme.motion.dampingLead } }
                        Behavior on tailTop { SpringAnimation { spring: Theme.motion.springTrail; damping: Theme.motion.dampingTrail } }
                        Behavior on headBot { SpringAnimation { spring: Theme.motion.springLead; damping: Theme.motion.dampingLead } }
                        Behavior on tailBot { SpringAnimation { spring: Theme.motion.springTrail; damping: Theme.motion.dampingTrail } }

                        x: root.isCompact ? (navRailBox.width - 56) / 2 : 0
                        width: root.isCompact ? 56 : navRailBox.width
                        y: Math.min(headTop, tailTop)
                        height: Math.max(0, Math.max(headBot, tailBot) - y)
                        radius: root.isCompact ? 17 : 28
                        visible: !!cur
                        color: LivePalette.color.primaryContainer
                        Behavior on x { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }
                        Behavior on width { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }
                    }

                    Column {
                        id: navCol
                        width: parent.width
                        spacing: 4

                        Repeater {
                            id: navRepeater
                            model: [
                                {
                                    name: "Network & internet",
                                    sub: root.parsedWifiNetworks.find(n => n.inUse)?.ssid || "Wi-Fi & connections",
                                    icon: "network-wireless-symbolic"
                                },
                                {
                                    name: "Connected devices",
                                    sub: !root.bluetoothStatus ? "Bluetooth"
                                        : !root.bluetoothPowered ? "Bluetooth off"
                                        : root.connectedBluetooth.length > 0 ? root.connectedBluetooth.length + " connected" : "Bluetooth on",
                                    icon: "bluetooth-symbolic"
                                },
                                {
                                    name: "Sound & display",
                                    sub: root.volumeMuted ? "Muted" : "Volume " + root.volumePercent + "%",
                                    icon: "audio-volume-high-symbolic"
                                },
                                {
                                    name: "System",
                                    sub: "Updates, logs & shell",
                                    icon: "utilities-system-monitor-symbolic"
                                },
                                {
                                    name: "About device",
                                    sub: "Hardware & Arch Linux",
                                    icon: "computer-symbolic"
                                }
                            ]
                            delegate: Item {
                                id: nav
                                required property int index
                                required property var modelData
                                readonly property bool selected: root.safePage === nav.index
                                width: navCol.width
                                height: root.isCompact ? 54 : 60
                                scale: navMouse.pressed ? 0.97 : 1.0
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                                Rectangle {
                                    visible: !root.isCompact
                                    anchors.fill: parent
                                    radius: 28
                                    color: "transparent"

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: parent.radius
                                        color: LivePalette.color.onSurface
                                        opacity: navMouse.pressed ? 0.12 : navMouse.containsMouse ? 0.06 : 0
                                        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 14
                                        spacing: 12

                                        Rectangle {
                                            Layout.preferredWidth: 38
                                            Layout.preferredHeight: 38
                                            radius: 19
                                            color: nav.selected
                                                ? LivePalette.color.primary
                                                : LivePalette.color.surfaceContainerHigh
                                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                            SymbolIcon {
                                                anchors.centerIn: parent
                                                implicitWidth: 18
                                                implicitHeight: 18
                                                iconName: nav.modelData.icon
                                                tint: nav.selected ? LivePalette.color.onPrimary : LivePalette.color.onSurfaceVariant
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1

                                            Text {
                                                Layout.fillWidth: true
                                                font.family: root.uiFont
                                                text: nav.modelData.name
                                                color: LivePalette.color.onSurface
                                                font.pixelSize: 14
                                                font.weight: nav.selected ? Font.DemiBold : Font.Medium
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                font.family: root.uiFont
                                                text: nav.modelData.sub
                                                color: nav.selected ? LivePalette.color.onSurface : LivePalette.color.onSurfaceVariant
                                                opacity: nav.selected ? 0.82 : 1.0
                                                font.pixelSize: 12
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    visible: root.isCompact
                                    anchors.centerIn: parent
                                    spacing: 4

                                    Rectangle {
                                        Layout.alignment: Qt.AlignHCenter
                                        width: 56
                                        height: 34
                                        radius: 17
                                        color: "transparent"

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: parent.radius
                                            color: LivePalette.color.onSurface
                                            opacity: navMouse.pressed ? 0.12 : navMouse.containsMouse ? 0.06 : 0
                                            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                                        }

                                        SymbolIcon {
                                            anchors.centerIn: parent
                                            implicitWidth: 20
                                            implicitHeight: 20
                                            iconName: nav.modelData.icon
                                            tint: nav.selected ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                        }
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
                }

                Item { Layout.fillHeight: true }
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

                    // Android M3 Expressive Large Page Title
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Text {
                            font.family: root.uiFont
                            text: ["Network & internet", "Connected devices", "Sound & display", "System", "About device"][root.safePage]
                            color: LivePalette.color.onSurface
                            font.pixelSize: root.isCompact ? 26 : 32
                            font.weight: Font.Bold
                        }
                        Text {
                            font.family: root.uiFont
                            Layout.fillWidth: true
                            text: [
                                "Wi-Fi networks, saved profiles, and connection settings",
                                "Bluetooth power, paired peripherals, and pairing",
                                "PipeWire audio output and monitor brightness",
                                "System monitor, session logs, updates, and shell",
                                "Hardware, displays, kernel, and OS details"
                            ][root.safePage]
                            color: LivePalette.color.onSurfaceVariant
                            font.pixelSize: 14
                            wrapMode: Text.Wrap
                        }
                    }

                    // ================= PAGE 0: NETWORK =================
                    ColumnLayout {
                        visible: root.safePage === 0
                        Layout.fillWidth: true
                        spacing: 18

                        // Quick Join & Actions Card
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3

                            Rectangle {
                                Layout.fillWidth: true
                                topLeftRadius: 22; topRightRadius: 22
                                bottomLeftRadius: 6; bottomRightRadius: 6
                                color: LivePalette.color.surfaceContainer
                                implicitHeight: joinRow.implicitHeight + 24

                                RowLayout {
                                    id: joinRow
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 16; rightMargin: 16 }
                                    spacing: 10

                                    TextField {
                                        id: newSsid
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 44
                                        font.family: root.uiFont
                                        font.pixelSize: 14
                                        placeholderText: "Add network by SSID…"
                                        color: LivePalette.color.onSurface
                                        placeholderTextColor: LivePalette.color.onSurfaceVariant
                                        leftPadding: 16
                                        background: Rectangle {
                                            radius: 22
                                            color: LivePalette.color.surfaceContainerHigh
                                            border.width: newSsid.activeFocus ? 2 : 0
                                            border.color: LivePalette.color.primary
                                        }
                                    }

                                    SettingsActionButton {
                                        text: "Join"
                                        primary: true
                                        enabled: newSsid.text.length > 0 && !newSsid.text.startsWith("-") && !connectWifi.running
                                        onClicked: root.connectToSsid(newSsid.text)
                                    }
                                }
                            }

                            SettingsCard {
                                Layout.fillWidth: true
                                position: "middle"
                                fontFamily: root.uiFont
                                iconName: "view-refresh-symbolic"
                                title: wifiScan.running ? "Scanning for networks…" : "Scan for Wi-Fi networks"
                                subtitle: "Refresh nearby access points and saved profiles"
                                busy: wifiScan.running
                                showChevron: true
                                onClicked: { wifiScan.running = true; savedWifi.running = true; }
                            }

                            SettingsCard {
                                Layout.fillWidth: true
                                position: "bottom"
                                fontFamily: root.uiFont
                                iconName: "preferences-system-network-symbolic"
                                title: "Network connection editor"
                                subtitle: "Manage VPN, Ethernet, and advanced NM profiles"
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
                                Layout.leftMargin: 6
                                text: "Available networks"
                                font.family: root.uiFont
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: LivePalette.color.primary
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
                                        subtitle: (modelData.security || "Open") + " · Signal " + modelData.signal + "%"
                                        badge: modelData.inUse ? "Connected" : ""
                                        showChevron: !modelData.inUse
                                        active: modelData.inUse
                                        busy: connectWifi.running
                                        onClicked: if (!modelData.inUse) root.connectToSsid(modelData.ssid)
                                    }
                                }
                            }

                            Text {
                                visible: root.parsedWifiNetworks.length === 0
                                Layout.leftMargin: 6
                                text: wifiScan.running ? "Scanning nearby Wi-Fi networks…" : "No Wi-Fi networks found."
                                font.family: root.uiFont
                                font.pixelSize: 13
                                color: LivePalette.color.onSurfaceVariant
                            }
                        }
                    }

                    // ================= PAGE 1: BLUETOOTH =================
                    ColumnLayout {
                        visible: root.safePage === 1
                        Layout.fillWidth: true
                        spacing: 18

                        // Android M3 Expressive Hero Master Switch Banner
                        Rectangle {
                            id: btHero
                            Layout.fillWidth: true
                            implicitHeight: 72
                            radius: btHeroMouse.pressed ? 20 : 28
                            color: root.bluetoothPowered ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainerHigh
                            opacity: (!!root.bluetoothStatus && !bluetooth.running && !bluetoothPower.running) ? 1.0 : 0.6
                            scale: btHeroMouse.pressed ? 0.985 : 1.0
                            Behavior on radius { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                            RowLayout {
                                anchors { fill: parent; leftMargin: 22; rightMargin: 20 }
                                spacing: 14

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Text {
                                        text: "Use Bluetooth"
                                        font.family: root.uiFont
                                        font.pixelSize: 16
                                        font.weight: Font.Medium
                                        color: LivePalette.color.onSurface
                                    }
                                    Text {
                                        text: bluetooth.running ? "Checking controller…"
                                            : !root.bluetoothStatus ? "No Bluetooth adapter found"
                                            : root.bluetoothPowered ? "Visible to paired devices" : "Off"
                                        font.family: root.uiFont
                                        font.pixelSize: 12
                                        color: LivePalette.color.onSurfaceVariant
                                    }
                                }

                                // Android 16 M3 Expressive Switch
                                Rectangle {
                                    width: 52
                                    height: 32
                                    radius: 16
                                    color: root.bluetoothPowered ? LivePalette.color.primary : LivePalette.color.surfaceContainer
                                    border.width: root.bluetoothPowered ? 0 : 2
                                    border.color: LivePalette.color.outlineVariant
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                    Rectangle {
                                        readonly property real thumbSize: btHeroMouse.pressed ? 26 : (root.bluetoothPowered ? 24 : 16)
                                        width: thumbSize
                                        height: thumbSize
                                        radius: thumbSize / 2
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: root.bluetoothPowered ? (parent.width - width - 4) : (btHeroMouse.pressed ? 3 : 8)
                                        color: root.bluetoothPowered ? LivePalette.color.onPrimary : LivePalette.color.onSurfaceVariant
                                        Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 0.7 } }
                                        Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                        Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                                        SymbolIcon {
                                            anchors.centerIn: parent
                                            visible: root.bluetoothPowered
                                            implicitWidth: 14
                                            implicitHeight: 14
                                            iconName: "object-select-symbolic"
                                            tint: LivePalette.color.primary
                                        }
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
                            spacing: 3

                            SettingsCard {
                                Layout.fillWidth: true
                                position: "top"
                                fontFamily: root.uiFont
                                iconName: "list-add-symbolic"
                                title: "Pair new device"
                                subtitle: "Open interactive Bluetooth pairing assistant"
                                showChevron: true
                                onClicked: Quickshell.execDetached(["kitty", "--title", "Bluetooth pairing",
                                    "bluetoothctl", "--agent", "KeyboardDisplay"])
                            }

                            SettingsCard {
                                Layout.fillWidth: true
                                position: "bottom"
                                fontFamily: root.uiFont
                                iconName: "view-refresh-symbolic"
                                title: "Refresh devices"
                                subtitle: "Re-read controller state and paired peripherals"
                                busy: bluetooth.running
                                showChevron: true
                                onClicked: { bluetooth.running = true; pairedDevices.running = true; connectedDevices.running = true; }
                            }
                        }

                        Text {
                            visible: !!root.bluetoothError
                            Layout.fillWidth: true
                            text: root.bluetoothError
                            color: LivePalette.color.error
                            font.family: root.uiFont
                            font.pixelSize: 13
                            wrapMode: Text.Wrap
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                Layout.leftMargin: 6
                                text: "Saved devices"
                                font.family: root.uiFont
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: LivePalette.color.primary
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 3

                                Repeater {
                                    model: root.bluetoothDevices
                                    delegate: SettingsCard {
                                        required property var modelData
                                        required property int index
                                        readonly property int totalCount: root.bluetoothDevices.length
                                        readonly property bool isConnected: root.isBluetoothConnected(modelData[1])
                                        readonly property bool isWorking: connectBluetooth.running && connectBluetooth.address === modelData[1]
                                        Layout.fillWidth: true
                                        fontFamily: root.uiFont
                                        position: totalCount === 1 ? "single"
                                            : index === 0 ? "top"
                                            : index === totalCount - 1 ? "bottom" : "middle"
                                        iconName: "bluetooth-symbolic"
                                        title: modelData[2]
                                        subtitle: isConnected ? "Connected · Tap to disconnect" : modelData[1]
                                        badge: isWorking ? (connectBluetooth.action === "disconnect" ? "Disconnecting…" : "Connecting…")
                                             : isConnected ? "Connected" : ""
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
                                Layout.leftMargin: 6
                                text: "No paired devices yet."
                                font.family: root.uiFont
                                font.pixelSize: 13
                                color: LivePalette.color.onSurfaceVariant
                            }
                        }
                    }

                    // ================= PAGE 2: SOUND & DISPLAY =================
                    ColumnLayout {
                        visible: root.safePage === 2
                        Layout.fillWidth: true
                        spacing: 18

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                Layout.leftMargin: 6
                                text: "Sound"
                                font.family: root.uiFont
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: LivePalette.color.primary
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 3

                                Rectangle {
                                    Layout.fillWidth: true
                                    topLeftRadius: 22; topRightRadius: 22
                                    bottomLeftRadius: 6; bottomRightRadius: 6
                                    color: LivePalette.color.surfaceContainer
                                    implicitHeight: audioCardCol.implicitHeight + 32

                                    ColumnLayout {
                                        id: audioCardCol
                                        anchors { fill: parent; margins: 16 }
                                        spacing: 12

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 14

                                            Rectangle {
                                                width: 40; height: 40; radius: 20
                                                color: LivePalette.color.primaryContainer
                                                SymbolIcon {
                                                    anchors.centerIn: parent
                                                    implicitWidth: 20; implicitHeight: 20
                                                    iconName: root.volumeMuted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
                                                    tint: LivePalette.color.primary
                                                }
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Text {
                                                    Layout.fillWidth: true
                                                    font.family: root.uiFont
                                                    text: "Media volume"
                                                    color: LivePalette.color.onSurface
                                                    font.pixelSize: 15
                                                    font.weight: Font.Medium
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    font.family: root.uiFont
                                                    text: root.volumeMuted ? "Muted" : root.volumePercent + "%"
                                                    color: LivePalette.color.onSurfaceVariant
                                                    font.pixelSize: 13
                                                }
                                            }
                                            Item { Layout.fillWidth: true }
                                            SettingsActionButton {
                                                text: root.volumeMuted ? "Unmute" : "Mute"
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
                                    position: "bottom"
                                    fontFamily: root.uiFont
                                    iconName: "multimedia-volume-control-symbolic"
                                    title: "PipeWire audio mixer"
                                    subtitle: "Configure output devices, input microphones, and per-app levels"
                                    showChevron: true
                                    onClicked: Quickshell.execDetached(["pavucontrol"])
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                Layout.leftMargin: 6
                                text: "Display"
                                font.family: root.uiFont
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: LivePalette.color.primary
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                radius: 22
                                color: LivePalette.color.surfaceContainer
                                implicitHeight: dispCardCol.implicitHeight + 32

                                ColumnLayout {
                                    id: dispCardCol
                                    anchors { fill: parent; margins: 16 }
                                    spacing: 14

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 14

                                        Rectangle {
                                            width: 40; height: 40; radius: 20
                                            color: LivePalette.color.primaryContainer
                                            SymbolIcon {
                                                anchors.centerIn: parent
                                                implicitWidth: 20; implicitHeight: 20
                                                iconName: "display-brightness-symbolic"
                                                tint: LivePalette.color.primary
                                            }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                font.family: root.uiFont
                                                text: "Brightness level (" + (root.screen?.name ?? "Monitor") + ")"
                                                color: LivePalette.color.onSurface
                                                font.pixelSize: 15
                                                font.weight: Font.Medium
                                            }
                                            Text {
                                                font.family: root.uiFont
                                                text: readBrightness.running && root.brightness < 0 ? "Checking DDC/CI & backlight…"
                                                    : root.brightness >= 0 ? root.brightness + "%" : "Unavailable on this display"
                                                color: LivePalette.color.onSurfaceVariant
                                                font.pixelSize: 13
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
                        }
                    }

                    // ================= PAGE 3: MAINTENANCE / SYSTEM =================
                    ColumnLayout {
                        visible: root.safePage === 3
                        Layout.fillWidth: true
                        spacing: 8

                        Text {
                            Layout.leftMargin: 6
                            text: "Super key (Windows key)"
                            font.family: root.uiFont
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: LivePalette.color.primary
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            radius: 22
                            color: LivePalette.color.surfaceContainer
                            implicitHeight: superCardCol.implicitHeight + 32

                            ColumnLayout {
                                id: superCardCol
                                anchors { fill: parent; margins: 16 }
                                spacing: 12

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 14

                                    Rectangle {
                                        width: 40; height: 40; radius: 20
                                        color: LivePalette.color.primaryContainer
                                        SymbolIcon {
                                            anchors.centerIn: parent
                                            implicitWidth: 20; implicitHeight: 20
                                            iconName: root.superKeyAction === "actionhub"
                                                ? "view-app-grid-symbolic" : "focus-windows-symbolic"
                                            tint: LivePalette.color.primary
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text {
                                            font.family: root.uiFont
                                            text: "Super キー単押しアクション"
                                            color: LivePalette.color.onSurface
                                            font.pixelSize: 15
                                            font.weight: Font.Medium
                                        }
                                        Text {
                                            font.family: root.uiFont
                                            text: root.superKeyAction === "overview"
                                                ? "全モニターのワークスペースとウィンドウ一覧を表示"
                                                : root.superKeyAction === "actionhub"
                                                    ? "OCR・翻訳・Drop Shelf などを1キーで即起動"
                                                    : "Super キー単押しを無効化"
                                            color: LivePalette.color.onSurfaceVariant
                                            font.pixelSize: 12
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Repeater {
                                        model: [
                                            { mode: "overview",  label: "Overview",   icon: "focus-windows-symbolic" },
                                            { mode: "actionhub", label: "Action Hub", icon: "view-app-grid-symbolic" },
                                            { mode: "none",      label: "OFF",        icon: "window-close-symbolic" }
                                        ]
                                        delegate: SettingsActionButton {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            primary: root.superKeyAction === modelData.mode
                                            iconName: modelData.icon
                                            text: modelData.label
                                            onClicked: root.setSuperKeyAction(modelData.mode)
                                        }
                                    }
                                }
                            }
                        }

                        Item { implicitHeight: 8 }

                        Text {
                            Layout.leftMargin: 6
                            text: "System tools"
                            font.family: root.uiFont
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: LivePalette.color.primary
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3

                            SettingsCard {
                                Layout.fillWidth: true
                                position: "top"
                                fontFamily: root.uiFont
                                iconName: "utilities-system-monitor-symbolic"
                                title: "Task Manager (htop)"
                                subtitle: "Monitor live CPU, memory, and running processes"
                                showChevron: true
                                onClicked: Quickshell.execDetached(["kitty", "-e", "htop"])
                            }
                            SettingsCard {
                                Layout.fillWidth: true
                                position: "middle"
                                fontFamily: root.uiFont
                                iconName: "dialog-warning-symbolic"
                                title: "Session errors (journalctl)"
                                subtitle: "Inspect recent user session warnings and errors"
                                showChevron: true
                                onClicked: Quickshell.execDetached(["kitty", "--hold", "--title", "Session errors",
                                    "journalctl", "--user", "-b", "-p", "warning", "-n", "80", "--no-pager"])
                            }
                            SettingsCard {
                                Layout.fillWidth: true
                                position: "middle"
                                fontFamily: root.uiFont
                                iconName: "software-update-available-symbolic"
                                title: "Check system updates"
                                subtitle: "List pending Arch Linux package updates"
                                showChevron: true
                                onClicked: Quickshell.execDetached(["kitty", "--hold", "--title", "Check system updates", "sh", "-c",
                                    "if command -v checkupdates >/dev/null; then checkupdates; else echo 'Install pacman-contrib to check for updates.'; fi"])
                            }
                            SettingsCard {
                                Layout.fillWidth: true
                                position: "bottom"
                                fontFamily: root.uiFont
                                iconName: "view-refresh-symbolic"
                                title: "Reload Quickshell"
                                subtitle: "Restart the shell instance if needed"
                                showChevron: true
                                onClicked: Quickshell.execDetached(["hyprctl", "dispatch", "exec", "qs -c main"])
                            }
                        }
                    }

                    // ================= PAGE 4: ABOUT =================
                    SystemAbout {
                        Layout.fillWidth: true
                        visible: root.safePage === 4
                        fontFamily: root.uiFont
                    }

                    Item { height: 24 }
                }
            }
        }
    }
}
