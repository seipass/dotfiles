import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtCore
import QtQuick.Shapes
import "Theme.js" as Theme

PanelWindow {
    id: root
    property var shellState
    property var launcher
    property bool opened: false
    property bool closing: false
    property bool pinned: false
    property bool alertsOnly: false
    readonly property bool notificationsOpen: alertsOnly
    property string detailPage: ""
    property bool navigatingBack: false

    property bool captureHidden: false
    property bool captureSawActive: false
    readonly property var hyprMonitor: Hyprland.monitorFor(root.screen)
    readonly property bool fullscreenActive: !!(hyprMonitor && hyprMonitor.activeWorkspace && hyprMonitor.activeWorkspace.hasFullscreen)
    readonly property bool dockOccupied: !root.alertsOnly && root.pinned && root.opened && !root.fullscreenActive && !root.captureHidden

    // Interruptible continuous dock morph driver (0 = floating convex drawer, 1 = docked concave frame)
    property real dockProgress: dockOccupied ? 1.0 : 0.0
    Behavior on dockProgress {
        NumberAnimation {
            duration: root.dockOccupied ? 460 : 320
            easing.type: Easing.OutCubic
        }
    }
    // Non-overlapping smooth phase split: convex collapses [0..0.38], concave blooms [0.38..1.0]
    readonly property real _convexT: Math.max(0, Math.min(1, 1.0 - dockProgress / 0.38))
    readonly property real _concaveT: Math.max(0, Math.min(1, (dockProgress - 0.38) / 0.62))
    readonly property real convexRadius: Theme.shape.dialogRadius * (_convexT * _convexT * (3 - 2 * _convexT))
    readonly property real concaveRadius: Theme.shape.frameInnerRadius * (1.0 - Math.pow(1.0 - _concaveT, 3))

    // Persistent draggable Quick Tools width (right-edge resize)
    readonly property real minPanelWidth: 312
    readonly property real maxPanelWidth: 580
    readonly property real defaultPanelWidth: 392
    Settings {
        id: qtSaved
        location: "file://" + Quickshell.env("HOME") + "/.config/quickshell/main/daily-tools.ini"
        category: "QuickTools"
        property real panelWidth: 392
    }
    property real desiredPanelWidth: Math.max(minPanelWidth, Math.min(maxPanelWidth, Number(qtSaved.panelWidth) || defaultPanelWidth))
    property bool resizing: false
    readonly property bool widthResetting: resetWidthAnim.running
    property real syncedDockWidth: reveal.panelWidth

    // Drop Shelf toast state
    property bool shelfToastVisible: false
    property string shelfToastText: ""
    property string homeCopiedId: ""
    property string _pendingOpenPage: ""
    function triggerShelfToast(msg) {
        shelfToastText = msg || "Drop Shelf に追加しました";
        shelfToastVisible = true;
        shelfToastTimer.restart();
    }
    function flashHomeChip(id) {
        homeCopiedId = id;
        homeChipFlashTimer.restart();
    }
    function shelfPathToFileUrl(filePath) {
        const s = String(filePath || "");
        if (!s) return "";
        return "file://" + s.split("/").map(seg => encodeURIComponent(seg)).join("/");
    }
    function shelfIconFor(item) {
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
    Timer {
        id: shelfToastTimer
        interval: 1550
        onTriggered: root.shelfToastVisible = false
    }
    Timer {
        id: homeChipFlashTimer
        interval: 1150
        onTriggered: root.homeCopiedId = ""
    }
    Connections {
        target: root.shellState || null
        function onShelfActivity(msg) {
            if (!root.alertsOnly && root.opened && root.detailPage !== "Drop Shelf") {
                root.triggerShelfToast(msg);
            }
        }
    }

    NumberAnimation {
        id: resetWidthAnim
        target: root
        property: "desiredPanelWidth"
        to: root.defaultPanelWidth
        duration: Theme.motion.spatial
        easing.type: Easing.OutCubic
        onStopped: {
            root.savePanelWidth();
            root.flushDockWidth();
        }
    }
    Timer {
        id: dockWidthThrottle
        interval: 60
        repeat: false
        onTriggered: root.flushDockWidth()
    }
    function savePanelWidth() {
        const w = Math.round(Math.max(minPanelWidth, Math.min(maxPanelWidth, desiredPanelWidth)));
        qtSaved.panelWidth = w;
        qtSaved.setValue("panelWidth", w);
        qtSaved.sync();
    }
    function resetPanelWidth() {
        resizing = false;
        dockWidthThrottle.stop();
        if (Math.abs(desiredPanelWidth - defaultPanelWidth) < 1) {
            desiredPanelWidth = defaultPanelWidth;
            savePanelWidth();
            flushDockWidth();
        } else {
            resetWidthAnim.restart();
        }
    }
    function flushDockWidth() {
        root.syncedDockWidth = reveal.panelWidth;
        root.syncPinnedWidth();
    }
    function syncPinnedWidth() {
        if (root.shellState && root.screen?.name && !root.alertsOnly) {
            root.shellState.setPinnedToolsWidth(root.screen.name, root.dockOccupied ? root.syncedDockWidth : 0);
        }
    }
    onDockOccupiedChanged: {
        flushDockWidth();
        if (root.dockOccupied) {
            dockLockAnim.restart();
            pinPlungeAnim.restart();
        }
    }
    Component.onDestruction: {
        if (root.shellState && root.screen?.name && !root.alertsOnly) {
            root.shellState.setPinnedToolsWidth(root.screen.name, 0);
        }
    }

    // Mini system-control states (full management lives in System Settings)
    property int brightness: -1
    property int pendingBrightness: -1
    property bool brightnessUserChanged: false
    property string bluetoothStatus: ""
    property var connectedBluetooth: []
    property var pairedBluetooth: []
    property bool bluetoothDrawerOpen: false
    property string btBusyAddress: ""
    property string currentSsid: ""
    property bool wifiRadioEnabled: true

    // Inline Audio Output & App Mixer states
    property bool audioDrawerOpen: false
    property var audioSinks: []
    property var audioStreams: []
    property string defaultSinkName: ""
    property string activeSinkLabel: ""

    // Windows page filter
    property bool windowsCurrentMonitorOnly: false

    property bool capturePending: false
    property string captureMode: "screenshot"

    readonly property var cfg: root.shellState ? root.shellState.settingsController : null
    readonly property var activePlayer: Mpris.players.values.find(p => p.isPlaying)
        || Mpris.players.values[0] || null
    readonly property bool bluetoothPowered: /Powered:\s+yes/.test(bluetoothStatus)
    readonly property string networkLabel: root.shellState ? (root.shellState.networkLabel || "OFF") : "OFF"
    readonly property bool networkConnected: networkLabel !== "OFF" && networkLabel !== ""
    readonly property var filteredToplevels: {
        const all = Hyprland.toplevels.values;
        if (!windowsCurrentMonitorOnly || !root.screen?.name) return all;
        const monName = root.screen.name;
        return all.filter(w => {
            if (!w) return false;
            if (w.monitor && w.monitor.name) return w.monitor.name === monName;
            if (w.workspace && w.workspace.monitor && w.workspace.monitor.name) return w.workspace.monitor.name === monName;
            return true;
        });
    }

    function navigateBack() {
        navigatingBack = true;
        if (detailPage === "Colors" || detailPage === "Wallpapers" || detailPage === "Top Bar" || detailPage === "Bar & Weather" || detailPage === "Stream Deck") {
            detailPage = "Customize";
        } else {
            detailPage = "";
        }
    }

    function refreshBluetooth() {
        if (!bluetooth.running) bluetooth.running = true;
        if (!connectedDevices.running) connectedDevices.running = true;
        if (!pairedDevices.running) pairedDevices.running = true;
    }

    function toggleBluetoothPower() {
        btPowerProc.command = ["bluetoothctl", "power", root.bluetoothPowered ? "off" : "on"];
        btPowerProc.running = true;
    }

    function toggleBluetoothDevice(address, isConnected) {
        if (!address || btDeviceProc.running) return;
        btBusyAddress = address;
        btDeviceProc.command = ["timeout", "15s", "bluetoothctl", isConnected ? "disconnect" : "connect", address];
        btDeviceProc.running = true;
    }

    function toggleWifiRadio() {
        wifiToggleProc.command = ["nmcli", "radio", "wifi", root.wifiRadioEnabled ? "off" : "on"];
        wifiToggleProc.running = true;
    }

    function refreshAudioDetails() {
        if (!audioQueryProc.running) audioQueryProc.running = true;
    }

    function selectAudioSink(sinkName) {
        if (!sinkName) return;
        defaultSinkName = sinkName;
        const found = audioSinks.find(s => s.name === sinkName);
        if (found) activeSinkLabel = found.shortLabel;
        sinkSwitchProc.command = ["python3", "-c",
            "import json,subprocess,sys\n"
            + "target=sys.argv[1]\n"
            + "subprocess.run(['pactl','set-default-sink',target],check=False)\n"
            + "r=subprocess.run(['pactl','-f','json','list','sink-inputs'],capture_output=True,text=True)\n"
            + "if r.returncode==0:\n"
            + " for si in json.loads(r.stdout or '[]'):\n"
            + "  subprocess.run(['pactl','move-sink-input',str(si['index']),target],check=False)\n",
            sinkName];
        sinkSwitchProc.running = true;
    }

    function isBtConnected(address) {
        return connectedBluetooth.some(d => d.address === address);
    }

    readonly property string pageSubtitle: {
        if (notificationsOpen) return "最近の通知とアクティビティ";
        switch (detailPage) {
        case "Customize": return "壁紙、デスクトップ、表示設定";
        case "Colors": return "カラーと外観";
        case "Wallpapers": return "壁紙と Wallpaper Engine";
        case "Top Bar": return "ステータス表示と地震情報";
        case "Bar & Weather": return "時計と天気の地域設定";
        case "Capture": return "スクリーンショット、録画、OCR";
        case "Windows": return "ウィンドウと仮想デスクトップ";
        case "Daily Tools": return "メモ、タスク、フォーカス タイマー";
        case "Clipboard": return "コピー履歴とピン留め項目";
        case "Drop Shelf": return "一時的なファイル・URL・テキスト置き場";
        case "Stream Deck": return "明るさ、ページ、5×3 キー設定";
        default: return "";
        }
    }

    function requestBrightness(percent) {
        const clamped = Math.max(1, Math.min(100, Math.round(percent)));
        brightness = clamped;
        pendingBrightness = clamped;
        brightnessUserChanged = true;
        brightnessDebounce.restart();
    }

    function groupNotifications(items) {
        const groups = new Map();
        for (const item of items) {
            if (!groups.has(item.app)) groups.set(item.app, []);
            groups.get(item.app).push(item);
        }
        const result = [];
        groups.forEach(group => group.forEach(item => result.push(item)));
        return result;
    }

    function triggerCapture(mode) {
        if (capturePending) return;
        captureMode = mode || "screenshot";
        capturePending = true;
        if (root.pinned) {
            captureSawActive = false;
            captureHidden = true;
            captureRestoreGuard.restart();
        } else {
            closeTools();
        }
        captureDelay.restart();
    }

    function openSystemPage(pageIndex) {
        dismissIfUnpinned();
        if (root.shellState) root.shellState.openSettingsPage(root.screen, pageIndex);
    }

    Timer {
        id: captureRestoreGuard
        interval: 4000
        onTriggered: {
            if (root.captureHidden && !(root.shellState && root.shellState.captureOverlayActive)) {
                root.captureHidden = false;
                root.captureSawActive = false;
            }
        }
    }

    Connections {
        target: root.shellState
        function onCaptureOverlayActiveChanged() {
            if (!root.captureHidden || !root.shellState) return;
            if (root.shellState.captureOverlayActive) {
                root.captureSawActive = true;
                captureRestoreGuard.stop();
            } else if (root.captureSawActive) {
                root.captureSawActive = false;
                root.captureHidden = false;
            }
        }
    }

    VolumeOsd {
        screen: root.screen
        label: "Brightness"
        percent: Math.max(0, root.brightness)
        muted: false
        available: root.brightness >= 0 && root.brightnessUserChanged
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
            setBrightness.targetValue = String(root.pendingBrightness);
            setBrightness.running = true;
        }
    }
    Process {
        id: setBrightness
        property string targetValue: ""
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/monitor-brightness.py", root.screen?.name ?? "", "set", targetValue]
        onExited: readBrightness.running = true
    }
    Process {
        id: bluetooth
        command: ["bluetoothctl", "show"]
        stdout: StdioCollector { onStreamFinished: root.bluetoothStatus = text.trim() }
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
        id: pairedDevices
        command: ["bluetoothctl", "devices", "Paired"]
        stdout: StdioCollector {
            onStreamFinished: root.pairedBluetooth = text.split("\n").map(line => {
                const m = line.match(/^Device ([0-9a-f:]{17}) (.+)$/i);
                return m ? { address: m[1], name: m[2] } : null;
            }).filter(Boolean)
        }
    }
    Process {
        id: btPowerProc
        onExited: btRefreshDelay.restart()
    }
    Process {
        id: btDeviceProc
        onExited: {
            root.btBusyAddress = "";
            btRefreshDelay.restart();
        }
    }
    Timer {
        id: btRefreshDelay
        interval: 350
        onTriggered: root.refreshBluetooth()
    }
    Process {
        id: wifiRadioProc
        command: ["nmcli", "radio", "wifi"]
        stdout: StdioCollector {
            onStreamFinished: root.wifiRadioEnabled = text.trim() === "enabled"
        }
    }
    Process {
        id: wifiToggleProc
        onExited: {
            if (!wifiRadioProc.running) wifiRadioProc.running = true;
            if (!activeWifi.running) activeWifi.running = true;
        }
    }
    Process {
        id: activeWifi
        command: ["nmcli", "-t", "-f", "ACTIVE,SSID", "device", "wifi"]
        stdout: StdioCollector {
            onStreamFinished: {
                const line = text.split("\n").find(l => l.startsWith("yes:"));
                root.currentSsid = line ? line.slice(4).trim() : "";
            }
        }
    }
    Process {
        id: audioQueryProc
        command: ["python3", "-c",
            "import json,re,subprocess\n"
            + "def run(a):\n"
            + " r=subprocess.run(a,capture_output=True,text=True)\n"
            + " return r.stdout if r.returncode==0 else ''\n"
            + "def_sink=run(['pactl','get-default-sink']).strip()\n"
            + "sinks=[]\n"
            + "try:\n"
            + " for s in json.loads(run(['pactl','-f','json','list','sinks']) or '[]'):\n"
            + "  name=s.get('name','')\n"
            + "  desc=(s.get('description') or name).strip()\n"
            + "  short=re.sub(r'\\s*(アナログ|デジタル)ステレオ.*','',desc)\n"
            + "  short=re.sub(r'\\s*(Analog|Digital) Stereo.*','',short,flags=re.I).strip()\n"
            + "  m_br=re.search(r'\\[([^\\]]+)\\]',desc)\n"
            + "  if 'hdmi' in name.lower() and m_br: short='HDMI · '+m_br.group(1)\n"
            + "  elif len(short)>26: short=short[:25]+'…'\n"
            + "  low=(name+' '+desc).lower()\n"
            + "  icon='audio-headphones-symbolic' if any(k in low for k in ['head','ear','pro x','pods','bud']) else ('video-display-symbolic' if 'hdmi' in low else 'audio-speakers-symbolic')\n"
            + "  sinks.append({'name':name,'label':desc,'shortLabel':short or desc,'icon':icon,'active':name==def_sink})\n"
            + "except Exception: pass\n"
            + "streams=[]\n"
            + "try:\n"
            + " for si in json.loads(run(['pactl','-f','json','list','sink-inputs']) or '[]'):\n"
            + "  props=si.get('properties',{}) or {}\n"
            + "  app=(props.get('application.name') or props.get('node.name') or 'App').strip()\n"
            + "  media=(props.get('media.name') or '').strip()\n"
            + "  vol=si.get('volume',{}) or {}\n"
            + "  pcts=[]\n"
            + "  for ch in vol.values():\n"
            + "   if isinstance(ch,dict) and 'value_percent' in ch:\n"
            + "    mm=re.search(r'(\\d+)',str(ch['value_percent']))\n"
            + "    if mm: pcts.append(int(mm.group(1)))\n"
            + "  pct=min(100,round(sum(pcts)/len(pcts))) if pcts else 100\n"
            + "  streams.append({'index':int(si.get('index',0)),'app':app,'media':media if media and media!=app else '','percent':pct,'mute':bool(si.get('mute',False))})\n"
            + "except Exception: pass\n"
            + "print(json.dumps({'defaultSink':def_sink,'sinks':sinks,'streams':streams},ensure_ascii=False))\n"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text.trim());
                    root.defaultSinkName = data.defaultSink || "";
                    root.audioSinks = Array.isArray(data.sinks) ? data.sinks : [];
                    root.audioStreams = Array.isArray(data.streams) ? data.streams : [];
                    const active = root.audioSinks.find(s => s.active);
                    root.activeSinkLabel = active ? active.shortLabel : "";
                } catch (_) {}
            }
        }
    }
    Process {
        id: sinkSwitchProc
        onExited: root.refreshAudioDetails()
    }
    Timer {
        interval: 2200
        repeat: true
        running: root.opened && !root.alertsOnly && !root.detailPage && root.audioDrawerOpen && !root.captureHidden
        onTriggered: root.refreshAudioDetails()
    }

    Timer {
        id: cityDebounce
        interval: 320
        onTriggered: if (root.cfg) root.cfg.searchCity(weatherCityInput.text)
    }

    onDetailPageChanged: {
        if (opened && !notificationsOpen) {
            detailMotion.fromX = navigatingBack ? -26 : 30;
            headerMotion.fromX = navigatingBack ? -12 : 14;
            detailMotion.restart();
            headerMotion.restart();
            navigatingBack = false;
        }
        if (detailPage === "Bar & Weather" && root.cfg) {
            weatherCityInput.text = root.cfg.weatherCity;
            root.cfg.citySuggestions = [];
        }
        if (detailPage === "Drop Shelf" && root.shellState) {
            root.shellState.refreshShelfMeta();
        }
    }

    Timer {
        id: captureDelay
        interval: 270
        onTriggered: {
            root.capturePending = false;
            if (root.shellState) root.shellState.openCapture(root.captureMode);
        }
    }

    onOpenedChanged: if (opened) {
        if (_pendingOpenPage) {
            detailPage = _pendingOpenPage;
            _pendingOpenPage = "";
        } else if (!pinned) {
            detailPage = "";
        }
        if (alertsOnly) {
            if (shellState) shellState.unreadNotifications = 0;
        } else {
            brightnessUserChanged = false;
            if (!readBrightness.running) readBrightness.running = true;
            refreshBluetooth();
            if (!wifiRadioProc.running) wifiRadioProc.running = true;
            if (networkLabel === "WIFI" && !activeWifi.running) activeWifi.running = true;
            refreshAudioDetails();
            if (root.shellState) root.shellState.refreshShelfMeta();
        }
    }

    function toggle() {
        if (opened) closeTools();
        else openTools();
    }

    function openTools() {
        closeTimer.stop();
        closing = false;
        captureHidden = false;
        captureSawActive = false;
        opened = true;
    }

    function openDropShelf() {
        if (alertsOnly) return;
        _pendingOpenPage = "Drop Shelf";
        if (opened) {
            detailPage = "Drop Shelf";
            _pendingOpenPage = "";
        } else {
            openTools();
        }
        if (root.shellState) root.shellState.refreshShelfMeta();
    }

    function toggleDropShelf() {
        if (alertsOnly) return;
        if (opened && detailPage === "Drop Shelf") {
            closeTools();
        } else {
            openDropShelf();
        }
    }

    function dismissIfUnpinned() {
        if (!pinned) closeTools();
    }

    function closeTools() {
        if (!opened) return;
        pinned = false;
        captureHidden = false;
        captureSawActive = false;
        opened = false;
        closing = true;
        closeTimer.restart();
    }

    function togglePin() {
        if (alertsOnly) return;
        if (!opened) openTools();
        pinned = !pinned;
    }

    // Dedicated left-edge layer-shell reservation window (atomic Hyprland exclusiveZone)
    PanelWindow {
        id: dockZoneWindow
        screen: root.screen
        visible: root.dockOccupied
        anchors { left: true; top: true; bottom: true }
        implicitWidth: root.syncedDockWidth
        exclusiveZone: root.dockOccupied ? root.syncedDockWidth : 0
        color: "transparent"
        focusable: false
        mask: Region { width: 0; height: 0 }
        WlrLayershell.layer: WlrLayer.Top
    }

    visible: (opened || closing) && !fullscreenActive && !captureHidden
    anchors { left: true; right: true; top: true; bottom: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: opened && !captureHidden && (detailPage === "Daily Tools" || detailPage === "Clipboard" || detailPage === "Drop Shelf" || detailPage === "Bar & Weather") ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "win11-acrylic"
    mask: (root.opened && !root.captureHidden) ? (root.alertsOnly ? null : panelInput) : emptyInput
    Region { id: panelInput; item: panel }
    Region { id: emptyInput; width: 0; height: 0 }

    MouseArea {
        anchors.fill: parent
        enabled: root.alertsOnly && root.opened
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: root.closeTools()
    }
    IpcHandler {
        target: (root.alertsOnly ? "alerts_" : "quickTools_") + (root.screen?.name ?? "unknown")
        function toggle(): void { root.toggle(); }
        function open(): void { root.openTools(); }
        function openDropShelf(): void { root.openDropShelf(); }
        function toggleDropShelf(): void { root.toggleDropShelf(); }
        function close(): void { root.closeTools(); }
        function togglePin(): void { root.togglePin(); }
        function pin(): void { if (!root.alertsOnly) { root.openTools(); root.pinned = true; } }
        function unpin(): void { root.pinned = false; }
    }

    Timer {
        id: closeTimer
        interval: Theme.motion.exit + 20
        onTriggered: root.closing = false
    }

    Item {
        id: reveal
        readonly property real screenW: root.screen ? root.screen.width : parent.width
        readonly property real maxAllowedWidth: Math.max(root.minPanelWidth, Math.min(root.maxPanelWidth, screenW - Theme.shape.railWidth - 64))
        readonly property real panelWidth: root.alertsOnly
            ? Math.min(392, Math.max(1, screenW - Theme.shape.railWidth - 16))
            : Math.max(1, Math.min(root.desiredPanelWidth, maxAllowedWidth))
        onPanelWidthChanged: {
            if (root.resizing || root.widthResetting) {
                if (!dockWidthThrottle.running) dockWidthThrottle.start();
            } else {
                dockWidthThrottle.stop();
                root.flushDockWidth();
            }
        }
        property real slideWidth: root.opened ? panelWidth : 0
        readonly property real slideRatio: panelWidth > 0 ? Math.max(0, Math.min(1, slideWidth / panelWidth)) : 0
        readonly property real activeConcave: root.concaveRadius * slideRatio
        Behavior on slideWidth {
            enabled: !root.alertsOnly && !root.resizing && !root.widthResetting
            NumberAnimation {
                duration: root.opened ? Theme.motion.flyoutEnter : Theme.motion.flyoutExit
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.opened ? Theme.motion.enterCurve : Theme.motion.exitCurve
            }
        }
        x: root.alertsOnly ? (parent.width - panelWidth - 12) : 12
        anchors.top: parent.top
        anchors.topMargin: 12
        height: root.alertsOnly ? Math.min(560, parent.height - Theme.shape.taskbarHeight - 24) : (parent.height - Theme.shape.taskbarHeight - 24)
        width: root.alertsOnly ? panelWidth : (slideWidth + activeConcave)
        clip: !root.alertsOnly
    }

    Item {
        id: panel
        parent: reveal
        x: root.alertsOnly ? 0 : (reveal.slideWidth - width)
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: reveal.panelWidth
        opacity: root.alertsOnly ? (root.opened ? 1.0 : 0.0) : 1.0
        scale: root.alertsOnly ? (root.opened ? 1.0 : 0.96) : 1.0
        transformOrigin: root.alertsOnly ? Item.TopRight : Item.Left
        transform: Translate {
            x: root.alertsOnly ? (root.opened ? 0 : 18) : 0
            y: root.alertsOnly ? (root.opened ? 0 : -10) : 0
            Behavior on x {
                enabled: root.alertsOnly
                NumberAnimation {
                    duration: root.opened ? Theme.motion.flyoutEnter : Theme.motion.flyoutExit
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.opened ? Theme.motion.enterCurve : Theme.motion.exitCurve
                }
            }
            Behavior on y {
                enabled: root.alertsOnly
                NumberAnimation {
                    duration: root.opened ? Theme.motion.flyoutEnter : Theme.motion.flyoutExit
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.opened ? Theme.motion.enterCurve : Theme.motion.exitCurve
                }
            }
        }
        Behavior on opacity {
            enabled: root.alertsOnly
            NumberAnimation {
                duration: root.opened ? 140 : Theme.motion.flyoutExit
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.opened ? Theme.motion.enterCurve : Theme.motion.exitCurve
            }
        }
        Behavior on scale {
            enabled: root.alertsOnly
            NumberAnimation {
                duration: root.opened ? Theme.motion.flyoutEnter : Theme.motion.flyoutExit
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.opened ? Theme.motion.enterCurve : Theme.motion.exitCurve
            }
        }

        // Alerts popup background (standard rounded floating sheet)
        // Authentic Windows 11 Acrylic Panel Surface (8px radius, luminous translucent blur, crisp 1px glass rim)
        Rectangle {
            anchors.fill: parent
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline
            clip: true
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 4; rightMargin: 4 }
                height: 1; color: "#1cffffff"
            }
        }

        // Hidden shim preserving dockShimmer animation target compatibility
        Item { id: dockShimmer; visible: false; property real bloomScale: 1.0 }

        ParallelAnimation {
            id: dockLockAnim
            SequentialAnimation {
                NumberAnimation { target: dockShimmer; property: "bloomScale"; from: 0.18; to: 1.0; duration: 360; easing.type: Easing.OutCubic }
            }
            SequentialAnimation {
                PauseAnimation { duration: 110 }
                NumberAnimation { target: dockShimmer; property: "opacity"; from: 0.0; to: 0.55; duration: 150; easing.type: Easing.OutCubic }
                NumberAnimation { target: dockShimmer; property: "opacity"; from: 0.55; to: 0.0; duration: 340; easing.type: Easing.OutCubic }
            }
            SequentialAnimation {
                NumberAnimation { target: toolsControl; property: "scale"; to: 0.992; duration: 110; easing.type: Easing.OutCubic }
                NumberAnimation { target: toolsControl; property: "scale"; to: 1.0; duration: 280; easing.type: Easing.OutCubic}
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.alertsOnly
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        }

        Dialog {
            id: translationConsent
            anchors.centerIn: parent
            width: parent.width - 28
            height: 196
            modal: true
            palette.window: LivePalette.color.surfaceContainer
            palette.button: LivePalette.color.surfaceContainerHigh
            palette.windowText: LivePalette.color.onSurface
            palette.buttonText: LivePalette.color.onSurface
            title: "Translate Screen Text"
            standardButtons: Dialog.Ok | Dialog.Cancel
            contentItem: Label {
                text: "The text recognized in the area you select will be sent to Google Translate. The screenshot is not uploaded."
                wrapMode: Text.Wrap
            }
            onAccepted: root.triggerCapture("translate")
        }

        Control {
            id: toolsControl
            anchors.fill: parent
            padding: 18
            clip: true
            opacity: root.alertsOnly ? 1.0 : Math.min(1.0, Math.pow(reveal.slideRatio, 0.72))
            transform: Translate {
                x: root.alertsOnly ? 0 : (1.0 - reveal.slideRatio) * -14
            }
            font.family: toolsFont.status === FontLoader.Ready ? toolsFont.name : Qt.application.font.family
            palette.window: LivePalette.color.surfaceContainer
            palette.base: LivePalette.color.surface
            palette.button: LivePalette.color.surfaceContainerHigh
            palette.windowText: LivePalette.color.onSurface
            palette.buttonText: LivePalette.color.onSurface
            palette.text: LivePalette.color.onSurface
            palette.highlight: LivePalette.color.primaryContainer
            palette.highlightedText: LivePalette.color.onSurface
            palette.placeholderText: LivePalette.color.onSurfaceVariant

            Item { id: toolsFont; visible: false; readonly property int status: 0; readonly property string name: "Yu Gothic UI" }

            Keys.onEscapePressed: {
                if (root.detailPage) root.navigateBack();
                else root.dismissIfUnpinned();
            }

            contentItem: ColumnLayout {
                spacing: 14

                // ================= HEADER =================
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Item {
                        Layout.preferredWidth: root.detailPage ? 38 : 0
                        Layout.preferredHeight: 38
                        clip: false
                        visible: Layout.preferredWidth > 1 || backBtn.opacity > 0.01
                        Behavior on Layout.preferredWidth {
                            NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic}
                        }
                        HeaderIconButton {
                            id: backBtn
                            anchors.centerIn: parent
                            iconName: "go-previous-symbolic"
                            label: "Back"
                            opacity: root.detailPage ? 1.0 : 0.0
                            scale: root.detailPage ? 1.0 : 0.55
                            enabled: !!root.detailPage
                            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                            onClicked: root.navigateBack()
                        }
                    }

                    ColumnLayout {
                        id: headerTitleCol
                        Layout.fillWidth: true
                        spacing: 2
                        transform: Translate { id: headerTx }
                        ParallelAnimation {
                            id: headerMotion
                            property real fromX: 14
                            NumberAnimation { target: headerTitleCol; property: "opacity"; from: 0.35; to: 1.0; duration: Theme.motion.fast + 20; easing.type: Easing.OutCubic }
                            NumberAnimation { target: headerTx; property: "x"; from: headerMotion.fromX; to: 0; duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic}
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                Layout.fillWidth: true
                                text: {
                                    if (root.notificationsOpen) return "通知";
                                    if (root.detailPage === "Daily Tools") return "メモ・タスク・タイマー";
                                    if (root.detailPage === "Clipboard") return "クリップボード履歴";
                                    if (root.detailPage === "Drop Shelf") return "ファイル置き場";
                                    if (root.detailPage === "Capture") return "切り取りとスケッチ";
                                    return root.detailPage || "クイック ツール";
                                }
                                font.family: Theme.font.ui
                                font.weight: Font.DemiBold
                                color: Theme.color.onSurface
                                font.pixelSize: 18
                                elide: Text.ElideRight
                            }

                            // Compact Win11 Pinned indicator pill (appears when docked)
                            Rectangle {
                                id: pinnedBadge
                                visible: !root.alertsOnly && root.dockOccupied
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: pinnedBadgeRow.implicitWidth + 12
                                implicitHeight: 20
                                radius: 4
                                color: Theme.color.primaryContainer

                                Row {
                                    id: pinnedBadgeRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    Rectangle {
                                        width: 5; height: 5; radius: 2.5
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: Theme.color.primary
                                    }
                                    Text {
                                        text: "固定"
                                        font.family: Theme.font.ui
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        color: Theme.color.primary
                                    }
                                }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: root.pageSubtitle
                            font.family: toolsFont.name || Qt.application.font.family
                            color: LivePalette.color.onSurfaceVariant
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                    }

                    // Authentic Windows 11 Header Icon Buttons (Pin + Close)
                    Row {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 4

                        Rectangle {
                            id: pinBtn
                            visible: !root.alertsOnly
                            width: 32
                            height: 32
                            radius: 4
                            color: root.pinned
                                ? (pinMouse.containsMouse ? Theme.color.primaryHover : Theme.color.primary)
                                : (pinMouse.pressed ? Theme.color.surfacePressed : (pinMouse.containsMouse ? Theme.color.surfaceHover : "transparent"))
                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                            FluentIcon {
                                id: pinGlyph
                                anchors.centerIn: parent
                                implicitWidth: 14
                                implicitHeight: 14
                                name: "pin"
                                tint: root.pinned ? Theme.color.onPrimary : Theme.color.onSurface
                                property real plungeY: 0
                                transform: Translate { y: pinGlyph.plungeY }
                            }

                            SequentialAnimation {
                                id: pinPlungeAnim
                                NumberAnimation { target: pinGlyph; property: "plungeY"; to: 2; duration: 90; easing.type: Easing.OutCubic }
                                NumberAnimation { target: pinGlyph; property: "plungeY"; to: 0; duration: 150; easing.type: Easing.OutCubic }
                            }

                            MouseArea {
                                id: pinMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                Accessible.name: root.pinned ? "固定解除" : "画面端に固定"
                                onClicked: root.pinned = !root.pinned
                            }
                        }

                        Rectangle {
                            width: 32
                            height: 32
                            radius: 4
                            color: closeToolsM.pressed ? Theme.color.surfacePressed : (closeToolsM.containsMouse ? Theme.color.surfaceHover : "transparent")
                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                            FluentIcon {
                                anchors.centerIn: parent
                                implicitWidth: 12
                                implicitHeight: 12
                                name: "close"
                                tint: Theme.color.onSurface
                            }

                            MouseArea {
                                id: closeToolsM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                Accessible.name: "閉じる"
                                onClicked: root.closeTools()
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Qt.alpha(LivePalette.color.outlineVariant, 0.45)
                }

                // ================= CONTENT =================
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    Item {
                        id: pageContent
                        anchors.fill: parent
                        transform: Translate { id: pageOffset }

                        ParallelAnimation {
                            id: detailMotion
                            property real fromX: 30
                            NumberAnimation {
                                target: pageContent; property: "opacity"
                                from: 0.0; to: 1.0
                                duration: Theme.motion.fast + 30; easing.type: Easing.OutCubic
                            }
                            NumberAnimation {
                                target: pageContent; property: "scale"
                                from: 0.962; to: 1.0
                                duration: Theme.motion.spatial; easing.type: Easing.OutCubic
                            }
                            NumberAnimation {
                                target: pageOffset; property: "x"
                                from: detailMotion.fromX; to: 0
                                duration: Theme.motion.spatial; easing.type: Easing.OutCubic
                            }
                        }

                        // ================= VIEW: QUICK TOOLS HOME =================
                        ScrollView {
                            anchors.fill: parent
                            opacity: !root.notificationsOpen && !root.detailPage ? 1 : 0
                            visible: opacity > 0
                            enabled: !root.notificationsOpen && !root.detailPage
                            contentWidth: availableWidth
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                            ColumnLayout {
                                width: parent.width
                                spacing: 14

                                // 1. Snipping & Capture Quick Strip (Windows 11 style 4-button row)
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: "切り取りとスケッチ"
                                            font.family: Theme.font.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                                            color: Theme.color.onSurfaceVariant
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: "詳細 ›"
                                            font.family: Theme.font.ui; font.pixelSize: 11; color: Theme.color.primary
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.detailPage = "Capture" }
                                        }
                                    }

                                    GridLayout {
                                        Layout.fillWidth: true
                                        columns: 4
                                        columnSpacing: 6

                                        Repeater {
                                            model: [
                                                { id: "screenshot", label: "切り取り", icon: "snip" },
                                                { id: "record", label: "画面録画", icon: "record" },
                                                { id: "ocr", label: "文字認識", icon: "search" },
                                                { id: "quicksave", label: "すぐ保存", icon: "camera" }
                                            ]
                                            delegate: Rectangle {
                                                id: capBtn
                                                required property var modelData
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 62
                                                radius: Theme.shape.cardRadius
                                                color: capM.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceCard
                                                border.width: 1; border.color: Theme.color.outlineVariant
                                                Behavior on color { ColorAnimation { duration: 90 } }

                                                Column {
                                                    anchors.centerIn: parent
                                                    spacing: 5
                                                    FluentIcon {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        implicitWidth: 18; implicitHeight: 18
                                                        name: capBtn.modelData.icon
                                                        tint: Theme.color.onSurface
                                                    }
                                                    Text {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        text: capBtn.modelData.label
                                                        font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface
                                                    }
                                                }
                                                MouseArea {
                                                    id: capM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.triggerCapture(capBtn.modelData.id)
                                                }
                                            }
                                        }
                                    }
                                }

                                // 2. Drop Shelf Clean Windows 11 Card
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: dropCol.implicitHeight + 24
                                    radius: Theme.shape.cardRadius
                                    color: globalDropArea.containsDrag ? Theme.color.primaryContainer : Theme.color.surfaceCard
                                    border.width: 1
                                    border.color: globalDropArea.containsDrag ? Theme.color.primary : Theme.color.outlineVariant
                                    Behavior on color { ColorAnimation { duration: 100 } }

                                    ColumnLayout {
                                        id: dropCol
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 8

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "folder"; tint: Theme.color.primary }
                                            Text {
                                                Layout.fillWidth: true
                                                text: globalDropArea.containsDrag ? "離してファイル置き場に追加" : "ファイル置き場 (Drop Shelf)"
                                                font.family: Theme.font.ui; font.pixelSize: Theme.type.bodyStrong; font.weight: Font.DemiBold; color: Theme.color.onSurface
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                visible: (root.shellState?.shelfItems?.length ?? 0) > 0
                                                text: String(root.shellState.shelfItems.length) + " 件"
                                                font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; color: Theme.color.onSurfaceMuted
                                            }
                                            Rectangle {
                                                width: 26; height: 26; radius: Theme.shape.controlRadius
                                                color: dropPasteM.containsMouse ? Theme.color.surfaceHover : "transparent"
                                                FluentIcon { anchors.centerIn: parent; implicitWidth: 14; implicitHeight: 14; name: "clipboard"; tint: Theme.color.onSurfaceVariant }
                                                MouseArea {
                                                    id: dropPasteM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        if (root.shellState && root.shellState.addShelfFromClipboard())
                                                            root.triggerShelfToast("クリップボードから追加しました");
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            visible: (root.shellState?.shelfItems?.length ?? 0) === 0
                                            text: "ファイル・URL・テキストをドラッグ＆ドロップして一時保管できます"
                                            font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; color: Theme.color.onSurfaceMuted
                                            wrapMode: Text.Wrap; Layout.fillWidth: true
                                        }

                                        ColumnLayout {
                                            visible: (root.shellState?.shelfItems?.length ?? 0) > 0
                                            Layout.fillWidth: true
                                            spacing: 4

                                            Repeater {
                                                model: root.shellState ? root.shellState.shelfItems.slice(0, 3) : []
                                                delegate: Rectangle {
                                                    id: shelfRow
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: 34
                                                    radius: Theme.shape.controlRadius
                                                    color: shRowM.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                                                    border.width: 1; border.color: Theme.color.outlineVariant

                                                    RowLayout {
                                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                                        FluentIcon { implicitWidth: 14; implicitHeight: 14; name: shelfRow.modelData.kind === "image" ? "camera" : "folder"; tint: Theme.color.onSurfaceVariant }
                                                        Text {
                                                            Layout.fillWidth: true
                                                            text: String(shelfRow.modelData.title || shelfRow.modelData.value || "")
                                                            font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurface; elide: Text.ElideRight
                                                        }
                                                    }
                                                    MouseArea {
                                                        id: shRowM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                        onClicked: root.detailPage = "Drop Shelf"
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // 3. Utilities & Direct Links to Unified Windows 11 Settings
                                Text {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 2
                                    text: "ユーティリティ"
                                    font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; font.weight: Font.DemiBold
                                    color: Theme.color.onSurfaceMuted
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    SettingsCard {
                                        Layout.fillWidth: true
                                        iconName: "preferences-system-time-symbolic"
                                        title: "メモ・タスク・タイマー"
                                        subtitle: (root.shellState?.focusTimerActive) ? ("実行中: " + root.shellState.formatTimerClock(root.shellState.focusTimerSeconds)) : "ノート、ToDo、フォーカス タイマー"
                                        showChevron: true
                                        onClicked: root.detailPage = "Daily Tools"
                                    }
                                    SettingsCard {
                                        Layout.fillWidth: true
                                        iconName: "edit-paste-symbolic"
                                        title: "クリップボード履歴"
                                        subtitle: (root.shellState?.clipboardHistory?.length ?? 0) + " 件のコピー履歴"
                                        showChevron: true
                                        onClicked: root.detailPage = "Clipboard"
                                    }
                                    SettingsCard {
                                        Layout.fillWidth: true
                                        iconName: "folder-symbolic"
                                        title: "ファイル置き場を開く"
                                        subtitle: "ドラッグ＆ドロップ一時保管トレイ"
                                        showChevron: true
                                        onClicked: root.detailPage = "Drop Shelf"
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 4
                                    text: "設定（Windows 設定で開く）"
                                    font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; font.weight: Font.DemiBold
                                    color: Theme.color.onSurfaceMuted
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4

                                    SettingsCard {
                                        Layout.fillWidth: true
                                        iconName: "preferences-system-symbolic"
                                        title: "システム設定を開く"
                                        subtitle: "サウンド、ディスプレイ、通知、電源、クリップボード"
                                        showChevron: true
                                        onClicked: root.openSystemPage(0)
                                    }
                                    SettingsCard {
                                        Layout.fillWidth: true
                                        iconName: "display-brightness-symbolic"
                                        title: "Stream Deck MK.2・デバイス"
                                        subtitle: "Bluetooth とデバイス設定で開く"
                                        showChevron: true
                                        onClicked: root.openSystemPage(1)
                                    }
                                    SettingsCard {
                                        Layout.fillWidth: true
                                        iconName: "emblem-system-symbolic"
                                        title: "個人用設定・壁紙"
                                        subtitle: "Wallpaper Engine、タスクバー、天気の地域"
                                        showChevron: true
                                        onClicked: root.openSystemPage(3)
                                    }
                                }

                                Item { implicitHeight: 8 }
                            }
                        }

                        // ================= DETAIL: CUSTOMIZE (DOTFILES HUB) =================
                        ScrollView {
                            anchors.fill: parent
                            visible: root.detailPage === "Customize"
                            contentWidth: availableWidth
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                            ColumnLayout {
                                width: parent.width
                                spacing: 8

                                Text {
                                    text: "Appearance & shell"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: LivePalette.color.onSurfaceVariant
                                }

                                ToolCard {
                                    Layout.fillWidth: true
                                    iconName: "applications-graphics-symbolic"
                                    title: "Colors"
                                    subtitle: "Material You dynamic theme & presets"
                                    onClicked: root.detailPage = "Colors"
                                }
                                ToolCard {
                                    Layout.fillWidth: true
                                    iconName: "image-x-generic-symbolic"
                                    title: "Wallpapers"
                                    subtitle: "Desktop backgrounds across displays"
                                    onClicked: root.detailPage = "Wallpapers"
                                }
                                ToolCard {
                                    Layout.fillWidth: true
                                    iconName: "view-more-symbolic"
                                    title: "Top Bar"
                                    subtitle: "Dynamic Island, AI Usage & Earthquake"
                                    onClicked: root.detailPage = "Top Bar"
                                }
                                ToolCard {
                                    Layout.fillWidth: true
                                    iconName: "preferences-desktop-theme-symbolic"
                                    title: "Bar & Weather"
                                    subtitle: "Rail toggles, clock & weather location"
                                    onClicked: root.detailPage = "Bar & Weather"
                                }

                                Text {
                                    Layout.topMargin: 6
                                    text: "Desktop"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: LivePalette.color.onSurfaceVariant
                                }

                                ToggleRow {
                                    Layout.fillWidth: true
                                    iconName: "user-desktop-symbolic"
                                    title: "Desktop Files"
                                    subtitle: "Show ~/Desktop icons & shortcuts"
                                    checked: root.shellState?.desktopIcons ?? false
                                    onToggled: if (root.shellState) root.shellState.setDesktopIcons(!root.shellState.desktopIcons)
                                }

                                Item { implicitHeight: 8 }
                            }
                        }

                        // ================= DETAIL: COLORS (DOTFILES) =================
                        ColumnLayout {
                            anchors.fill: parent
                            visible: root.detailPage === "Colors"
                            spacing: 12

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                rowSpacing: 10
                                columnSpacing: 10

                                Repeater {
                                    model: [
                                        { label: "Wallpaper Auto", mode: "auto", color: "#b8a6d9", desc: "Dynamic from image" },
                                        { label: "Sakura Pink",    mode: "pink", color: "#ffb0ca", desc: "Gentle pink accent" },
                                        { label: "Sky Blue",       mode: "blue", color: "#a9c7ff", desc: "Cool serene blue" },
                                        { label: "Forest Green",   mode: "green", color: "#a6d0a0", desc: "Natural soft green" }
                                    ]
                                    delegate: Rectangle {
                                        id: palTile
                                        required property var modelData
                                        readonly property bool selected: root.cfg && root.cfg.paletteMode === modelData.mode
                                        Layout.fillWidth: true
                                        implicitHeight: 112
                                        radius: 4
                                        color: selected ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutCubic} }
                                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }

                                        Rectangle {
                                            anchors.fill: parent; radius: parent.radius; color: LivePalette.color.onSurface
                                            opacity: pMouse.pressed ? 0.12 : pMouse.containsMouse ? 0.08 : 0
                                            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                                        }

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 14
                                            spacing: 6

                                            Rectangle {
                                                width: 34; height: 34; radius: 6
                                                color: palTile.modelData.color
                                                Text {
                                                    anchors.centerIn: parent
                                                    visible: scale > 0.01
                                                    scale: palTile.selected ? 1.0 : 0.0
                                                    text: "✓"
                                                    font.pixelSize: 15
                                                    font.weight: Font.Bold
                                                    color: "#1b2636"
                                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                                                }
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: palTile.modelData.label
                                                font.pixelSize: 13
                                                font.weight: palTile.selected ? Font.DemiBold : Font.Medium
                                                color: LivePalette.color.onSurface
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: palTile.modelData.desc
                                                font.pixelSize: 11
                                                color: LivePalette.color.onSurfaceVariant
                                                elide: Text.ElideRight
                                            }
                                        }

                                        MouseArea {
                                            id: pMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: if (root.cfg) root.cfg.applyPalette(palTile.modelData.mode)
                                        }
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                font.pixelSize: 11
                                color: root.cfg && root.cfg.paletteFailed ? LivePalette.color.error : LivePalette.color.onSurfaceVariant
                                text: root.cfg && root.cfg.paletteFailed
                                    ? "Failed to generate palette. Reverting."
                                    : "Automatically syncs Quickshell, Hyprland, Kitty, Fcitx5, Qt6, and GTK3/4."
                            }
                            Item { Layout.fillHeight: true }
                        }

                        // ================= DETAIL: WALLPAPERS (DOTFILES) =================
                        ColumnLayout {
                            anchors.fill: parent
                            visible: root.detailPage === "Wallpapers"
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                SettingsActionButton {
                                    Layout.fillWidth: true
                                    primary: true
                                    iconName: "document-open-symbolic"
                                    text: root.cfg && root.cfg.pickingFile ? "Opening Picker…" : "Choose File…"
                                    enabled: !(root.cfg && root.cfg.pickingFile)
                                    onClicked: if (root.cfg) root.cfg.chooseFile("wallpaper")
                                }
                                SettingsActionButton {
                                    visible: !!(root.shellState && root.shellState.wallpaperPath)
                                    iconName: "edit-delete-symbolic"
                                    text: "Clear"
                                    onClicked: if (root.shellState) root.shellState.setWallpaper("")
                                }
                            }

                            WallpaperBrowser {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                selected: root.shellState?.wallpaperPath ?? ""
                                muted: root.shellState?.wallpaperMuted ?? true
                                targetFps: root.shellState?.wallpaperFps ?? 30
                                onChosen: path => { if (root.shellState) root.shellState.setWallpaper(path); }
                                onMuteToggled: m => { if (root.shellState) root.shellState.setWallpaperMuted(m); }
                                onFpsChosen: f => { if (root.shellState) root.shellState.setWallpaperFps(f); }
                            }
                        }

                        // ================= DETAIL: TOP BAR (DOTFILES) =================
                        ScrollView {
                            anchors.fill: parent
                            visible: root.detailPage === "Top Bar"
                            contentWidth: availableWidth
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                            ColumnLayout {
                                width: parent.width
                                spacing: 14

                                Text {
                                    text: "Left island widget"
                                    font.pixelSize: 12; font.weight: Font.DemiBold
                                    color: LivePalette.color.onSurfaceVariant
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: [
                                            { mode: "music",      title: "Music & Window",     sub: "Now playing or active title", icon: "audio-x-generic-symbolic" },
                                            { mode: "earthquake", title: "Earthquake Monitor", sub: "Latest JMA seismic report",   icon: "dialog-warning-symbolic" },
                                            { mode: "none",       title: "Hidden",             sub: "Keep left slot empty",        icon: "view-conceal-symbolic" },
                                            { mode: "custom",     title: "Custom QML",         sub: "External island component",   icon: "applications-engineering-symbolic" }
                                        ]
                                        delegate: ToolCard {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            iconName: modelData.icon
                                            title: modelData.title
                                            subtitle: modelData.sub
                                            active: root.cfg && root.cfg.islandDisplay === modelData.mode
                                            badge: active ? "Active" : ""
                                            onClicked: {
                                                if (!root.cfg) return;
                                                if (modelData.mode === "custom" && !root.cfg.islandPlugin) {
                                                    root.cfg.chooseFile("plugin");
                                                    return;
                                                }
                                                root.cfg.setIslandDisplay(modelData.mode);
                                            }
                                        }
                                    }

                                    SettingsActionButton {
                                        visible: !!(root.cfg && root.cfg.islandDisplay === "custom")
                                        Layout.fillWidth: true
                                        iconName: "document-open-symbolic"
                                        text: root.cfg && root.cfg.islandPlugin ? "Change Custom QML…" : "Choose Custom QML…"
                                        onClicked: if (root.cfg) root.cfg.chooseFile("plugin")
                                    }
                                }

                                Text {
                                    text: "AI usage indicator"
                                    font.pixelSize: 12; font.weight: Font.DemiBold
                                    color: LivePalette.color.onSurfaceVariant
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Repeater {
                                        model: [
                                            { label: "Auto",         value: "auto" },
                                            { label: "Codex",        value: "codex" },
                                            { label: "Antigravity",  value: "antigravity" },
                                            { label: "Opencode",     value: "opencode" },
                                            { label: "Claude",       value: "claude" },
                                            { label: "Mistral",      value: "mistral" },
                                            { label: "Command Code", value: "command-code" },
                                            { label: "Gemini",       value: "gemini" }
                                        ]
                                        delegate: Rectangle {
                                            id: aiChip
                                            required property var modelData
                                            readonly property bool selected: root.cfg && root.cfg.quotaProvider === modelData.value
                                            height: 32; radius: 4; width: aiChipRow.implicitWidth + 20
                                            color: selected ? LivePalette.color.primaryContainer : "transparent"
                                            border.width: selected ? 0 : 1; border.color: LivePalette.color.outlineVariant
                                            Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                                            Row {
                                                id: aiChipRow; anchors.centerIn: parent; spacing: 6
                                                ProviderIcon { width: 13; height: 13; anchors.verticalCenter: parent.verticalCenter; providerId: aiChip.modelData.value; tint: aiChip.selected ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant }
                                                Text { anchors.verticalCenter: parent.verticalCenter; text: aiChip.modelData.label; font.pixelSize: 12; font.weight: aiChip.selected ? Font.DemiBold : Font.Medium; color: aiChip.selected ? LivePalette.color.primary : LivePalette.color.onSurface }
                                            }
                                            MouseArea { id: aiChipMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.cfg) root.cfg.setQuotaProvider(aiChip.modelData.value) }
                                        }
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Repeater {
                                        model: [
                                            { label: "30 s", value: 30 }, { label: "1 min", value: 60 },
                                            { label: "5 min", value: 300 }, { label: "15 min", value: 900 }
                                        ]
                                        delegate: Rectangle {
                                            id: qiChip
                                            required property var modelData
                                            readonly property bool selected: !!(root.cfg && Number(root.cfg.quotaInterval) === modelData.value)
                                            height: 30; radius: 4; width: qiTxt.implicitWidth + 22
                                            color: selected ? LivePalette.color.primaryContainer : "transparent"
                                            border.width: selected ? 0 : 1; border.color: LivePalette.color.outlineVariant
                                            Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                                            Text { id: qiTxt; anchors.centerIn: parent; text: qiChip.modelData.label; font.pixelSize: 11; font.weight: qiChip.selected ? Font.DemiBold : Font.Medium; color: qiChip.selected ? LivePalette.color.primary : LivePalette.color.onSurface }
                                            MouseArea { id: qiChipMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.cfg) root.cfg.setQuotaInterval(qiChip.modelData.value) }
                                        }
                                    }
                                }

                                Text {
                                    text: "Earthquake updates"
                                    font.pixelSize: 12; font.weight: Font.DemiBold
                                    color: LivePalette.color.onSurfaceVariant
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Repeater {
                                        model: [
                                            { label: "Realtime (WS)", value: 0 },
                                            { label: "30 s", value: 30 },
                                            { label: "1 min", value: 60 },
                                            { label: "5 min", value: 300 }
                                        ]
                                        delegate: Rectangle {
                                            id: eqChip
                                            required property var modelData
                                            readonly property bool selected: root.cfg && root.cfg.earthquakeInterval === modelData.value
                                            height: 32; radius: 4; width: eqTxt.implicitWidth + 22
                                            color: selected ? LivePalette.color.primaryContainer : "transparent"
                                            border.width: selected ? 0 : 1; border.color: LivePalette.color.outlineVariant
                                            Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                                            Text { id: eqTxt; anchors.centerIn: parent; text: (eqChip.selected ? "✓ " : "") + eqChip.modelData.label; font.pixelSize: 12; font.weight: eqChip.selected ? Font.DemiBold : Font.Medium; color: eqChip.selected ? LivePalette.color.primary : LivePalette.color.onSurface }
                                            MouseArea { id: eqChipMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.cfg) root.cfg.setEarthquakeInterval(eqChip.modelData.value) }
                                        }
                                    }
                                }

                                Item { implicitHeight: 8 }
                            }
                        }

                        // ================= DETAIL: BAR & WEATHER (DOTFILES) =================
                        ScrollView {
                            anchors.fill: parent
                            visible: root.detailPage === "Bar & Weather"
                            contentWidth: availableWidth
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                            ColumnLayout {
                                width: parent.width
                                spacing: 10

                                Text {
                                    text: "Super key (Windows key)"
                                    font.pixelSize: 12; font.weight: Font.DemiBold
                                    color: LivePalette.color.onSurfaceVariant
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: [
                                            { mode: "overview",  title: "Workspace Overview", sub: "3モニターのWS・ウィンドウ俯瞰＆ドラッグ移動", icon: "focus-windows-symbolic" },
                                            { mode: "actionhub", title: "Action Hub",         sub: "OCR・翻訳・Drop Shelf 等を1キー即起動",     icon: "view-app-grid-symbolic" },
                                            { mode: "none",      title: "Disabled",           sub: "Superキー単押しを無効にする",               icon: "window-close-symbolic" }
                                        ]
                                        delegate: ToolCard {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            iconName: modelData.icon
                                            title: modelData.title
                                            subtitle: modelData.sub
                                            active: root.cfg && root.cfg.superKeyAction === modelData.mode
                                            badge: active ? "Active" : ""
                                            onClicked: if (root.cfg) root.cfg.setSuperKeyAction(modelData.mode)
                                        }
                                    }
                                }

                                Text {
                                    Layout.topMargin: 4
                                    text: "Bar & Desktop"
                                    font.pixelSize: 12; font.weight: Font.DemiBold
                                    color: LivePalette.color.onSurfaceVariant
                                }

                                ToggleRow {
                                    Layout.fillWidth: true
                                    iconName: "view-grid-symbolic"
                                    title: "Show Taskbar"
                                    subtitle: "Pinned & running apps on the left rail"
                                    checked: root.shellState?.showTaskbar ?? true
                                    onToggled: if (root.shellState) root.shellState.showTaskbar = !root.shellState.showTaskbar
                                }
                                ToggleRow {
                                    Layout.fillWidth: true
                                    visible: root.shellState?.showTaskbar ?? true
                                    iconName: "focus-windows-symbolic"
                                    title: "Current Monitor Windows Only"
                                    subtitle: "Filter running taskbar apps per display"
                                    checked: root.shellState?.taskbarCurrentMonitorOnly ?? false
                                    onToggled: if (root.shellState) root.shellState.taskbarCurrentMonitorOnly = !root.shellState.taskbarCurrentMonitorOnly
                                }
                                ToggleRow {
                                    Layout.fillWidth: true
                                    iconName: "preferences-system-symbolic"
                                    title: "Show System Tray"
                                    subtitle: "Background app icons in the rail"
                                    checked: root.shellState?.showTray ?? true
                                    onToggled: if (root.shellState) root.shellState.showTray = !root.shellState.showTray
                                }
                                ToggleRow {
                                    Layout.fillWidth: true
                                    iconName: "preferences-system-time-symbolic"
                                    title: "Desktop Clock"
                                    subtitle: "Show large clock on wallpaper"
                                    checked: root.shellState?.desktopClock ?? false
                                    onToggled: if (root.shellState) root.shellState.setDesktopClock(!root.shellState.desktopClock)
                                }
                                Text {
                                    Layout.topMargin: 6
                                    text: "Weather location"
                                    font.pixelSize: 12; font.weight: Font.DemiBold
                                    color: LivePalette.color.onSurfaceVariant
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    TextField {
                                        id: weatherCityInput
                                        Layout.fillWidth: true
                                        implicitHeight: 42
                                        placeholderText: "City (e.g. Tokyo, London)…"
                                        leftPadding: 14
                                        color: LivePalette.color.onSurface
                                        placeholderTextColor: LivePalette.color.onSurfaceVariant
                                        background: Rectangle {
                                            radius: 6
                                            color: LivePalette.color.surfaceContainer
                                            border.width: weatherCityInput.activeFocus ? 2 : 1
                                            border.color: weatherCityInput.activeFocus ? LivePalette.color.primary : LivePalette.color.outlineVariant
                                        }
                                        onTextEdited: cityDebounce.restart()
                                        onAccepted: {
                                            if (root.cfg) {
                                                root.cfg.setWeatherCity(text.trim());
                                                root.cfg.citySuggestions = [];
                                            }
                                        }
                                    }
                                    SettingsActionButton {
                                        primary: true
                                        text: "Save"
                                        enabled: !!root.cfg && weatherCityInput.text.trim() !== root.cfg.weatherCity
                                        onClicked: {
                                            root.cfg.setWeatherCity(weatherCityInput.text.trim());
                                            root.cfg.citySuggestions = [];
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    visible: !!(root.cfg && root.cfg.citySuggestions.length > 0)
                                    Repeater {
                                        model: root.cfg ? root.cfg.citySuggestions : []
                                        delegate: ToolCard {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            iconName: "mark-location-symbolic"
                                            title: modelData.name
                                            subtitle: (modelData.admin ? modelData.admin + ", " : "") + modelData.country
                                            onClicked: {
                                                weatherCityInput.text = modelData.name;
                                                root.cfg.setWeatherCity(modelData.name);
                                                root.cfg.citySuggestions = [];
                                            }
                                        }
                                    }
                                }

                                Item { implicitHeight: 8 }
                            }
                        }

                        // ================= DETAIL: WINDOWS =================
                        ColumnLayout {
                            id: windowList
                            anchors.fill: parent
                            visible: root.detailPage === "Windows"
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Text {
                                    text: "Workspaces"
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: LivePalette.color.onSurfaceVariant
                                }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    visible: Quickshell.screens.length > 1
                                    radius: 4
                                    implicitWidth: monFiltRow.implicitWidth + 14
                                    implicitHeight: 26
                                    color: root.windowsCurrentMonitorOnly
                                        ? LivePalette.color.primaryContainer
                                        : LivePalette.color.surfaceContainer
                                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }

                                    Row {
                                        id: monFiltRow
                                        anchors.centerIn: parent
                                        spacing: 5
                                        SymbolIcon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            implicitWidth: 12; implicitHeight: 12
                                            iconName: "video-display-symbolic"
                                            tint: root.windowsCurrentMonitorOnly ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.screen?.name ? ("This (" + root.screen.name + ")") : "This display"
                                            font.pixelSize: 10
                                            font.weight: root.windowsCurrentMonitorOnly ? Font.DemiBold : Font.Medium
                                            color: root.windowsCurrentMonitorOnly ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                        }
                                    }
                                    MouseArea {
                                        id: monFiltMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.windowsCurrentMonitorOnly = !root.windowsCurrentMonitorOnly
                                    }
                                }
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: windowList.visible ? Hyprland.workspaces.values.filter(ws => ws.id > 0) : []
                                    delegate: SettingsActionButton {
                                        required property var modelData
                                        implicitHeight: 32
                                        horizontalPadding: 14
                                        text: "WS " + modelData.id
                                        primary: modelData.focused
                                        onClicked: {
                                            Hyprland.dispatch(Hyprland.usingLua
                                                ? "hl.dsp.focus({ workspace = " + modelData.id + " })"
                                                : "workspace " + modelData.id);
                                            root.dismissIfUnpinned();
                                        }
                                    }
                                }
                            }

                            GridView {
                                id: windowGrid
                                readonly property int gridCols: width >= 460 ? 3 : 2
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                cellWidth: width / gridCols
                                cellHeight: 124
                                model: windowList.visible ? root.filteredToplevels : []
                                delegate: Item {
                                    id: windowTile
                                    required property var modelData
                                    width: windowGrid.cellWidth
                                    height: windowGrid.cellHeight

                                    Rectangle {
                                        id: winCard
                                        readonly property bool hovered: winMouse.containsMouse || winCloseMouse.containsMouse
                                        anchors.fill: parent
                                        anchors.margins: 4
                                        radius: 4
                                        color: LivePalette.color.surfaceContainer
                                        clip: true
                                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }

                                        ColumnLayout {
                                            anchors.fill: parent
                                            spacing: 0
                                            ScreencopyView {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                captureSource: windowTile.modelData.wayland
                                                live: false
                                                paintCursor: false
                                            }
                                            Rectangle {
                                                Layout.fillWidth: true
                                                implicitHeight: 28
                                                color: LivePalette.color.surfaceContainerHigh
                                                Text {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 8; anchors.rightMargin: 8
                                                    verticalAlignment: Text.AlignVCenter
                                                    text: windowTile.modelData.title || "Window"
                                                    textFormat: Text.PlainText
                                                    font.pixelSize: 11
                                                    color: LivePalette.color.onSurface
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: winMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                const raw = windowTile.modelData.address;
                                                const address = raw.startsWith("0x") ? raw : "0x" + raw;
                                                Hyprland.dispatch(Hyprland.usingLua
                                                    ? "hl.dsp.focus({ window = 'address:" + address + "' })"
                                                    : "focuswindow address:" + address);
                                                root.dismissIfUnpinned();
                                            }
                                        }

                                        // Window close button (×) on top-right
                                        Rectangle {
                                            anchors.top: parent.top
                                            anchors.right: parent.right
                                            anchors.margins: 6
                                            width: 24; height: 24; radius: 4
                                            opacity: winCard.hovered ? 1.0 : 0.0
                                            color: winCloseMouse.containsMouse
                                                ? LivePalette.color.errorContainer
                                                : Qt.alpha(LivePalette.color.surface, 0.84)
                                            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                            SymbolIcon {
                                                anchors.centerIn: parent
                                                implicitWidth: 12; implicitHeight: 12
                                                iconName: "window-close-symbolic"
                                                tint: winCloseMouse.containsMouse ? LivePalette.color.error : LivePalette.color.onSurface
                                            }
                                            MouseArea {
                                                id: winCloseMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    const raw = windowTile.modelData.address;
                                                    const address = raw.startsWith("0x") ? raw : "0x" + raw;
                                                    Hyprland.dispatch(Hyprland.usingLua
                                                        ? "hl.dsp.window.close({ window = 'address:" + address + "' })"
                                                        : "closewindow address:" + address);
                                                }
                                            }
                                        }
                                    }
                                }
                                ScrollBar.vertical: ScrollBar {}
                            }
                        }

                        // ================= DETAIL: CAPTURE =================
                        ColumnLayout {
                            anchors.fill: parent
                            visible: root.detailPage === "Capture"
                            spacing: 8

                            SettingsCard {
                                Layout.fillWidth: true
                                iconName: "camera-photo-symbolic"
                                title: "切り取り領域のキャプチャ (Snipping Tool)"
                                subtitle: "領域・ウィンドウ・全画面を選択して注釈・コピー・保存"
                                showChevron: true
                                enabled: !root.capturePending
                                onClicked: root.triggerCapture("screenshot")
                            }
                            SettingsCard {
                                Layout.fillWidth: true
                                iconName: (root.shellState?.recordingActive) ? "media-playback-stop-symbolic" : "media-record-symbolic"
                                title: (root.shellState?.recordingActive) ? "画面録画を停止" : "画面録画"
                                subtitle: (root.shellState?.recordingActive)
                                    ? ("録画中 " + Math.floor((root.shellState?.recordingSeconds ?? 0) / 60) + ":" + String((root.shellState?.recordingSeconds ?? 0) % 60).padStart(2, "0") + " · クリックで停止")
                                    : "領域・ウィンドウ・全画面を MP4 で録画"
                                active: !!(root.shellState?.recordingActive)
                                showChevron: true
                                enabled: !root.capturePending
                                onClicked: {
                                    if (root.shellState?.recordingActive) root.shellState.stopRecording();
                                    else root.triggerCapture("record");
                                }
                            }
                            SettingsCard {
                                Layout.fillWidth: true
                                iconName: "document-save-symbolic"
                                title: "クイック保存"
                                subtitle: "範囲選択後すぐに保存＆クリップボードへコピー"
                                showChevron: true
                                enabled: !root.capturePending
                                onClicked: root.triggerCapture("quicksave")
                            }
                            SettingsCard {
                                Layout.fillWidth: true
                                iconName: "edit-find-symbolic"
                                title: "画面テキスト抽出 (OCR)"
                                subtitle: "選択した領域内の文字を自動認識してコピー"
                                showChevron: true
                                enabled: !root.capturePending
                                onClicked: root.triggerCapture("ocr")
                            }
                            SettingsCard {
                                Layout.fillWidth: true
                                iconName: "preferences-desktop-locale-symbolic"
                                title: "画面テキスト翻訳"
                                subtitle: "選択領域の文字を認識して翻訳を開く"
                                showChevron: true
                                enabled: !root.capturePending
                                onClicked: translationConsent.open()
                            }
                            SettingsCard {
                                Layout.fillWidth: true
                                iconName: "system-search-symbolic"
                                title: "画像検索"
                                subtitle: "選択した領域をビジュアル検索"
                                showChevron: true
                                enabled: !root.capturePending
                                onClicked: root.triggerCapture("search")
                            }
                            Item { Layout.fillHeight: true }
                        }

                        // ================= DETAIL: DAILY TOOLS =================
                        DailyTools {
                            anchors.fill: parent
                            visible: root.detailPage === "Daily Tools"
                            shellState: root.shellState
                        }

                        // ================= DETAIL: CLIPBOARD =================
                        ClipboardTools {
                            anchors.fill: parent
                            visible: root.opened && root.detailPage === "Clipboard"
                            shellState: root.shellState
                        }

                        // ================= DETAIL: DROP SHELF =================
                        Loader {
                            anchors.fill: parent
                            visible: root.detailPage === "Drop Shelf"
                            source: Qt.resolvedUrl("DropShelf.qml")
                            onLoaded: if (item) {
                                item.shellState = Qt.binding(() => root.shellState);
                                item.panelWidth = Qt.binding(() => reveal.panelWidth);
                                item.hostScreen = Qt.binding(() => root.screen);
                            }
                        }

                        // ================= DETAIL: STREAM DECK =================
                        Loader {
                            anchors.fill: parent
                            visible: root.detailPage === "Stream Deck"
                            active: root.detailPage === "Stream Deck"
                            source: Qt.resolvedUrl("StreamDeckPanel.qml")
                            onLoaded: if (item) {
                                item.shellState = Qt.binding(() => root.shellState);
                                item.panelWidth = Qt.binding(() => reveal.panelWidth);
                                item.hostScreen = Qt.binding(() => root.screen);
                            }
                        }

                        // ================= VIEW: NOTIFICATIONS =================
                        ColumnLayout {
                            id: alertsView
                            anchors.fill: parent
                            spacing: 10
                            opacity: root.notificationsOpen && root.opened ? 1 : 0
                            enabled: root.notificationsOpen && root.opened
                            visible: root.notificationsOpen
                            y: root.notificationsOpen && root.opened ? 0 : 14

                            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast + 40; easing.type: Easing.OutCubic } }
                            Behavior on y {
                                NumberAnimation {
                                    duration: root.opened ? Theme.motion.spatial : Theme.motion.exit
                                    easing.type: root.opened ? Easing.OutCubic : Easing.OutCubic
                                }
                            }

                            ToggleRow {
                                Layout.fillWidth: true
                                iconName: (root.shellState?.doNotDisturb ?? false)
                                    ? "notifications-disabled-symbolic"
                                    : "preferences-system-notifications-symbolic"
                                title: "Do Not Disturb"
                                subtitle: (root.shellState?.doNotDisturb ?? false) ? "Popups are silenced" : "Showing incoming popups"
                                checked: root.shellState?.doNotDisturb ?? false
                                onToggled: if (root.shellState) root.shellState.doNotDisturb = !root.shellState.doNotDisturb
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: "Recent"; font.pixelSize: 12; font.weight: Font.DemiBold; color: LivePalette.color.onSurfaceVariant }
                                Item { Layout.fillWidth: true }
                                SettingsActionButton {
                                    visible: opacity > 0.01
                                    enabled: history.count > 0
                                    opacity: history.count > 0 ? 1 : 0
                                    scale: history.count > 0 ? 1 : 0.85
                                    implicitHeight: 30; horizontalPadding: 12
                                    text: "Clear All"
                                    Behavior on opacity { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                                    onClicked: {
                                        if (root.shellState) {
                                            root.shellState.notificationHistory = [];
                                            root.shellState.unreadNotifications = 0;
                                        }
                                    }
                                }
                            }

                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                Item {
                                    anchors.fill: parent
                                    visible: opacity > 0.01
                                    opacity: history.count === 0 ? 1 : 0
                                    scale: history.count === 0 ? 1 : 0.90
                                    Behavior on opacity { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutCubic} }
                                    ColumnLayout {
                                        anchors.centerIn: parent; spacing: 8
                                        SymbolIcon { Layout.alignment: Qt.AlignHCenter; implicitWidth: 28; implicitHeight: 28; iconName: "notifications-disabled-symbolic"; tint: Qt.alpha(LivePalette.color.onSurfaceVariant, 0.4) }
                                        Text { text: "All caught up"; color: LivePalette.color.onSurfaceVariant; font.pixelSize: 13 }
                                    }
                                }

                                ListView {
                                    id: history
                                    anchors.fill: parent
                                    visible: count > 0
                                    clip: true; spacing: 8
                                    model: root.groupNotifications(root.shellState?.notificationHistory ?? [])
                                    ScrollBar.vertical: ScrollBar { active: true }
                                add: Transition {
                                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.motion.fast; easing.type: Easing.OutCubic }
                                    NumberAnimation { property: "scale"; from: 0.92; to: 1; duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic}
                                    NumberAnimation { property: "x"; from: 20; to: 0; duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic}
                                }
                                remove: Transition {
                                    NumberAnimation { property: "opacity"; to: 0; duration: Theme.motion.exit; easing.type: Easing.OutCubic }
                                    NumberAnimation { property: "x"; to: 32; duration: Theme.motion.exit; easing.type: Easing.OutCubic }
                                }
                                displaced: Transition {
                                    NumberAnimation { properties: "y"; duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic}
                                }

                                delegate: Rectangle {
                                    id: notifItem
                                    required property var modelData
                                    required property int index
                                    width: history.width - 8
                                    implicitHeight: notifCol.implicitHeight + 22
                                    radius: 4
                                    color: LivePalette.color.surfaceContainer
                                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: parent.radius
                                        color: LivePalette.color.onSurface
                                        opacity: notifMouse.pressed ? 0.10 : (notifMouse.containsMouse ? 0.06 : 0)
                                        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                                    }

                                    MouseArea {
                                        id: notifMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                    }

                                    ColumnLayout {
                                        id: notifCol
                                        anchors.fill: parent; anchors.margins: 12; spacing: 4
                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            Text {
                                                text: index === 0 || history.model[index - 1]?.app !== modelData.app ? modelData.app : ""
                                                textFormat: Text.PlainText
                                                color: LivePalette.color.primary
                                                font.pixelSize: 11; font.weight: Font.DemiBold; elide: Text.ElideRight
                                            }
                                            Item { Layout.fillWidth: true }
                                            Text { text: modelData.time; color: LivePalette.color.onSurfaceVariant; font.pixelSize: 11 }
                                        }
                                        Text { Layout.fillWidth: true; text: modelData.title; textFormat: Text.PlainText; color: LivePalette.color.onSurface; font.pixelSize: 13; font.weight: Font.Medium; wrapMode: Text.Wrap }
                                        Text { Layout.fillWidth: true; visible: !!text; text: modelData.body; textFormat: Text.PlainText; color: LivePalette.color.onSurfaceVariant; font.pixelSize: 12; wrapMode: Text.Wrap; maximumLineCount: 4; elide: Text.ElideRight }
                                    }
                                }
                            }
                            }
                        }
                    }
                }
            }
        }

        // Subtle panel-wide tint when dragging files/URLs/text over Quick Tools
        Rectangle {
            visible: !root.alertsOnly && opacity > 0.005
            anchors.fill: parent
            z: 44
            topRightRadius: root.convexRadius
            bottomRightRadius: root.convexRadius
            color: LivePalette.color.primary
            opacity: globalDropArea.containsDrag ? 0.08 : 0.0
            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
        }

        // Passive global DropArea (accepts drops anywhere on Quick Tools outside Drop Shelf page)
        DropArea {
            id: globalDropArea
            anchors.fill: parent
            z: 45
            enabled: !root.alertsOnly && root.opened && root.detailPage !== "Drop Shelf" && !(root.shellState && root.shellState.shelfDraggingOut)
            onEntered: function(drag) {
                if (drag.hasUrls || drag.hasText) drag.accept(Qt.CopyAction);
            }
            onDropped: function(drop) {
                if (!root.shellState) return;
                if (drop.hasUrls && drop.urls.length > 0) {
                    if (root.shellState.addShelfUrls(drop.urls)) {
                        drop.accept(Qt.CopyAction);
                        const n = drop.urls.length;
                        root.triggerShelfToast(n > 1 ? (n + " 件を棚に追加しました") : "棚に追加しました");
                    }
                } else if (drop.hasText && drop.text.trim().length > 0) {
                    if (root.shellState.addShelfText(drop.text)) {
                        drop.accept(Qt.CopyAction);
                        root.triggerShelfToast("棚に追加しました");
                    }
                }
            }
        }

        // Floating bottom tonal pill for drop feedback / toast / 4s Undo (when outside Drop Shelf page)
        Rectangle {
            readonly property bool showUndo: !root.alertsOnly && root.detailPage !== "Drop Shelf" && !globalDropArea.containsDrag && !!(root.shellState && root.shellState.shelfUndoVisible)
            readonly property bool shown: !root.alertsOnly && (globalDropArea.containsDrag || root.shelfToastVisible || showUndo)
            z: 48
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: shown ? 16 : 6
            implicitHeight: 36
            implicitWidth: Math.min(parent.width - 28, dropPillRow.implicitWidth + 24)
            radius: 6
            color: globalDropArea.containsDrag
                ? LivePalette.color.primary
                : (showUndo ? LivePalette.color.surfaceContainerHigh : LivePalette.color.primaryContainer)
            opacity: shown ? 1.0 : 0.0
            scale: shown ? 1.0 : 0.88
            visible: opacity > 0.01
            Behavior on anchors.bottomMargin { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

            Row {
                id: dropPillRow
                anchors.centerIn: parent
                spacing: 8
                SymbolIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: 14; implicitHeight: 14
                    iconName: globalDropArea.containsDrag
                        ? "document-save-symbolic"
                        : (parent.parent.showUndo ? "edit-undo-symbolic" : "object-select-symbolic")
                    tint: globalDropArea.containsDrag ? LivePalette.color.onPrimary : LivePalette.color.primary
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: globalDropArea.containsDrag
                        ? "離して Drop Shelf に追加"
                        : (parent.parent.showUndo ? (root.shellState?.shelfUndoLabel ?? "") : root.shelfToastText)
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: globalDropArea.containsDrag
                        ? LivePalette.color.onPrimary
                        : (parent.parent.showUndo ? LivePalette.color.onSurface : LivePalette.color.primary)
                    elide: Text.ElideRight
                }
                Rectangle {
                    visible: parent.parent.showUndo
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: undoHomeTxt.implicitWidth + 16
                    implicitHeight: 24
                    radius: 4
                    color: LivePalette.color.primary
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
                    Text {
                        id: undoHomeTxt
                        anchors.centerIn: parent
                        text: "Undo"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: LivePalette.color.onPrimary
                    }
                    MouseArea {
                        id: undoHomeM
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (root.shellState) root.shellState.undoShelfRemove()
                    }
                }
            }
        }

        // Right-edge drag handle for panel width resize (double-click resets to 392px)
        MouseArea {
            id: resizeMouse
            visible: !root.alertsOnly
            z: 50
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 10
            hoverEnabled: true
            cursorShape: Qt.SizeHorCursor
            property real startRootX: 0
            property real startWidth: 392
            onPressed: function(e) {
                resetWidthAnim.stop();
                startRootX = mapToItem(root, e.x, 0).x;
                startWidth = reveal.panelWidth;
                root.resizing = true;
            }
            onPositionChanged: function(e) {
                if (!pressed || !root.resizing) return;
                const curX = mapToItem(root, e.x, 0).x;
                const next = Math.round(startWidth + (curX - startRootX));
                root.desiredPanelWidth = Math.max(root.minPanelWidth, Math.min(reveal.maxAllowedWidth, next));
            }
            onReleased: {
                if (!root.resizing) return;
                root.resizing = false;
                dockWidthThrottle.stop();
                root.savePanelWidth();
                root.flushDockWidth();
            }
            onCanceled: {
                if (!root.resizing) return;
                root.resizing = false;
                dockWidthThrottle.stop();
                root.savePanelWidth();
                root.flushDockWidth();
            }
            onDoubleClicked: {
                root.resetPanelWidth();
            }
        }

        // Subtle M3 vertical drag pill indicator on hover / active resize
        Rectangle {
            visible: !root.alertsOnly && opacity > 0.01
            z: 51
            anchors.right: parent.right
            anchors.rightMargin: 3
            anchors.verticalCenter: parent.verticalCenter
            width: root.resizing ? 4 : 3
            height: root.resizing ? 58 : (resizeMouse.containsMouse ? 40 : 24)
            radius: width / 2
            color: root.resizing ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
            opacity: root.resizing ? 0.95 : (resizeMouse.containsMouse ? 0.58 : 0.0)
            Behavior on width { NumberAnimation { duration: Theme.motion.fast } }
            Behavior on height { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
        }

        // Floating live width readout pill while dragging
        Rectangle {
            visible: !root.alertsOnly && opacity > 0.01
            z: 52
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: 26
            implicitWidth: widthBadgeTxt.implicitWidth + 16
            radius: 4
            color: LivePalette.color.primaryContainer
            opacity: root.resizing ? 1.0 : 0.0
            scale: root.resizing ? 1.0 : 0.86
            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic} }
            Text {
                id: widthBadgeTxt
                anchors.centerIn: parent
                text: Math.round(reveal.panelWidth) + " px"
                font.family: Theme.font.mono
                font.pixelSize: 11
                font.weight: Font.DemiBold
                color: LivePalette.color.primary
            }
        }
    }
}
