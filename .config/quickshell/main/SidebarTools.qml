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
        easing.type: Easing.OutBack
        easing.overshoot: Theme.motion.overshootGentle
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
        if (notificationsOpen) return "Recent activity and alerts";
        switch (detailPage) {
        case "Customize": return "Colors, wallpapers, top bar & rail";
        case "Colors": return "Material You dynamic theme & presets";
        case "Wallpapers": return "Desktop backgrounds across displays";
        case "Top Bar": return "Dynamic Island, AI Usage & Earthquake";
        case "Bar & Weather": return "Rail toggles, clock & weather location";
        case "Capture": return "Screenshot, recording, OCR & search";
        case "Windows": return "Workspaces & active windows";
        case "Daily Tools": return "Markdown notes, tasks, pomodoro & laps";
        case "Clipboard": return "Copied text, images & pinned snippets";
        case "Drop Shelf": return "Temporary drop tray for files, links & text";
        case "Stream Deck": return "MK.2 brightness, pages & 5×3 key editor";
        default: return "Dotfiles hub & quick controls";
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
                duration: root.opened ? Theme.motion.spatial : Theme.motion.exit
                easing.type: Easing.OutCubic
            }
        }
        x: root.alertsOnly ? (parent.width - panelWidth - 8) : Theme.shape.railWidth
        anchors.top: parent.top
        anchors.topMargin: root.alertsOnly ? Theme.shape.islandReservation : 0
        height: root.alertsOnly ? Math.min(560, parent.height - y - 12) : parent.height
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
        scale: root.alertsOnly ? (root.opened ? 1.0 : 0.86) : 1.0
        transformOrigin: root.alertsOnly ? Item.TopRight : Item.Left
        transform: Translate {
            x: root.alertsOnly ? (root.opened ? 0 : 18) : 0
            y: root.alertsOnly ? (root.opened ? 0 : -14) : 0
            Behavior on x {
                enabled: root.alertsOnly
                NumberAnimation {
                    duration: root.opened ? Theme.motion.spatial : Theme.motion.exit
                    easing.type: root.opened ? Easing.OutBack : Easing.OutCubic
                    easing.overshoot: root.opened ? Theme.motion.overshootGentle : 0
                }
            }
            Behavior on y {
                enabled: root.alertsOnly
                NumberAnimation {
                    duration: root.opened ? Theme.motion.spatial : Theme.motion.exit
                    easing.type: root.opened ? Easing.OutBack : Easing.OutCubic
                    easing.overshoot: root.opened ? Theme.motion.overshootGentle : 0
                }
            }
        }
        Behavior on opacity {
            enabled: root.alertsOnly
            NumberAnimation { duration: root.opened ? Theme.motion.fast : Theme.motion.exit; easing.type: Easing.OutCubic }
        }
        Behavior on scale {
            enabled: root.alertsOnly
            NumberAnimation {
                duration: root.opened ? Theme.motion.spatial : Theme.motion.exit
                easing.type: root.opened ? Easing.OutBack : Easing.OutCubic
                easing.overshoot: root.opened ? Theme.motion.overshootStandard : 0
            }
        }

        // Alerts popup background (standard rounded floating sheet)
        Rectangle {
            visible: root.alertsOnly
            anchors.fill: parent
            radius: Theme.shape.dialogRadius
            color: LivePalette.color.surface
            clip: true
        }

        // Quick Tools unified GPU-curved morphing silhouette (Convex 28px Drawer <-> Concave 25px ShellFrame Dock)
        Shape {
            id: panelShape
            visible: !root.alertsOnly
            readonly property real w: panel.width
            readonly property real h: panel.height
            readonly property real rOut: Math.min(root.convexRadius, h * 0.5)
            readonly property real rIn: Math.min(reveal.activeConcave, h * 0.5)
            readonly property real k: 0.55228475

            x: 0
            y: 0
            width: w + rIn
            height: h
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                fillColor: LivePalette.color.surface
                strokeWidth: 0
                Behavior on fillColor { ColorAnimation { duration: Theme.motion.fast } }

                startX: 0
                startY: 0
                PathLine { x: panelShape.w - panelShape.rOut + panelShape.rIn; y: 0 }

                // Top-right corner: smoothly morphs convex drawer arc <-> concave ShellFrame fillet
                PathCubic {
                    control1X: panelShape.w - (panelShape.rOut - panelShape.rIn) * (1 - panelShape.k)
                    control1Y: 0
                    control2X: panelShape.w
                    control2Y: (panelShape.rOut + panelShape.rIn) * (1 - panelShape.k)
                    x: panelShape.w
                    y: panelShape.rOut + panelShape.rIn
                }

                // Right vertical edge
                PathLine { x: panelShape.w; y: panelShape.h - (panelShape.rOut + panelShape.rIn) }

                // Bottom-right corner: smoothly morphs convex drawer arc <-> concave ShellFrame fillet
                PathCubic {
                    control1X: panelShape.w
                    control1Y: panelShape.h - (panelShape.rOut + panelShape.rIn) * (1 - panelShape.k)
                    control2X: panelShape.w - (panelShape.rOut - panelShape.rIn) * (1 - panelShape.k)
                    control2Y: panelShape.h
                    x: panelShape.w - panelShape.rOut + panelShape.rIn
                    y: panelShape.h
                }

                PathLine { x: 0; y: panelShape.h }
                PathLine { x: 0; y: 0 }
            }
        }

        // Architectural left hairline separating the 60px Left Rail from docked Quick Tools
        Rectangle {
            visible: !root.alertsOnly && opacity > 0.005
            anchors {
                left: parent.left
                top: parent.top
                bottom: parent.bottom
                topMargin: 18
                bottomMargin: 18
            }
            width: 1
            radius: 0.5
            color: LivePalette.color.outlineVariant
            opacity: 0.42 * root.dockProgress
        }

        // Subtle floating-drawer right rim highlight (dissolves smoothly on dock)
        Rectangle {
            visible: !root.alertsOnly && opacity > 0.005
            anchors {
                right: parent.right
                top: parent.top
                bottom: parent.bottom
                topMargin: Theme.shape.dialogRadius
                bottomMargin: Theme.shape.dialogRadius
            }
            width: 1
            color: LivePalette.color.onSurface
            opacity: 0.07 * (1.0 - root.dockProgress)
        }

        // Tactile magnetic-lock accent shimmer sweeping the newly fused right edge when docked
        Rectangle {
            id: dockShimmer
            visible: !root.alertsOnly && opacity > 0.005
            anchors {
                right: parent.right
                verticalCenter: parent.verticalCenter
            }
            width: 2
            height: Math.max(0, panel.height - Theme.shape.frameInnerRadius * 2)
            radius: 1
            opacity: 0
            transformOrigin: Item.Center
            property real bloomScale: 0.25
            transform: Scale { yScale: dockShimmer.bloomScale; origin.y: dockShimmer.height * 0.5 }
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.22; color: LivePalette.color.primary }
                GradientStop { position: 0.50; color: LivePalette.color.primary }
                GradientStop { position: 0.78; color: LivePalette.color.primary }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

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
                NumberAnimation { target: toolsControl; property: "scale"; to: 1.0; duration: 280; easing.type: Easing.OutBack; easing.overshoot: 0.45 }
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

            FontLoader { id: toolsFont; source: "fonts/GoogleSansFlex.ttf" }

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
                            NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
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
                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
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
                            NumberAnimation { target: headerTx; property: "x"; from: headerMotion.fromX; to: 0; duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 40
                                Layout.maximumWidth: implicitWidth
                                text: root.detailPage || (root.notificationsOpen ? "Notifications" : "Quick Tools")
                                font.family: Theme.font.display
                                color: LivePalette.color.onSurface
                                font.pixelSize: 20
                                elide: Text.ElideRight
                            }

                            // Tactile M3 Expressive "Pinned" status pill (appears smoothly when docked)
                            Rectangle {
                                id: pinnedBadge
                                visible: !root.alertsOnly && opacity > 0.01
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: pinnedBadgeRow.implicitWidth + 14
                                implicitHeight: 20
                                radius: 10
                                color: LivePalette.color.primaryContainer
                                opacity: root.dockOccupied ? 1.0 : 0.0
                                scale: root.dockOccupied ? 1.0 : 0.86
                                transform: Translate {
                                    x: root.dockOccupied ? 0 : -6
                                    Behavior on x { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                                }
                                Behavior on opacity { NumberAnimation { duration: root.dockOccupied ? 220 : 140; easing.type: Easing.OutCubic } }
                                Behavior on scale { NumberAnimation { duration: 280; easing.type: Easing.OutBack; easing.overshoot: 0.7 } }

                                Row {
                                    id: pinnedBadgeRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    Rectangle {
                                        width: 5; height: 5; radius: 2.5
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: LivePalette.color.primary
                                    }
                                    Text {
                                        text: "Pinned"
                                        font.family: toolsFont.name || Qt.application.font.family
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        color: LivePalette.color.primary
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }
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

                    // Pin Toggle + Close Header Action Pair
                    Row {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 6

                        // M3 Expressive Pin Dock Toggle Button (left of Close button)
                        Rectangle {
                            id: pinBtn
                            visible: !root.alertsOnly
                            width: 38
                            height: 38
                            radius: pinMouse.pressed ? 10 : (root.pinned ? 12 : 19)
                            color: root.pinned ? LivePalette.color.primary : LivePalette.color.surfaceContainerHigh
                            scale: pinMouse.pressed ? 0.88 : (pinMouse.containsMouse ? 1.05 : 1.0)
                            Behavior on radius { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                            Rectangle {
                                anchors.fill: parent
                                radius: parent.radius
                                color: root.pinned ? LivePalette.color.onPrimary : LivePalette.color.onSurface
                                opacity: pinMouse.pressed ? 0.16 : pinMouse.containsMouse ? 0.08 : 0
                                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                            }

                            SymbolIcon {
                                id: pinGlyph
                                anchors.centerIn: parent
                                implicitWidth: 17
                                implicitHeight: 17
                                iconName: "view-pin-symbolic"
                                tint: root.pinned
                                    ? LivePalette.color.onPrimary
                                    : (pinMouse.containsMouse ? LivePalette.color.primary : LivePalette.color.onSurface)
                                rotation: root.pinned ? 0 : 42
                                Behavior on rotation {
                                    NumberAnimation {
                                        duration: Theme.motion.spatial
                                        easing.type: Easing.OutBack
                                        easing.overshoot: root.pinned ? 1.35 : 0.7
                                    }
                                }
                                property real plungeY: 0
                                transform: Translate { y: pinGlyph.plungeY }
                            }

                            SequentialAnimation {
                                id: pinPlungeAnim
                                NumberAnimation { target: pinGlyph; property: "plungeY"; to: 2.6; duration: 110; easing.type: Easing.OutCubic }
                                NumberAnimation { target: pinGlyph; property: "plungeY"; to: 0; duration: 240; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
                            }

                            MouseArea {
                                id: pinMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                Accessible.name: root.pinned ? "Unpin quick tools" : "Pin quick tools"
                                onClicked: root.pinned = !root.pinned
                            }
                        }

                        HeaderIconButton {
                            iconName: "window-close-symbolic"
                            label: "Close quick tools"
                            onClicked: root.closeTools()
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
                                duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle
                            }
                            NumberAnimation {
                                target: pageOffset; property: "x"
                                from: detailMotion.fromX; to: 0
                                duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle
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

                                // Mini System Controls: Split-Action Network & Bluetooth
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    rowSpacing: 8
                                    columnSpacing: 8

                                    QuickTile {
                                        Layout.fillWidth: true
                                        splitAction: true
                                        iconName: root.networkLabel === "ETH" ? "network-wired-symbolic" : "network-wireless-symbolic"
                                        title: "Network"
                                        subtitle: root.networkLabel === "WIFI" ? (root.currentSsid || "Wi-Fi active")
                                                : root.networkLabel === "ETH" ? (root.wifiRadioEnabled ? "Ethernet · Wi-Fi" : "Ethernet")
                                                : root.wifiRadioEnabled ? "Disconnected" : "Wi-Fi off"
                                        active: root.networkConnected
                                        onClicked: root.toggleWifiRadio()
                                        onSecondaryClicked: root.openSystemPage(0)
                                    }

                                    QuickTile {
                                        Layout.fillWidth: true
                                        splitAction: true
                                        chevronExpanded: root.bluetoothDrawerOpen
                                        iconName: "bluetooth-symbolic"
                                        title: "Bluetooth"
                                        subtitle: !root.bluetoothStatus ? "Checking…"
                                                : !root.bluetoothPowered ? "Off"
                                                : root.connectedBluetooth.length === 1 ? root.connectedBluetooth[0].name
                                                : root.connectedBluetooth.length > 1 ? root.connectedBluetooth.length + " connected"
                                                : "On"
                                        active: root.bluetoothPowered
                                        onClicked: root.toggleBluetoothPower()
                                        onSecondaryClicked: {
                                            root.bluetoothDrawerOpen = !root.bluetoothDrawerOpen;
                                            if (root.bluetoothDrawerOpen) root.refreshBluetooth();
                                        }
                                    }
                                }

                                // Collapsible Inline Bluetooth Quick-Device Panel (M3 Expressive animated reveal)
                                Rectangle {
                                    visible: implicitHeight > 1
                                    clip: true
                                    Layout.fillWidth: true
                                    radius: root.bluetoothDrawerOpen ? 20 : 12
                                    color: LivePalette.color.surfaceContainer
                                    opacity: root.bluetoothDrawerOpen ? 1.0 : 0.0
                                    implicitHeight: root.bluetoothDrawerOpen ? (btDrawerCol.implicitHeight + 22) : 0
                                    transform: Translate {
                                        y: root.bluetoothDrawerOpen ? 0 : -8
                                        Behavior on y { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
                                    }
                                    Behavior on implicitHeight { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: root.bluetoothDrawerOpen ? Theme.motion.fast + 40 : 110; easing.type: Easing.OutCubic } }
                                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }

                                    ColumnLayout {
                                        id: btDrawerCol
                                        anchors.fill: parent
                                        anchors.margins: 11
                                        spacing: 6

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Text {
                                                text: "Bluetooth devices"
                                                font.pixelSize: 11
                                                font.weight: Font.DemiBold
                                                color: LivePalette.color.onSurfaceVariant
                                            }
                                            Item { Layout.fillWidth: true }
                                            Rectangle {
                                                width: 24; height: 24; radius: 12
                                                color: btRefMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent"
                                                SymbolIcon {
                                                    anchors.centerIn: parent
                                                    implicitWidth: 12; implicitHeight: 12
                                                    iconName: "view-refresh-symbolic"
                                                    tint: LivePalette.color.onSurfaceVariant
                                                }
                                                MouseArea {
                                                    id: btRefMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.refreshBluetooth()
                                                }
                                            }
                                            Rectangle {
                                                radius: 10
                                                implicitWidth: btAllTxt.implicitWidth + 12
                                                implicitHeight: 24
                                                color: btAllMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent"
                                                Text {
                                                    id: btAllTxt
                                                    anchors.centerIn: parent
                                                    text: "Settings ›"
                                                    font.pixelSize: 10
                                                    font.weight: Font.Medium
                                                    color: LivePalette.color.primary
                                                }
                                                MouseArea {
                                                    id: btAllMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.openSystemPage(1)
                                                }
                                            }
                                        }

                                        Repeater {
                                            model: root.bluetoothPowered ? root.pairedBluetooth : []
                                            delegate: Rectangle {
                                                id: btDevRow
                                                required property var modelData
                                                readonly property bool connected: root.isBtConnected(modelData.address)
                                                readonly property bool busy: root.btBusyAddress === modelData.address
                                                Layout.fillWidth: true
                                                implicitHeight: 38
                                                radius: btDevMouse.pressed ? 10 : (connected ? 19 : 13)
                                                color: connected ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainerHigh
                                                opacity: busy ? 0.6 : 1.0
                                                Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 11; anchors.rightMargin: 11
                                                    spacing: 8
                                                    SymbolIcon {
                                                        implicitWidth: 14; implicitHeight: 14
                                                        iconName: "bluetooth-symbolic"
                                                        tint: btDevRow.connected ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: btDevRow.modelData.name
                                                        font.pixelSize: 12
                                                        font.weight: btDevRow.connected ? Font.DemiBold : Font.Normal
                                                        color: LivePalette.color.onSurface
                                                        elide: Text.ElideRight
                                                    }
                                                    Text {
                                                        text: btDevRow.busy ? "…" : (btDevRow.connected ? "Connected" : "Connect")
                                                        font.pixelSize: 10
                                                        font.weight: Font.Medium
                                                        color: btDevRow.connected ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                                    }
                                                }
                                                MouseArea {
                                                    id: btDevMouse
                                                    anchors.fill: parent
                                                    enabled: !btDevRow.busy
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.toggleBluetoothDevice(btDevRow.modelData.address, btDevRow.connected)
                                                }
                                            }
                                        }

                                        Text {
                                            visible: !root.bluetoothPowered || root.pairedBluetooth.length === 0
                                            Layout.fillWidth: true
                                            Layout.leftMargin: 2
                                            text: !root.bluetoothPowered
                                                ? "Bluetooth はオフです（タイルをクリックでON）"
                                                : "ペアリング済みデバイスはありません"
                                            font.pixelSize: 11
                                            color: LivePalette.color.onSurfaceVariant
                                        }
                                    }
                                }

                                // 3-Pill Utility Toggles (Silent / Keep Awake / Night Light)
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: [
                                            {
                                                key: "dnd",
                                                label: "Silent",
                                                icon: (root.shellState?.doNotDisturb ?? false)
                                                    ? "notifications-disabled-symbolic"
                                                    : "preferences-system-notifications-symbolic",
                                                active: !!(root.shellState?.doNotDisturb)
                                            },
                                            {
                                                key: "caffeine",
                                                label: "Awake",
                                                icon: "preferences-desktop-screensaver-symbolic",
                                                active: !!(root.shellState?.caffeineActive)
                                            },
                                            {
                                                key: "night",
                                                label: "Night",
                                                icon: "night-light-symbolic",
                                                active: !!(root.shellState?.nightLightActive)
                                            }
                                        ]
                                        delegate: Rectangle {
                                            id: modeChip
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: 42
                                            radius: modeMouse.pressed ? 10 : (modelData.active ? 21 : 15)
                                            color: modelData.active ? LivePalette.color.primary : LivePalette.color.surfaceContainer
                                            scale: modeMouse.pressed ? 0.94 : 1.0
                                            Behavior on radius { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                                            Rectangle {
                                                anchors.fill: parent
                                                radius: parent.radius
                                                color: modeChip.modelData.active ? LivePalette.color.onPrimary : LivePalette.color.onSurface
                                                opacity: modeMouse.pressed ? 0.14 : (modeMouse.containsMouse ? 0.08 : 0)
                                                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                                            }

                                            Row {
                                                anchors.centerIn: parent
                                                spacing: 6
                                                SymbolIcon {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    implicitWidth: 15; implicitHeight: 15
                                                    iconName: modeChip.modelData.icon
                                                    scale: modeMouse.pressed ? 0.85 : (modeChip.modelData.active ? 1.12 : (modeMouse.containsMouse ? 1.10 : 1.0))
                                                    rotation: modeChip.modelData.active
                                                        ? (modeChip.modelData.key === "night" ? -16 : (modeChip.modelData.key === "dnd" ? -10 : 0))
                                                        : 0
                                                    tint: modeChip.modelData.active ? LivePalette.color.onPrimary : LivePalette.color.onSurfaceVariant
                                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                                                    Behavior on rotation { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                                                }
                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: modeChip.modelData.label
                                                    font.pixelSize: 12
                                                    font.weight: modeChip.modelData.active ? Font.DemiBold : Font.Medium
                                                    color: modeChip.modelData.active ? LivePalette.color.onPrimary : LivePalette.color.onSurface
                                                }
                                            }

                                            MouseArea {
                                                id: modeMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (!root.shellState) return;
                                                    if (modeChip.modelData.key === "dnd") root.shellState.doNotDisturb = !root.shellState.doNotDisturb;
                                                    else if (modeChip.modelData.key === "caffeine") root.shellState.toggleCaffeine();
                                                    else if (modeChip.modelData.key === "night") root.shellState.toggleNightLight();
                                                }
                                            }
                                        }
                                    }
                                }

                                // Quick Capture 1-Click Action Bar
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: (root.shellState?.recordingActive) ? "Recording" : "Capture"
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            color: (root.shellState?.recordingActive) ? LivePalette.color.error : LivePalette.color.onSurfaceVariant
                                        }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            radius: 9
                                            implicitWidth: capMoreTxt.implicitWidth + 10
                                            implicitHeight: 20
                                            color: capMoreMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent"
                                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                            Text {
                                                id: capMoreTxt
                                                anchors.centerIn: parent
                                                text: "More ›"
                                                font.pixelSize: 10
                                                font.weight: Font.Medium
                                                color: LivePalette.color.onSurfaceVariant
                                            }
                                            MouseArea {
                                                id: capMoreMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.detailPage = "Capture"
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Repeater {
                                            model: [
                                                { mode: "screenshot", label: "Shot", icon: "camera-photo-symbolic", isRec: false },
                                                {
                                                    mode: "record",
                                                    label: (root.shellState?.recordingActive)
                                                        ? (Math.floor((root.shellState?.recordingSeconds ?? 0) / 60) + ":" + String((root.shellState?.recordingSeconds ?? 0) % 60).padStart(2, "0"))
                                                        : "Rec",
                                                    icon: (root.shellState?.recordingActive) ? "media-playback-stop-symbolic" : "media-record-symbolic",
                                                    isRec: !!(root.shellState?.recordingActive)
                                                },
                                                { mode: "ocr", label: "OCR", icon: "edit-find-symbolic", isRec: false },
                                                { mode: "quicksave", label: "Save", icon: "document-save-symbolic", isRec: false }
                                            ]
                                            delegate: Rectangle {
                                                id: capBtn
                                                required property var modelData
                                                Layout.fillWidth: true
                                                implicitHeight: 54
                                                radius: capBtnMouse.pressed ? 11 : (modelData.isRec ? 24 : 18)
                                                color: modelData.isRec ? LivePalette.color.errorContainer : LivePalette.color.surfaceContainer
                                                scale: capBtnMouse.pressed ? 0.93 : 1.0
                                                opacity: root.capturePending ? 0.55 : 1.0
                                                Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                                                Rectangle {
                                                    anchors.fill: parent; radius: parent.radius
                                                    color: capBtn.modelData.isRec ? LivePalette.color.error : LivePalette.color.onSurface
                                                    opacity: capBtnMouse.pressed ? 0.14 : (capBtnMouse.containsMouse ? 0.08 : 0)
                                                    Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                                                }

                                                Column {
                                                    anchors.centerIn: parent
                                                    spacing: 4
                                                    SymbolIcon {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        implicitWidth: 16; implicitHeight: 16
                                                        iconName: capBtn.modelData.icon
                                                        scale: capBtnMouse.pressed ? 0.84 : (capBtnMouse.containsMouse ? 1.16 : 1.0)
                                                        transform: Translate {
                                                            y: capBtnMouse.containsMouse && !capBtnMouse.pressed ? -1.5 : 0
                                                            Behavior on y { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                                        }
                                                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                                                        SequentialAnimation on opacity {
                                                            running: capBtn.modelData.isRec && root.opened
                                                            loops: Animation.Infinite
                                                            NumberAnimation { to: 0.45; duration: 520; easing.type: Easing.InOutSine }
                                                            NumberAnimation { to: 1.0; duration: 520; easing.type: Easing.InOutSine }
                                                        }
                                                        tint: capBtn.modelData.isRec
                                                            ? LivePalette.color.error
                                                            : (capBtnMouse.containsMouse ? LivePalette.color.primary : LivePalette.color.onSurface)
                                                    }
                                                    Text {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        text: capBtn.modelData.label
                                                        font.family: capBtn.modelData.isRec ? Theme.font.mono : "Google Sans Flex"
                                                        font.pixelSize: 10
                                                        font.weight: capBtn.modelData.isRec ? Font.Bold : Font.Medium
                                                        color: capBtn.modelData.isRec ? LivePalette.color.error : LivePalette.color.onSurfaceVariant
                                                    }
                                                }

                                                MouseArea {
                                                    id: capBtnMouse
                                                    anchors.fill: parent
                                                    enabled: !root.capturePending
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        if (capBtn.modelData.mode === "record" && root.shellState?.recordingActive) {
                                                            root.shellState.stopRecording();
                                                        } else {
                                                            root.triggerCapture(capBtn.modelData.mode);
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Now Playing Card
                                Rectangle {
                                    visible: !!root.activePlayer
                                    Layout.fillWidth: true
                                    radius: 22
                                    color: root.activePlayer?.isPlaying
                                        ? LivePalette.color.primaryContainer
                                        : LivePalette.color.surfaceContainer
                                    implicitHeight: 74
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 10

                                        ClippingRectangle {
                                            Layout.preferredWidth: 46
                                            Layout.preferredHeight: 46
                                            radius: 14
                                            color: LivePalette.color.surfaceContainerHigh

                                            Image {
                                                anchors.fill: parent
                                                source: root.activePlayer?.trackArtUrl ?? ""
                                                fillMode: Image.PreserveAspectCrop
                                                visible: status === Image.Ready
                                            }
                                            SymbolIcon {
                                                anchors.centerIn: parent
                                                visible: !(root.activePlayer?.trackArtUrl)
                                                implicitWidth: 20
                                                implicitHeight: 20
                                                iconName: "audio-x-generic-symbolic"
                                                tint: LivePalette.color.primary
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                Layout.fillWidth: true
                                                text: root.activePlayer?.trackTitle || root.activePlayer?.identity || "Media"
                                                textFormat: Text.PlainText
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                color: LivePalette.color.onSurface
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: root.activePlayer?.trackArtist || (root.activePlayer?.isPlaying ? "Playing" : "Paused")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 11
                                                color: LivePalette.color.onSurfaceVariant
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Row {
                                            spacing: 4
                                            HeaderIconButton {
                                                implicitWidth: 30; implicitHeight: 30; radius: 15
                                                iconName: "media-skip-backward-symbolic"
                                                label: "Previous track"
                                                onClicked: if (root.activePlayer) root.activePlayer.previous()
                                            }
                                            Rectangle {
                                                width: 34; height: 34
                                                radius: playMouse.pressed ? 9 : (root.activePlayer?.isPlaying ? 10 : 17)
                                                color: playMouse.pressed ? Qt.darker(LivePalette.color.primary, 1.12)
                                                     : playMouse.containsMouse ? Qt.lighter(LivePalette.color.primary, 1.08)
                                                     : LivePalette.color.primary
                                                scale: playMouse.pressed ? 0.90 : (playMouse.containsMouse ? 1.05 : 1.0)
                                                Behavior on radius { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                                                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                                                SymbolIcon {
                                                    anchors.centerIn: parent
                                                    implicitWidth: 16; implicitHeight: 16
                                                    iconName: root.activePlayer?.isPlaying ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                                                    tint: LivePalette.color.onPrimary
                                                }
                                                MouseArea {
                                                    id: playMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: if (root.activePlayer) root.activePlayer.togglePlaying()
                                                }
                                            }
                                            HeaderIconButton {
                                                implicitWidth: 30; implicitHeight: 30; radius: 15
                                                iconName: "media-skip-forward-symbolic"
                                                label: "Next track"
                                                onClicked: if (root.activePlayer) root.activePlayer.next()
                                            }
                                        }
                                    }
                                }

                                // Mini Audio & Display Sliders (+ Mic Mute, Output Picker & App Mixer)
                                Rectangle {
                                    Layout.fillWidth: true
                                    radius: 22
                                    color: LivePalette.color.surfaceContainer
                                    implicitHeight: controlsCol.implicitHeight + 28

                                    ColumnLayout {
                                        id: controlsCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 12

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6

                                                Rectangle {
                                                    Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14
                                                    color: muteMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent"
                                                    SymbolIcon {
                                                        anchors.centerIn: parent
                                                        implicitWidth: 16; implicitHeight: 16
                                                        iconName: root.shellState?.volumeMuted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
                                                        tint: root.shellState?.volumeMuted ? LivePalette.color.error : LivePalette.color.primary
                                                    }
                                                    MouseArea {
                                                        id: muteMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
                                                    }
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 0
                                                    Text {
                                                        text: "Volume"
                                                        color: LivePalette.color.onSurface
                                                        font.pixelSize: 13
                                                        font.weight: Font.Medium
                                                    }
                                                    Text {
                                                        visible: root.activeSinkLabel !== ""
                                                        Layout.fillWidth: true
                                                        text: root.activeSinkLabel
                                                        color: LivePalette.color.onSurfaceVariant
                                                        font.pixelSize: 10
                                                        elide: Text.ElideRight
                                                    }
                                                }

                                                // Instant Mic Mute pill button
                                                Rectangle {
                                                    visible: root.shellState?.micAvailable ?? false
                                                    implicitWidth: 28; implicitHeight: 24
                                                    radius: micBtnMouse.pressed ? 7 : 12
                                                    color: (root.shellState?.micMuted)
                                                        ? LivePalette.color.errorContainer
                                                        : (micBtnMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surface)
                                                    scale: micBtnMouse.pressed ? 0.90 : 1.0
                                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                                                    SymbolIcon {
                                                        anchors.centerIn: parent
                                                        implicitWidth: 13; implicitHeight: 13
                                                        iconName: (root.shellState?.micMuted)
                                                            ? "microphone-disabled-symbolic"
                                                            : "audio-input-microphone-symbolic"
                                                        tint: (root.shellState?.micMuted)
                                                            ? LivePalette.color.error
                                                            : LivePalette.color.onSurfaceVariant
                                                    }
                                                    MouseArea {
                                                        id: micBtnMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        Accessible.name: (root.shellState?.micMuted) ? "Unmute microphone" : "Mute microphone"
                                                        onClicked: if (root.shellState) root.shellState.toggleMicMute()
                                                    }
                                                }

                                                Rectangle {
                                                    radius: 8; color: LivePalette.color.surfaceContainerHigh
                                                    implicitWidth: volVal.implicitWidth + 11; implicitHeight: 22
                                                    Text {
                                                        id: volVal
                                                        anchors.centerIn: parent
                                                        text: root.shellState?.volumeMuted ? "Muted" : (root.shellState?.volumePercent ?? 0) + "%"
                                                        color: root.shellState?.volumeMuted ? LivePalette.color.error : LivePalette.color.primary
                                                        font.pixelSize: 11; font.weight: Font.DemiBold
                                                    }
                                                }

                                                // Expand output selector & app mixer
                                                Rectangle {
                                                    implicitWidth: 26; implicitHeight: 24
                                                    radius: 12
                                                    color: root.audioDrawerOpen
                                                        ? LivePalette.color.primaryContainer
                                                        : (audioExpMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent")
                                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                                    SymbolIcon {
                                                        anchors.centerIn: parent
                                                        implicitWidth: 13; implicitHeight: 13
                                                        iconName: "go-down-symbolic"
                                                        rotation: root.audioDrawerOpen ? 180 : 0
                                                        tint: root.audioDrawerOpen ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                                        Behavior on rotation { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                                    }
                                                    MouseArea {
                                                        id: audioExpMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            root.audioDrawerOpen = !root.audioDrawerOpen;
                                                            if (root.audioDrawerOpen) root.refreshAudioDetails();
                                                        }
                                                    }
                                                }
                                            }

                                            Item {
                                                Layout.fillWidth: true
                                                implicitHeight: 28
                                                BarSlider {
                                                    anchors.fill: parent
                                                    from: 0; to: 100
                                                    value: root.shellState?.volumePercent ?? 0
                                                    enabled: root.shellState?.volumeAvailable ?? false
                                                    onMoved: Quickshell.execDetached(["wpctl", "set-volume", "-l", "1", "@DEFAULT_AUDIO_SINK@", (value / 100).toFixed(2)])
                                                }
                                                WheelHandler {
                                                    enabled: root.shellState?.volumeAvailable ?? false
                                                    onWheel: event => {
                                                        const delta = event.angleDelta.y > 0 ? "3%+" : "3%-";
                                                        Quickshell.execDetached(["wpctl", "set-volume", "-l", "1", "@DEFAULT_AUDIO_SINK@", delta]);
                                                    }
                                                }
                                            }

                                            // Collapsible Output Device Picker & Per-App Volume Mixer (M3 Expressive animated reveal)
                                            Item {
                                                Layout.fillWidth: true
                                                Layout.topMargin: root.audioDrawerOpen ? 4 : 0
                                                implicitHeight: root.audioDrawerOpen ? audioInnerCol.implicitHeight : 0
                                                opacity: root.audioDrawerOpen ? 1.0 : 0.0
                                                clip: true
                                                visible: implicitHeight > 1
                                                Behavior on implicitHeight { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutCubic } }
                                                Behavior on opacity { NumberAnimation { duration: root.audioDrawerOpen ? Theme.motion.fast + 40 : 110; easing.type: Easing.OutCubic } }
                                                Behavior on Layout.topMargin { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }

                                                ColumnLayout {
                                                    id: audioInnerCol
                                                    anchors { left: parent.left; right: parent.right; top: parent.top }
                                                    spacing: 6
                                                    transform: Translate {
                                                        y: root.audioDrawerOpen ? 0 : -8
                                                        Behavior on y { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
                                                    }

                                                Text {
                                                    text: "Output device"
                                                    font.pixelSize: 11
                                                    font.weight: Font.DemiBold
                                                    color: LivePalette.color.onSurfaceVariant
                                                }

                                                Repeater {
                                                    model: root.audioSinks
                                                    delegate: Rectangle {
                                                        id: sinkRow
                                                        required property var modelData
                                                        readonly property bool isCurrent: modelData.name === root.defaultSinkName
                                                        Layout.fillWidth: true
                                                        implicitHeight: 34
                                                        radius: sinkRowMouse.pressed ? 9 : (isCurrent ? 17 : 12)
                                                        color: isCurrent
                                                            ? LivePalette.color.primaryContainer
                                                            : (sinkRowMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surface)
                                                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                                        RowLayout {
                                                            anchors.fill: parent
                                                            anchors.leftMargin: 10; anchors.rightMargin: 10
                                                            spacing: 8
                                                            SymbolIcon {
                                                                implicitWidth: 14; implicitHeight: 14
                                                                iconName: sinkRow.modelData.icon || "audio-speakers-symbolic"
                                                                tint: sinkRow.isCurrent ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                                            }
                                                            Text {
                                                                Layout.fillWidth: true
                                                                text: sinkRow.modelData.shortLabel
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 11
                                                                font.weight: sinkRow.isCurrent ? Font.DemiBold : Font.Normal
                                                                color: sinkRow.isCurrent ? LivePalette.color.primary : LivePalette.color.onSurface
                                                                elide: Text.ElideRight
                                                            }
                                                            SymbolIcon {
                                                                visible: sinkRow.isCurrent
                                                                implicitWidth: 12; implicitHeight: 12
                                                                iconName: "object-select-symbolic"
                                                                tint: LivePalette.color.primary
                                                            }
                                                        }
                                                        MouseArea {
                                                            id: sinkRowMouse
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: root.selectAudioSink(sinkRow.modelData.name)
                                                        }
                                                    }
                                                }

                                                Text {
                                                    Layout.topMargin: 4
                                                    text: "App volume"
                                                    font.pixelSize: 11
                                                    font.weight: Font.DemiBold
                                                    color: LivePalette.color.onSurfaceVariant
                                                }

                                                Repeater {
                                                    model: root.audioStreams
                                                    delegate: ColumnLayout {
                                                        id: streamRow
                                                        required property var modelData
                                                        property int localPct: modelData.percent
                                                        onModelDataChanged: localPct = modelData.percent
                                                        Layout.fillWidth: true
                                                        spacing: 3

                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 6
                                                            Rectangle {
                                                                width: 22; height: 22; radius: 11
                                                                color: streamMuteMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent"
                                                                SymbolIcon {
                                                                    anchors.centerIn: parent
                                                                    implicitWidth: 12; implicitHeight: 12
                                                                    iconName: streamRow.modelData.mute ? "audio-volume-muted-symbolic" : "multimedia-volume-control-symbolic"
                                                                    tint: streamRow.modelData.mute ? LivePalette.color.error : LivePalette.color.primary
                                                                }
                                                                MouseArea {
                                                                    id: streamMuteMouse
                                                                    anchors.fill: parent
                                                                    hoverEnabled: true
                                                                    cursorShape: Qt.PointingHandCursor
                                                                    onClicked: {
                                                                        Quickshell.execDetached(["pactl", "set-sink-input-mute", String(streamRow.modelData.index), "toggle"]);
                                                                        root.refreshAudioDetails();
                                                                    }
                                                                }
                                                            }
                                                            Text {
                                                                Layout.fillWidth: true
                                                                text: streamRow.modelData.media
                                                                    ? (streamRow.modelData.app + " · " + streamRow.modelData.media)
                                                                    : streamRow.modelData.app
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 11
                                                                color: streamRow.modelData.mute ? LivePalette.color.onSurfaceVariant : LivePalette.color.onSurface
                                                                elide: Text.ElideRight
                                                            }
                                                            Text {
                                                                text: streamRow.modelData.mute ? "Mute" : (streamRow.localPct + "%")
                                                                font.family: Theme.font.mono
                                                                font.pixelSize: 10
                                                                color: streamRow.modelData.mute ? LivePalette.color.error : LivePalette.color.onSurfaceVariant
                                                            }
                                                        }

                                                        BarSlider {
                                                            Layout.fillWidth: true
                                                            implicitHeight: 22
                                                            from: 0; to: 100
                                                            value: streamRow.localPct
                                                            onMoved: {
                                                                const pct = Math.max(0, Math.min(100, Math.round(value)));
                                                                streamRow.localPct = pct;
                                                                Quickshell.execDetached(["pactl", "set-sink-input-volume", String(streamRow.modelData.index), pct + "%"]);
                                                            }
                                                        }
                                                    }
                                                }

                                                    Text {
                                                        visible: root.audioStreams.length === 0
                                                        Layout.fillWidth: true
                                                        text: "再生中のアプリはありません"
                                                        font.pixelSize: 11
                                                        color: LivePalette.color.onSurfaceVariant
                                                        opacity: 0.75
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(LivePalette.color.outlineVariant, 0.4) }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                Rectangle {
                                                    Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14
                                                    color: brightMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent"
                                                    SymbolIcon {
                                                        anchors.centerIn: parent
                                                        implicitWidth: 16; implicitHeight: 16
                                                        iconName: "display-brightness-symbolic"
                                                        tint: root.brightness >= 0 ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                                    }
                                                    MouseArea {
                                                        id: brightMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: root.openSystemPage(2)
                                                    }
                                                }

                                                Text { text: "Brightness"; color: LivePalette.color.onSurface; font.pixelSize: 13; font.weight: Font.Medium }
                                                Item { Layout.fillWidth: true }

                                                Rectangle {
                                                    radius: 8; color: LivePalette.color.surfaceContainerHigh
                                                    implicitWidth: brightVal.implicitWidth + 12; implicitHeight: 22
                                                    Text {
                                                        id: brightVal
                                                        anchors.centerIn: parent
                                                        text: readBrightness.running && root.brightness < 0 ? "…"
                                                            : root.brightness >= 0 ? root.brightness + "%" : "N/A"
                                                        color: root.brightness >= 0 ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                                        font.pixelSize: 11; font.weight: Font.DemiBold
                                                    }
                                                }
                                            }

                                            Item {
                                                visible: root.brightness >= 0
                                                Layout.fillWidth: true
                                                implicitHeight: 28
                                                BarSlider {
                                                    anchors.fill: parent
                                                    from: 1; to: 100
                                                    value: Math.max(1, root.brightness)
                                                    onMoved: root.requestBrightness(value)
                                                }
                                                WheelHandler {
                                                    onWheel: event => {
                                                        const step = event.angleDelta.y > 0 ? 5 : -5;
                                                        root.requestBrightness(root.brightness + step);
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Interactive Quick Drop Strip (recent 3–4 mini-thumbs/chips: direct drag-out & copy!)
                                Item {
                                    id: homeDropStrip
                                    readonly property int shelfCount: root.shellState?.shelfItems?.length ?? 0
                                    readonly property int maxVisibleChips: reveal.panelWidth >= 440 ? 4 : 3
                                    readonly property var recentShelf: (root.shellState && root.shellState.shelfItems)
                                        ? root.shellState.shelfItems.slice(0, maxVisibleChips)
                                        : []
                                    readonly property bool shown: root.dockOccupied || globalDropArea.containsDrag || shelfCount > 0
                                    readonly property real targetH: !shown ? 0
                                        : (recentShelf.length > 0 ? 102 : (globalDropArea.containsDrag ? 58 : 48))
                                    Layout.fillWidth: true
                                    implicitHeight: targetH
                                    opacity: shown ? 1.0 : 0.0
                                    visible: implicitHeight > 1
                                    clip: true
                                    Behavior on implicitHeight { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: globalDropArea.containsDrag ? 22 : 20
                                        color: globalDropArea.containsDrag
                                            ? LivePalette.color.primaryContainer
                                            : LivePalette.color.surfaceContainer
                                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 8
                                            anchors.topMargin: 7
                                            anchors.bottomMargin: 8
                                            spacing: 6

                                            // Strip Header Row (click to open full Drop Shelf)
                                            Item {
                                                Layout.fillWidth: true
                                                implicitHeight: 30

                                                MouseArea {
                                                    id: dropStripMouse
                                                    anchors.fill: parent
                                                    anchors.rightMargin: 34
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.detailPage = "Drop Shelf"
                                                }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    spacing: 8

                                                    Rectangle {
                                                        Layout.preferredWidth: 28
                                                        Layout.preferredHeight: 28
                                                        radius: 14
                                                        color: globalDropArea.containsDrag
                                                            ? LivePalette.color.primary
                                                            : LivePalette.color.primaryContainer
                                                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                                        SymbolIcon {
                                                            anchors.centerIn: parent
                                                            implicitWidth: 13; implicitHeight: 13
                                                            iconName: "document-save-symbolic"
                                                            tint: globalDropArea.containsDrag ? LivePalette.color.onPrimary : LivePalette.color.primary
                                                        }
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 0
                                                        Text {
                                                            Layout.fillWidth: true
                                                            text: globalDropArea.containsDrag ? "離して Drop Shelf に追加" : "Drop Shelf"
                                                            font.pixelSize: 12
                                                            font.weight: Font.DemiBold
                                                            color: globalDropArea.containsDrag ? LivePalette.color.primary : LivePalette.color.onSurface
                                                            elide: Text.ElideRight
                                                        }
                                                        Text {
                                                            visible: homeDropStrip.recentShelf.length === 0
                                                            Layout.fillWidth: true
                                                            text: "ファイル・URL・テキストをドロップ"
                                                            font.pixelSize: 10
                                                            color: LivePalette.color.onSurfaceVariant
                                                            elide: Text.ElideRight
                                                        }
                                                    }

                                                    Rectangle {
                                                        visible: homeDropStrip.shelfCount > 0
                                                        radius: 9
                                                        implicitHeight: 18
                                                        implicitWidth: stripCntTxt.implicitWidth + 10
                                                        color: LivePalette.color.surfaceContainerHigh
                                                        Text {
                                                            id: stripCntTxt
                                                            anchors.centerIn: parent
                                                            text: String(homeDropStrip.shelfCount)
                                                            font.pixelSize: 10
                                                            font.weight: Font.DemiBold
                                                            color: LivePalette.color.primary
                                                        }
                                                    }

                                                    Rectangle {
                                                        Layout.preferredWidth: 26
                                                        Layout.preferredHeight: 26
                                                        radius: stripPasteM.pressed ? 8 : 13
                                                        color: stripPasteM.containsMouse ? LivePalette.color.primaryContainer : LivePalette.color.surface
                                                        scale: stripPasteM.pressed ? 0.90 : 1.0
                                                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                                        SymbolIcon {
                                                            anchors.centerIn: parent
                                                            implicitWidth: 12; implicitHeight: 12
                                                            iconName: "edit-paste-symbolic"
                                                            tint: stripPasteM.containsMouse ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                                        }
                                                        MouseArea {
                                                            id: stripPasteM
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            Accessible.name: "Paste clipboard to Drop Shelf"
                                                            onClicked: {
                                                                if (root.shellState && root.shellState.addShelfFromClipboard()) {
                                                                    root.triggerShelfToast("クリップボードから棚に追加しました");
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // Recent 3–4 mini-thumbs / chips (direct drag-out + 1-click copy)
                                            RowLayout {
                                                visible: homeDropStrip.recentShelf.length > 0
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 50
                                                spacing: 6

                                                Repeater {
                                                    model: homeDropStrip.recentShelf
                                                    delegate: Rectangle {
                                                        id: miniChip
                                                        required property var modelData
                                                        readonly property bool isImg: modelData.kind === "image" && !modelData.missing
                                                        readonly property bool isFile: modelData.kind === "file" || modelData.kind === "image"
                                                        readonly property bool isCopied: root.homeCopiedId !== "" && root.homeCopiedId === modelData.id
                                                        readonly property bool isMissing: !!modelData.missing
                                                        Layout.fillWidth: true
                                                        Layout.fillHeight: true
                                                        radius: miniChipMouse.pressed ? 9 : 13
                                                        color: isCopied
                                                            ? LivePalette.color.primaryContainer
                                                            : (miniChipMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surface)
                                                        scale: miniChipMouse.pressed ? 0.94 : 1.0
                                                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                                                        Drag.dragType: Drag.Automatic
                                                        Drag.supportedActions: Qt.CopyAction
                                                        Drag.mimeData: {
                                                            if (miniChip.isFile && miniChip.modelData.path) {
                                                                const uri = root.shelfPathToFileUrl(miniChip.modelData.path);
                                                                return { "text/uri-list": uri + "\r\n", "text/plain": miniChip.modelData.path };
                                                            }
                                                            return { "text/plain": String(miniChip.modelData.value || miniChip.modelData.title || "") };
                                                        }
                                                        Drag.onDragFinished: function(dropAction) {
                                                            if (root.shellState) root.shellState.shelfDraggingOut = false;
                                                            miniChip.Drag.active = false;
                                                            if (dropAction !== Qt.IgnoreAction && root.shellState && root.shellState.shelfAutoPop && !miniChip.modelData.pinned) {
                                                                root.shellState.popShelfItemsAfterDrag([miniChip.modelData.id]);
                                                            }
                                                        }

                                                        // Image thumbnail fill
                                                        ClippingRectangle {
                                                            visible: miniChip.isImg
                                                            anchors.fill: parent
                                                            anchors.margins: 2
                                                            radius: 11
                                                            color: LivePalette.color.surfaceContainerHigh

                                                            Image {
                                                                anchors.fill: parent
                                                                source: miniChip.isImg && miniChip.modelData.path ? root.shelfPathToFileUrl(miniChip.modelData.path) : ""
                                                                fillMode: Image.PreserveAspectCrop
                                                                asynchronous: true
                                                                cache: false
                                                                smooth: true
                                                            }
                                                            Rectangle {
                                                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                                                height: 17
                                                                color: miniChip.isCopied ? Qt.alpha(LivePalette.color.primary, 0.90) : Qt.alpha("#000000", 0.56)
                                                                Text {
                                                                    anchors.fill: parent
                                                                    anchors.leftMargin: 5; anchors.rightMargin: 5
                                                                    verticalAlignment: Text.AlignVCenter
                                                                    horizontalAlignment: Text.AlignHCenter
                                                                    text: miniChip.isCopied ? "Copied" : String(miniChip.modelData.title || "")
                                                                    textFormat: Text.PlainText
                                                                    font.pixelSize: 9
                                                                    font.weight: Font.Medium
                                                                    color: miniChip.isCopied ? LivePalette.color.onPrimary : "#ffffff"
                                                                    elide: Text.ElideRight
                                                                }
                                                            }
                                                        }

                                                        // Non-image compact chip body
                                                        Column {
                                                            visible: !miniChip.isImg
                                                            anchors.centerIn: parent
                                                            width: parent.width - 12
                                                            spacing: 2

                                                            SymbolIcon {
                                                                anchors.horizontalCenter: parent.horizontalCenter
                                                                implicitWidth: 14; implicitHeight: 14
                                                                iconName: miniChip.isCopied ? "object-select-symbolic" : root.shelfIconFor(miniChip.modelData)
                                                                tint: miniChip.isMissing
                                                                    ? LivePalette.color.error
                                                                    : (miniChip.isCopied || miniChip.modelData.pinned ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant)
                                                            }
                                                            Text {
                                                                width: parent.width
                                                                horizontalAlignment: Text.AlignHCenter
                                                                text: miniChip.isCopied ? "Copied" : String(miniChip.modelData.title || miniChip.modelData.value || "")
                                                                textFormat: Text.PlainText
                                                                font.pixelSize: 9
                                                                font.weight: miniChip.isCopied ? Font.DemiBold : Font.Medium
                                                                color: miniChip.isMissing
                                                                    ? LivePalette.color.error
                                                                    : (miniChip.isCopied ? LivePalette.color.primary : LivePalette.color.onSurface)
                                                                elide: Text.ElideRight
                                                            }
                                                        }

                                                        // Subtle corner indicator dot (pinned or broken link)
                                                        Rectangle {
                                                            visible: !!miniChip.modelData.pinned || miniChip.isMissing
                                                            anchors { top: parent.top; right: parent.right; margins: 4 }
                                                            width: 6; height: 6; radius: 3
                                                            color: miniChip.isMissing ? LivePalette.color.error : LivePalette.color.primary
                                                        }

                                                        MouseArea {
                                                            id: miniChipMouse
                                                            anchors.fill: parent
                                                            hoverEnabled: true
                                                            cursorShape: Qt.OpenHandCursor
                                                            property real sx: 0
                                                            property real sy: 0
                                                            property bool dragStarted: false
                                                            onPressed: function(e) { sx = e.x; sy = e.y; dragStarted = false; }
                                                            onPositionChanged: function(e) {
                                                                if (pressed && !dragStarted && (Math.abs(e.x - sx) > 6 || Math.abs(e.y - sy) > 6)) {
                                                                    dragStarted = true;
                                                                    if (root.shellState) root.shellState.shelfDraggingOut = true;
                                                                    miniChip.grabToImage(function(res) {
                                                                        if (!miniChipMouse.pressed) {
                                                                            if (root.shellState) root.shellState.shelfDraggingOut = false;
                                                                            return;
                                                                        }
                                                                        if (res && res.url) miniChip.Drag.imageSource = res.url;
                                                                        miniChip.Drag.hotSpot = Qt.point(miniChip.width * 0.5, miniChip.height * 0.5);
                                                                        miniChip.Drag.active = true;
                                                                    });
                                                                }
                                                            }
                                                            onReleased: {
                                                                if (!miniChip.Drag.active && root.shellState) root.shellState.shelfDraggingOut = false;
                                                            }
                                                            onCanceled: {
                                                                dragStarted = false;
                                                                miniChip.Drag.active = false;
                                                                if (root.shellState) root.shellState.shelfDraggingOut = false;
                                                            }
                                                            onClicked: {
                                                                if (dragStarted || !root.shellState) return;
                                                                const it = miniChip.modelData;
                                                                if (it.kind === "image" && it.path && !it.missing) {
                                                                    root.shellState.copyClipboardEntry({
                                                                        type: "image",
                                                                        id: it.path,
                                                                        path: it.path,
                                                                        mime: it.mime || "image/png"
                                                                    });
                                                                } else {
                                                                    root.shellState.copyToClipboard(String(it.value || it.path || ""));
                                                                }
                                                                root.flashHomeChip(it.id);
                                                            }
                                                            onDoubleClicked: {
                                                                const it = miniChip.modelData;
                                                                if ((it.kind === "file" || it.kind === "image" || it.kind === "url") && !it.missing) {
                                                                    Quickshell.execDetached(["xdg-open", String(it.path || it.value || "")]);
                                                                } else {
                                                                    root.detailPage = "Drop Shelf";
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Tools Section (promoted to primary access)
                                Text {
                                    Layout.fillWidth: true
                                    text: "Tools"
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    color: LivePalette.color.onSurfaceVariant
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    rowSpacing: 8
                                    columnSpacing: 8

                                    CompactTile {
                                        Layout.fillWidth: true
                                        iconName: "preferences-system-time-symbolic"
                                        title: "Daily Tools"
                                        active: !!(root.shellState?.focusTimerActive)
                                        badge: (root.shellState?.focusTimerActive)
                                            ? root.shellState.formatTimerClock(root.shellState.focusTimerSeconds)
                                            : ""
                                        onClicked: root.detailPage = "Daily Tools"
                                    }
                                    CompactTile {
                                        Layout.fillWidth: true
                                        iconName: "edit-paste-symbolic"
                                        title: "Clipboard"
                                        badge: (root.shellState?.clipboardHistory?.length ?? 0) > 0
                                            ? String(root.shellState.clipboardHistory.length)
                                            : ""
                                        onClicked: root.detailPage = "Clipboard"
                                    }
                                    CompactTile {
                                        Layout.fillWidth: true
                                        iconName: "view-grid-symbolic"
                                        title: "Windows"
                                        onClicked: root.detailPage = "Windows"
                                    }
                                    CompactTile {
                                        Layout.fillWidth: true
                                        iconName: "document-save-symbolic"
                                        title: "Drop Shelf"
                                        badge: (root.shellState?.shelfItems?.length ?? 0) > 0
                                            ? String(root.shellState.shelfItems.length)
                                            : ""
                                        onClicked: root.detailPage = "Drop Shelf"
                                    }
                                    CompactTile {
                                        Layout.fillWidth: true
                                        Layout.columnSpan: 2
                                        iconName: "input-gaming-symbolic"
                                        title: "Stream Deck"
                                        badge: "MK.2"
                                        onClicked: root.detailPage = "Stream Deck"
                                    }
                                }

                                // Footer Customize & System Settings row
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    columnSpacing: 8

                                    CompactTile {
                                        Layout.fillWidth: true
                                        iconName: "applications-graphics-symbolic"
                                        title: "Customize"
                                        onClicked: root.detailPage = "Customize"
                                    }
                                    CompactTile {
                                        Layout.fillWidth: true
                                        iconName: "preferences-system-symbolic"
                                        title: "System Settings"
                                        onClicked: root.openSystemPage(0)
                                    }
                                }

                                Item { implicitHeight: 6 }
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
                                        radius: pMouse.pressed ? 14 : (selected ? 26 : 18)
                                        color: selected ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                                        scale: pMouse.pressed ? 0.95 : 1.0
                                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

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
                                                width: 34; height: 34; radius: 17
                                                color: palTile.modelData.color
                                                Text {
                                                    anchors.centerIn: parent
                                                    visible: scale > 0.01
                                                    scale: palTile.selected ? 1.0 : 0.0
                                                    text: "✓"
                                                    font.pixelSize: 15
                                                    font.weight: Font.Bold
                                                    color: "#1b2636"
                                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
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
                                            height: 32; radius: aiChipMouse.pressed ? 8 : (selected ? 10 : 16); width: aiChipRow.implicitWidth + 20
                                            color: selected ? LivePalette.color.primaryContainer : "transparent"
                                            border.width: selected ? 0 : 1; border.color: LivePalette.color.outlineVariant
                                            scale: aiChipMouse.pressed ? 0.92 : 1.0
                                            Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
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
                                            height: 30; radius: qiChipMouse.pressed ? 8 : (selected ? 9 : 15); width: qiTxt.implicitWidth + 22
                                            color: selected ? LivePalette.color.primaryContainer : "transparent"
                                            border.width: selected ? 0 : 1; border.color: LivePalette.color.outlineVariant
                                            scale: qiChipMouse.pressed ? 0.92 : 1.0
                                            Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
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
                                            height: 32; radius: eqChipMouse.pressed ? 8 : (selected ? 10 : 16); width: eqTxt.implicitWidth + 22
                                            color: selected ? LivePalette.color.primaryContainer : "transparent"
                                            border.width: selected ? 0 : 1; border.color: LivePalette.color.outlineVariant
                                            scale: eqChipMouse.pressed ? 0.92 : 1.0
                                            Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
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
                                            radius: 14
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
                                    radius: monFiltMouse.pressed ? 8 : (root.windowsCurrentMonitorOnly ? 10 : 14)
                                    implicitWidth: monFiltRow.implicitWidth + 14
                                    implicitHeight: 26
                                    color: root.windowsCurrentMonitorOnly
                                        ? LivePalette.color.primaryContainer
                                        : LivePalette.color.surfaceContainer
                                    scale: monFiltMouse.pressed ? 0.93 : 1.0
                                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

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
                                        radius: winMouse.pressed ? 11 : 16
                                        color: LivePalette.color.surfaceContainer
                                        clip: true
                                        scale: winMouse.pressed ? 0.94 : (hovered ? 1.02 : 1.0)
                                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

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
                                            width: 24; height: 24; radius: 12
                                            opacity: winCard.hovered ? 1.0 : 0.0
                                            scale: winCloseMouse.pressed ? 0.86 : (winCard.hovered ? 1.0 : 0.8)
                                            color: winCloseMouse.containsMouse
                                                ? LivePalette.color.errorContainer
                                                : Qt.alpha(LivePalette.color.surface, 0.84)
                                            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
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

                            ToolCard {
                                Layout.fillWidth: true
                                iconName: "camera-photo-symbolic"
                                title: "Screenshot Studio"
                                subtitle: "Capture, annotate, pixelate or copy"
                                enabled: !root.capturePending
                                onClicked: root.triggerCapture("screenshot")
                            }
                            ToolCard {
                                Layout.fillWidth: true
                                iconName: (root.shellState?.recordingActive) ? "media-playback-stop-symbolic" : "media-record-symbolic"
                                title: (root.shellState?.recordingActive) ? "Stop Recording" : "Screen Recording"
                                subtitle: (root.shellState?.recordingActive)
                                    ? ("Recording " + Math.floor((root.shellState?.recordingSeconds ?? 0) / 60) + ":" + String((root.shellState?.recordingSeconds ?? 0) % 60).padStart(2, "0") + " · Click to stop")
                                    : "Record region, window or monitor (MP4)"
                                active: !!(root.shellState?.recordingActive)
                                enabled: !root.capturePending
                                onClicked: {
                                    if (root.shellState?.recordingActive) root.shellState.stopRecording();
                                    else root.triggerCapture("record");
                                }
                            }
                            ToolCard {
                                Layout.fillWidth: true
                                iconName: "document-save-symbolic"
                                title: "Quick Save Region"
                                subtitle: "Select an area to save & copy immediately"
                                enabled: !root.capturePending
                                onClicked: root.triggerCapture("quicksave")
                            }
                            ToolCard {
                                Layout.fillWidth: true
                                iconName: "edit-find-symbolic"
                                title: "Read Screen Text (OCR)"
                                subtitle: "Extract text from a selected area"
                                enabled: !root.capturePending
                                onClicked: root.triggerCapture("ocr")
                            }
                            ToolCard {
                                Layout.fillWidth: true
                                iconName: "preferences-desktop-locale-symbolic"
                                title: "Translate Screen Text"
                                subtitle: "Recognize text & open Google Translate"
                                enabled: !root.capturePending
                                onClicked: translationConsent.open()
                            }
                            ToolCard {
                                Layout.fillWidth: true
                                iconName: "system-search-symbolic"
                                title: "Image Search"
                                subtitle: "Visual search a screen region"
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
                                    easing.type: root.opened ? Easing.OutBack : Easing.OutCubic
                                    easing.overshoot: root.opened ? Theme.motion.overshootGentle : 0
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
                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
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
                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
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
                                    NumberAnimation { property: "scale"; from: 0.92; to: 1; duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard }
                                    NumberAnimation { property: "x"; from: 20; to: 0; duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
                                }
                                remove: Transition {
                                    NumberAnimation { property: "opacity"; to: 0; duration: Theme.motion.exit; easing.type: Easing.OutCubic }
                                    NumberAnimation { property: "x"; to: 32; duration: Theme.motion.exit; easing.type: Easing.OutCubic }
                                }
                                displaced: Transition {
                                    NumberAnimation { properties: "y"; duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
                                }

                                delegate: Rectangle {
                                    id: notifItem
                                    required property var modelData
                                    required property int index
                                    width: history.width - 8
                                    implicitHeight: notifCol.implicitHeight + 22
                                    radius: notifMouse.pressed ? 14 : 20
                                    color: LivePalette.color.surfaceContainer
                                    scale: notifMouse.pressed ? 0.97 : 1.0
                                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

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
            radius: 18
            color: globalDropArea.containsDrag
                ? LivePalette.color.primary
                : (showUndo ? LivePalette.color.surfaceContainerHigh : LivePalette.color.primaryContainer)
            opacity: shown ? 1.0 : 0.0
            scale: shown ? 1.0 : 0.88
            visible: opacity > 0.01
            Behavior on anchors.bottomMargin { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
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
                    radius: 12
                    color: LivePalette.color.primary
                    scale: undoHomeM.pressed ? 0.92 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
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
            Behavior on height { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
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
            radius: 13
            color: LivePalette.color.primaryContainer
            opacity: root.resizing ? 1.0 : 0.0
            scale: root.resizing ? 1.0 : 0.86
            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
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
