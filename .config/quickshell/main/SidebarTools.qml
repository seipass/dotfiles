import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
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

    readonly property var hyprMonitor: Hyprland.monitorFor(root.screen)
    readonly property bool fullscreenActive: !!(hyprMonitor && hyprMonitor.activeWorkspace && hyprMonitor.activeWorkspace.hasFullscreen)
    readonly property bool dockOccupied: !root.alertsOnly && root.pinned && root.opened && !root.fullscreenActive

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

    function syncPinnedWidth() {
        if (root.shellState && root.screen?.name && !root.alertsOnly) {
            root.shellState.setPinnedToolsWidth(root.screen.name, root.dockOccupied ? reveal.panelWidth : 0);
        }
    }
    onDockOccupiedChanged: {
        syncPinnedWidth();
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
    property string currentSsid: ""

    property bool capturePending: false
    property string captureMode: "screenshot"

    readonly property var cfg: root.shellState ? root.shellState.settingsController : null
    readonly property var activePlayer: Mpris.players.values.find(p => p.isPlaying)
        || Mpris.players.values[0] || null
    readonly property bool bluetoothPowered: /Powered:\s+yes/.test(bluetoothStatus)
    readonly property string networkLabel: root.shellState ? (root.shellState.networkLabel || "OFF") : "OFF"
    readonly property bool networkConnected: networkLabel !== "OFF" && networkLabel !== ""

    readonly property string pageSubtitle: {
        if (notificationsOpen) return "Recent activity and alerts";
        switch (detailPage) {
        case "Colors": return "Material You dynamic theme & presets";
        case "Wallpapers": return "Desktop backgrounds across displays";
        case "Top Bar": return "Dynamic Island, AI Usage & Earthquake";
        case "Bar & Weather": return "Rail toggles, clock & weather location";
        case "Capture": return "Screenshot, recording, OCR & search";
        case "Windows": return "Workspaces & active windows";
        case "Daily Tools": return "Focus timer, stopwatch & notes";
        case "Clipboard": return "Recent copied text snippets";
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
        closeTools();
        captureDelay.restart();
    }

    function openSystemPage(pageIndex) {
        closeTools();
        if (root.shellState) root.shellState.openSettingsPage(root.screen, pageIndex);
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
        id: activeWifi
        command: ["nmcli", "-t", "-f", "ACTIVE,SSID", "device", "wifi"]
        stdout: StdioCollector {
            onStreamFinished: {
                const line = text.split("\n").find(l => l.startsWith("yes:"));
                root.currentSsid = line ? line.slice(4).trim() : "";
            }
        }
    }

    Timer {
        id: cityDebounce
        interval: 320
        onTriggered: if (root.cfg) root.cfg.searchCity(weatherCityInput.text)
    }

    onDetailPageChanged: {
        if (opened && !notificationsOpen) detailMotion.restart();
        if (detailPage === "Bar & Weather" && root.cfg) {
            weatherCityInput.text = root.cfg.weatherCity;
            root.cfg.citySuggestions = [];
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
        detailPage = "";
        if (alertsOnly) {
            if (shellState) shellState.unreadNotifications = 0;
        } else {
            brightnessUserChanged = false;
            if (!readBrightness.running) readBrightness.running = true;
            if (!bluetooth.running) bluetooth.running = true;
            if (!connectedDevices.running) connectedDevices.running = true;
            if (networkLabel === "WIFI" && !activeWifi.running) activeWifi.running = true;
        }
    }

    function toggle() {
        if (opened) closeTools();
        else openTools();
    }

    function openTools() {
        closeTimer.stop();
        closing = false;
        opened = true;
    }

    function closeTools() {
        if (!opened) return;
        pinned = false;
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
        implicitWidth: reveal.panelWidth
        exclusiveZone: root.dockOccupied ? reveal.panelWidth : 0
        color: "transparent"
        focusable: false
        mask: Region { width: 0; height: 0 }
        WlrLayershell.layer: WlrLayer.Top
    }

    visible: (opened || closing) && !fullscreenActive
    anchors { left: true; right: true; top: true; bottom: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: opened && (detailPage === "Daily Tools" || detailPage === "Clipboard" || detailPage === "Bar & Weather") ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    WlrLayershell.layer: WlrLayer.Overlay
    mask: root.opened ? (root.alertsOnly ? null : panelInput) : emptyInput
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
        readonly property real panelWidth: Math.min(392, Math.max(1, screenW - Theme.shape.railWidth - (root.alertsOnly ? 16 : 0)))
        onPanelWidthChanged: root.syncPinnedWidth()
        property real slideWidth: root.opened ? panelWidth : 0
        readonly property real slideRatio: panelWidth > 0 ? Math.max(0, Math.min(1, slideWidth / panelWidth)) : 0
        readonly property real activeConcave: root.concaveRadius * slideRatio
        Behavior on slideWidth {
            enabled: !root.alertsOnly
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
                if (root.detailPage) root.detailPage = "";
                else if (!root.pinned) root.closeTools();
            }

            contentItem: ColumnLayout {
                spacing: 14

                // ================= HEADER =================
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    HeaderIconButton {
                        visible: !!root.detailPage
                        iconName: "go-previous-symbolic"
                        label: "Back"
                        onClicked: root.detailPage = ""
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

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
                                        text: "PINNED"
                                        font.family: toolsFont.name || Qt.application.font.family
                                        font.pixelSize: 9
                                        font.weight: Font.Bold
                                        font.letterSpacing: 0.6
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
                            NumberAnimation {
                                target: pageContent; property: "opacity"
                                from: 0.4; to: 1
                                duration: Theme.motion.fast; easing.type: Easing.OutCubic
                            }
                            NumberAnimation {
                                target: pageOffset; property: "x"
                                from: root.detailPage ? 20 : -14; to: 0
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

                                // Mini System Controls (2x2)
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    rowSpacing: 8
                                    columnSpacing: 8

                                    QuickTile {
                                        Layout.fillWidth: true
                                        iconName: root.networkLabel === "ETH" ? "network-wired-symbolic" : "network-wireless-symbolic"
                                        title: "Network"
                                        subtitle: root.networkLabel === "WIFI" ? (root.currentSsid || "Wi-Fi active")
                                                : root.networkLabel === "ETH" ? "Ethernet" : "Disconnected"
                                        active: root.networkConnected
                                        onClicked: root.openSystemPage(0)
                                    }

                                    QuickTile {
                                        Layout.fillWidth: true
                                        iconName: "bluetooth-symbolic"
                                        title: "Bluetooth"
                                        subtitle: !root.bluetoothStatus ? "Checking…"
                                                : !root.bluetoothPowered ? "Off"
                                                : root.connectedBluetooth.length === 1 ? root.connectedBluetooth[0].name
                                                : root.connectedBluetooth.length > 1 ? root.connectedBluetooth.length + " connected"
                                                : "Active"
                                        active: root.bluetoothPowered
                                        onClicked: root.openSystemPage(1)
                                    }

                                    QuickTile {
                                        Layout.fillWidth: true
                                        iconName: (root.shellState?.doNotDisturb ?? false)
                                            ? "notifications-disabled-symbolic"
                                            : "preferences-system-notifications-symbolic"
                                        title: "Silent"
                                        subtitle: (root.shellState?.doNotDisturb ?? false) ? "Do Not Disturb" : "Alerts on"
                                        active: root.shellState?.doNotDisturb ?? false
                                        hasChevron: false
                                        onClicked: if (root.shellState) root.shellState.doNotDisturb = !root.shellState.doNotDisturb
                                    }

                                    QuickTile {
                                        Layout.fillWidth: true
                                        iconName: "camera-photo-symbolic"
                                        title: "Capture"
                                        subtitle: "Screen & OCR"
                                        active: false
                                        onClicked: root.detailPage = "Capture"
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

                                // Mini Audio & Display Sliders
                                Rectangle {
                                    Layout.fillWidth: true
                                    radius: 22
                                    color: LivePalette.color.surfaceContainer
                                    implicitHeight: controlsCol.implicitHeight + 28

                                    ColumnLayout {
                                        id: controlsCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 14

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8

                                                Rectangle {
                                                    Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14
                                                    color: muteMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent"
                                                    SymbolIcon {
                                                        anchors.centerIn: parent
                                                        implicitWidth: 16; implicitHeight: 16
                                                        iconName: root.shellState?.volumeMuted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
                                                        tint: root.shellState?.volumeMuted ? LivePalette.color.onSurfaceVariant : LivePalette.color.primary
                                                    }
                                                    MouseArea {
                                                        id: muteMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
                                                    }
                                                }

                                                Text { text: "Volume"; color: LivePalette.color.onSurface; font.pixelSize: 13; font.weight: Font.Medium }
                                                Item { Layout.fillWidth: true }

                                                Rectangle {
                                                    radius: 8; color: LivePalette.color.surfaceContainerHigh
                                                    implicitWidth: volVal.implicitWidth + 12; implicitHeight: 22
                                                    Text {
                                                        id: volVal
                                                        anchors.centerIn: parent
                                                        text: root.shellState?.volumeMuted ? "Muted" : (root.shellState?.volumePercent ?? 0) + "%"
                                                        color: root.shellState?.volumeMuted ? LivePalette.color.onSurfaceVariant : LivePalette.color.primary
                                                        font.pixelSize: 11; font.weight: Font.DemiBold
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

                                // DOTFILES & SHELL Section
                                Text {
                                    Layout.fillWidth: true
                                    text: "DOTFILES & SHELL"
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 1.2
                                    color: LivePalette.color.onSurfaceVariant
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    rowSpacing: 8
                                    columnSpacing: 8

                                    CompactTile {
                                        Layout.fillWidth: true
                                        iconName: "applications-graphics-symbolic"
                                        title: "Colors"
                                        onClicked: root.detailPage = "Colors"
                                    }
                                    CompactTile {
                                        Layout.fillWidth: true
                                        iconName: "image-x-generic-symbolic"
                                        title: "Wallpapers"
                                        onClicked: root.detailPage = "Wallpapers"
                                    }
                                    CompactTile {
                                        Layout.fillWidth: true
                                        iconName: "view-more-symbolic"
                                        title: "Top Bar"
                                        onClicked: root.detailPage = "Top Bar"
                                    }
                                    CompactTile {
                                        Layout.fillWidth: true
                                        iconName: "preferences-desktop-theme-symbolic"
                                        title: "Bar & Weather"
                                        onClicked: root.detailPage = "Bar & Weather"
                                    }
                                }

                                ToggleRow {
                                    Layout.fillWidth: true
                                    iconName: "user-desktop-symbolic"
                                    title: "Desktop Files"
                                    subtitle: "Show ~/Desktop icons & shortcuts"
                                    checked: root.shellState?.desktopIcons ?? false
                                    onToggled: if (root.shellState) root.shellState.setDesktopIcons(!root.shellState.desktopIcons)
                                }

                                // TOOLS & SYSTEM Section
                                Text {
                                    Layout.fillWidth: true
                                    text: "TOOLS"
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 1.2
                                    color: LivePalette.color.onSurfaceVariant
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2
                                    rowSpacing: 8
                                    columnSpacing: 8

                                    CompactTile {
                                        Layout.fillWidth: true
                                        iconName: "view-grid-symbolic"
                                        title: "Windows"
                                        onClicked: root.detailPage = "Windows"
                                    }
                                    CompactTile {
                                        Layout.fillWidth: true
                                        iconName: "preferences-system-time-symbolic"
                                        title: "Daily Tools"
                                        onClicked: root.detailPage = "Daily Tools"
                                    }
                                    CompactTile {
                                        Layout.fillWidth: true
                                        iconName: "edit-paste-symbolic"
                                        title: "Clipboard"
                                        onClicked: root.detailPage = "Clipboard"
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
                                onChosen: path => { if (root.shellState) root.shellState.setWallpaper(path); }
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
                                    text: "LEFT ISLAND WIDGET"
                                    font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.2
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
                                    text: "AI USAGE INDICATOR"
                                    font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.2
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
                                    text: "EARTHQUAKE UPDATES"
                                    font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.2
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
                                ToggleRow {
                                    Layout.fillWidth: true
                                    iconName: "user-desktop-symbolic"
                                    title: "Desktop Files"
                                    subtitle: "Show files & shortcuts from ~/Desktop"
                                    checked: root.shellState?.desktopIcons ?? false
                                    onToggled: if (root.shellState) root.shellState.setDesktopIcons(!root.shellState.desktopIcons)
                                }

                                Text {
                                    Layout.topMargin: 6
                                    text: "WEATHER LOCATION"
                                    font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.2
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
                            spacing: 12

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
                                            root.closeTools();
                                        }
                                    }
                                }
                            }

                            GridView {
                                id: windowGrid
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                cellWidth: width / 2
                                cellHeight: 124
                                model: windowList.visible ? Hyprland.toplevels.values : []
                                delegate: Item {
                                    id: windowTile
                                    required property var modelData
                                    width: windowGrid.cellWidth
                                    height: windowGrid.cellHeight

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: 4
                                        radius: winMouse.pressed ? 11 : 16
                                        color: LivePalette.color.surfaceContainer
                                        clip: true
                                        scale: winMouse.pressed ? 0.94 : (winMouse.containsMouse ? 1.03 : 1.0)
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
                                                root.closeTools();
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
                        }

                        // ================= DETAIL: CLIPBOARD =================
                        ClipboardTools {
                            anchors.fill: parent
                            visible: root.opened && root.detailPage === "Clipboard"
                            shellState: root.shellState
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
                                Text { text: "RECENT"; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.2; color: LivePalette.color.onSurfaceVariant }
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
    }
}
