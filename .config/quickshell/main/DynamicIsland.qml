import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes
import "Theme.js" as Theme

PanelWindow {
    id: root

    property var shellState
    property var panelDate: new Date()
    property int volumePercent: 0
    property bool volumeMuted: false
    property bool volumeAvailable: false
    property string networkLabel: "OFF"
    property string weatherTemp: ""
    property string weatherDescription: ""
    property string weatherIcon: "weather-clear-symbolic"
    property var earthquakeInfo: ({})
    property var earthquakeHistory: []
    property bool earthquakeLoading: false
    property bool earthquakeLive: false
    signal earthquakeRefreshRequested()
    property bool focusTimerActive: false
    property bool focusTimerRunning: false
    property int focusTimerSeconds: 0
    property real focusTimerProgress: 0
    property string focusTimerLabel: "Focus"
    signal focusTimerToggleRequested()
    signal focusTimerStopRequested()
    property var settingsController
    property bool entered: false
    property bool expanded: false
    property string expandedView: "dashboard"
    property bool volumeScrolling: false
    property bool islandDropFlash: false
    property string islandDropMessage: ""
    readonly property bool dropDragActive: islandDropArea.containsDrag
    readonly property bool dropBannerActive: !root.expanded && (dropDragActive || islandDropFlash)
    property real leftDockOffset: 0
    property real animatedDockOffset: leftDockOffset
    Behavior on animatedDockOffset {
        NumberAnimation {
            duration: root.leftDockOffset > 0 ? 420 : 320
            easing.type: Easing.OutCubic
        }
    }

    readonly property var player: Mpris.players.values.find(p => p.isPlaying)
        || Mpris.players.values[0] || null
    readonly property bool musicPlaying: !!(player && player.isPlaying)

    FontLoader { id: uiFont; source: "fonts/GoogleSansFlex.ttf" }
    readonly property string uiFontFamily: uiFont.status === FontLoader.Ready ? uiFont.name : Theme.font.ui

    implicitHeight: root.screen ? root.screen.height : 1080
    color: "transparent"
    exclusiveZone: Theme.shape.islandReservation
    mask: root.expanded ? null : islandRegion
    focusable: false

    anchors {
        left: true
        right: true
        top: true
    }

    WlrLayershell.layer: WlrLayer.Overlay

    Region { id: islandRegion; item: island }

    IpcHandler {
        target: "island_" + (root.screen?.name ?? "main")
        function toggle(): void {
            if (root.expanded) root.expanded = false;
            else { root.expandedView = "dashboard"; root.expanded = true; }
        }
        function open(): void { root.expandedView = "dashboard"; root.expanded = true; }
        function openEarthquake(): void { root.expandedView = "earthquake"; root.expanded = true; root.earthquakeRefreshRequested(); }
        function close(): void { root.expanded = false; }
    }

    Timer {
        id: volScrollReset
        interval: 1300
        onTriggered: root.volumeScrolling = false
    }
    Timer {
        id: islandDropFlashTimer
        interval: 1500
        onTriggered: root.islandDropFlash = false
    }
    function triggerIslandDropFlash(msg) {
        islandDropMessage = msg || "Drop Shelf に追加しました";
        islandDropFlash = true;
        islandDropFlashTimer.restart();
    }

    // Dismiss overlay over left rail when expanded
    PanelWindow {
        screen: root.screen
        visible: root.expanded && !root.fullscreenActive
        implicitWidth: Theme.shape.railReservation
        anchors { left: true; top: true; bottom: true }
        color: "transparent"
        focusable: false
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.expanded = false
        }
    }

    // Dismiss overlay on other monitors when expanded
    Variants {
        model: Quickshell.screens.filter(screen => screen !== root.screen)
        PanelWindow {
            required property var modelData
            screen: modelData
            visible: root.expanded && !root.fullscreenActive
            anchors { left: true; right: true; top: true; bottom: true }
            color: "transparent"
            focusable: false
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: root.expanded = false
            }
        }
    }

    readonly property real maxPanelHeight: root.screen ? root.screen.height - 40 : 1040
    readonly property real dashboardHeight: Math.min(640, maxPanelHeight)
    readonly property real earthquakeHeight: Math.min(600, maxPanelHeight)
    readonly property real targetExpandedHeight: expandedView === "earthquake" ? earthquakeHeight : dashboardHeight
    readonly property real availWidth: root.width > 0 ? root.width : (root.screen ? root.screen.width - Theme.shape.railReservation : 1860)
    readonly property real collapsedHeight: root.dropBannerActive ? 54 : Theme.shape.islandHeight
    readonly property real collapsedPaddingX: 16
    readonly property real collapsedSectionSpacing: 16
    readonly property real collapsedWidth: Math.round(Math.min(
        availWidth - 180,
        Math.max(
            root.dropBannerActive ? 310 : 300,
            root.dropBannerActive ? (islandDropBannerRow.implicitWidth + 56) : (collapsedRow.implicitWidth + collapsedPaddingX * 2)
        )
    ))
    readonly property real expandedWidth: Math.round(Math.min(availWidth - 32, 576))

    MouseArea {
        anchors.fill: parent
        enabled: root.expanded
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: root.expanded = false
    }

    readonly property var hyprMonitor: Hyprland.monitorFor(root.screen)
    readonly property bool fullscreenActive: !!(hyprMonitor && hyprMonitor.activeWorkspace && hyprMonitor.activeWorkspace.hasFullscreen)
    visible: !fullscreenActive
    onFullscreenActiveChanged: if (fullscreenActive) root.expanded = false

    readonly property string clockFontFamily: Theme.font.display

    Component.onCompleted: Qt.callLater(function() {
        root.entered = true;
    })

    // Top-attached Dynamic Island Notch — single unified GPU-curved Shape (zero seams, exact concentricity)
    Item {
        id: island

        property real joinRadius: root.expanded ? 24 : (root.dropBannerActive ? 22 : 18)
        property real bottomRadius: root.expanded ? 38 : (root.dropBannerActive ? 26 : 20)
        readonly property real curve: 0.55228475

        x: {
            const screenW = root.screen ? root.screen.width : 1920;
            const winW = parent ? parent.width : screenW;
            const screenOffset = screenW - winW;
            const physicalCenter = screenW * 0.5 + root.animatedDockOffset * 0.5;
            const rawX = Math.round(physicalCenter - width * 0.5 - screenOffset);
            const pad = island.joinRadius + 8;
            return Math.max(pad, Math.min(Math.max(pad, winW - width - pad), rawX));
        }
        y: root.entered ? Theme.shape.islandInset : -root.collapsedHeight
        width: root.expanded ? root.expandedWidth : root.collapsedWidth
        height: root.expanded ? root.targetExpandedHeight : root.collapsedHeight
        opacity: root.entered ? 1 : 0
        clip: false

        Behavior on width {
            NumberAnimation {
                duration: root.expanded ? Theme.motion.spatial : 240
                easing.type: root.expanded ? Easing.OutBack : Easing.OutCubic
                easing.overshoot: root.expanded ? 0.50 : 0
            }
        }
        Behavior on height {
            NumberAnimation {
                duration: root.expanded ? Theme.motion.spatialSlow : 220
                easing.type: root.expanded ? Easing.OutBack : Easing.OutCubic
                easing.overshoot: root.expanded ? Theme.motion.overshootGentle : 0
            }
        }
        Behavior on joinRadius { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        Behavior on bottomRadius { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: Theme.motion.spatialSlow; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: Theme.motion.standard; easing.type: Easing.OutCubic } }

        // Single continuous vector path: top-left concave flare + body + rounded bottom + top-right concave flare
        Shape {
            id: notchShape
            readonly property real j: Math.max(0, Math.min(island.joinRadius, island.height * 0.48))
            readonly property real r: Math.max(0, Math.min(island.bottomRadius, island.height - j, island.width * 0.5))
            readonly property real w: island.width
            readonly property real h: island.height
            readonly property real k: island.curve

            x: -j
            y: 0
            width: w + j * 2
            height: h
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                fillColor: LivePalette.color.surface
                strokeWidth: 0
                Behavior on fillColor { ColorAnimation { duration: Theme.motion.fast } }

                // Top-left tip → top-right tip
                startX: 0
                startY: 0
                PathLine { x: notchShape.w + notchShape.j * 2; y: 0 }

                // Top-right concave quarter-circle flare: (w + 2j, 0) → (w + j, j)
                PathCubic {
                    control1X: notchShape.w + notchShape.j * (2 - notchShape.k)
                    control1Y: 0
                    control2X: notchShape.w + notchShape.j
                    control2Y: notchShape.j * (1 - notchShape.k)
                    x: notchShape.w + notchShape.j
                    y: notchShape.j
                }

                // Right vertical edge → bottom-right convex corner
                PathLine { x: notchShape.w + notchShape.j; y: notchShape.h - notchShape.r }
                PathCubic {
                    control1X: notchShape.w + notchShape.j
                    control1Y: notchShape.h - notchShape.r * (1 - notchShape.k)
                    control2X: notchShape.w + notchShape.j - notchShape.r * (1 - notchShape.k)
                    control2Y: notchShape.h
                    x: notchShape.w + notchShape.j - notchShape.r
                    y: notchShape.h
                }

                // Bottom edge → bottom-left convex corner
                PathLine { x: notchShape.j + notchShape.r; y: notchShape.h }
                PathCubic {
                    control1X: notchShape.j + notchShape.r * (1 - notchShape.k)
                    control1Y: notchShape.h
                    control2X: notchShape.j
                    control2Y: notchShape.h - notchShape.r * (1 - notchShape.k)
                    x: notchShape.j
                    y: notchShape.h - notchShape.r
                }

                // Left vertical edge → top-left concave quarter-circle flare: (j, j) → (0, 0)
                PathLine { x: notchShape.j; y: notchShape.j }
                PathCubic {
                    control1X: notchShape.j
                    control1Y: notchShape.j * (1 - notchShape.k)
                    control2X: notchShape.j * notchShape.k
                    control2Y: 0
                    x: 0
                    y: 0
                }
            }
        }

        // Swallow clicks inside the island body
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: function(event) { event.accepted = true; }
        }

        // ================= Collapsed Floating Capsule Strip =================
        Item {
            id: collapsedRow
            readonly property bool hasExt: islandExtension.source.toString() !== ""
            readonly property real extW: hasExt ? extPill.width : 0
            readonly property real timerW: root.focusTimerActive ? timerPill.width : 0
            readonly property real leftSideWidth: extW + timerW + (hasExt && root.focusTimerActive ? leftGroup.spacing : 0)
            readonly property real rightSideWidth: utilityGroup.implicitWidth
            readonly property real sideSlotWidth: Math.max(leftSideWidth, rightSideWidth)
            implicitWidth: sideSlotWidth > 0
                ? clockPill.width + (sideSlotWidth + root.collapsedSectionSpacing) * 2
                : clockPill.width
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: root.collapsedPaddingX
            anchors.rightMargin: root.collapsedPaddingX
            height: root.collapsedHeight
            opacity: (root.expanded || root.dropBannerActive) ? 0 : 1
            scale: (root.expanded || root.dropBannerActive) ? 0.92 : 1.0
            visible: opacity > 0.01
            enabled: !root.expanded && !root.dropBannerActive

            Behavior on opacity { NumberAnimation { duration: root.expanded ? 90 : 180; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            // Left Group: Activity Pill + optional live Focus Timer Pill
            Row {
                id: leftGroup
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 5

                // Left Activity Pill (concentric radius 14 inside outer 20 with 6px margin)
                Rectangle {
                    id: extPill
                    readonly property bool musicHighlighted: root.settingsController.islandDisplay === "music" && root.musicPlaying
                    visible: islandExtension.source.toString() !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(208, Math.max(72, (islandExtension.item ? islandExtension.item.implicitWidth : 80) + 16))
                    height: 28
                    radius: 14
                    color: musicHighlighted
                        ? LivePalette.color.primaryContainer
                        : LivePalette.color.surfaceContainer

                    Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                    Loader {
                        id: islandExtension
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        source: root.settingsController.islandDisplay === "music" ? "IslandMusic.qml"
                            : root.settingsController.islandDisplay === "earthquake" ? "IslandEarthquake.qml"
                            : root.settingsController.islandDisplay === "custom" ? root.settingsController.islandPlugin : ""
                        onLoaded: {
                            if (item && "paletteColors" in item) item.paletteColors = Qt.binding(() => LivePalette.color);
                            if (item && "player" in item) item.player = Qt.binding(function() { return root.player; });
                            if (item && "earthquakeInfo" in item) item.earthquakeInfo = Qt.binding(() => root.earthquakeInfo);
                            if (item && "loading" in item) item.loading = Qt.binding(() => root.earthquakeLoading);
                            if (item && item.clicked) item.clicked.connect(function() {
                                if (root.expanded && root.expandedView === "earthquake") {
                                    root.expanded = false;
                                } else {
                                    root.expandedView = "earthquake";
                                    root.expanded = true;
                                    root.earthquakeRefreshRequested();
                                }
                            });
                        }
                    }
                }

                // Live Focus Timer Pill (shown while Daily Tools timer is active)
                Rectangle {
                    id: timerPill
                    visible: root.focusTimerActive
                    anchors.verticalCenter: parent.verticalCenter
                    width: timerPillRow.implicitWidth + 16
                    height: 28
                    clip: true
                    radius: timerPillMouse.pressed ? 9 : 14
                    color: root.focusTimerRunning
                        ? LivePalette.color.primaryContainer
                        : LivePalette.color.surfaceContainerHigh
                    scale: timerPillMouse.pressed ? 0.93 : (timerPillMouse.containsMouse ? 1.04 : 1.0)
                    Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                    // Subtle live progress fill sweep
                    Rectangle {
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        height: 2.5
                        width: parent.width * Math.max(0, Math.min(1, root.focusTimerProgress))
                        color: root.focusTimerRunning ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                        opacity: 0.78
                        Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    }

                    Row {
                        id: timerPillRow
                        anchors.centerIn: parent
                        spacing: 5

                        SymbolIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: 12; implicitHeight: 12
                            iconName: root.focusTimerRunning ? "alarm-symbolic" : "media-playback-pause-symbolic"
                            tint: root.focusTimerRunning ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: {
                                const s = Math.max(0, root.focusTimerSeconds);
                                const h = Math.floor(s / 3600);
                                const m = Math.floor((s % 3600) / 60);
                                const r = s % 60;
                                return h > 0
                                    ? (h + ":" + String(m).padStart(2, "0") + ":" + String(r).padStart(2, "0"))
                                    : (m + ":" + String(r).padStart(2, "0"));
                            }
                            font.family: Theme.font.mono
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: root.focusTimerRunning ? LivePalette.color.primary : LivePalette.color.onSurface
                        }
                    }

                    MouseArea {
                        id: timerPillMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton) root.focusTimerStopRequested();
                            else root.focusTimerToggleRequested();
                        }
                    }
                }
            }

            // Center Clock & Date Trigger Pill
            Rectangle {
                id: clockPill
                anchors.centerIn: parent
                width: clockRow.implicitWidth + 18
                height: 28
                radius: clockMouse.pressed ? 9 : 14
                color: clockMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent"
                scale: clockMouse.pressed ? 0.94 : 1.0
                Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                Row {
                    id: clockRow
                    anchors.centerIn: parent
                    spacing: 7

                    RollingClock {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Qt.formatDateTime(root.panelDate, "HH:mm")
                        fontFamily: root.clockFontFamily
                        fontPixelSize: 18
                        fontWeight: Font.Normal
                        textColor: LivePalette.color.onSurface
                    }

                    Rectangle {
                        width: 3; height: 3; radius: 1.5
                        anchors.verticalCenter: parent.verticalCenter
                        color: LivePalette.color.outlineVariant
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Qt.formatDateTime(root.panelDate, "M/d ddd")
                        font.family: root.uiFontFamily
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: LivePalette.color.onSurfaceVariant
                    }
                }

                MouseArea {
                    id: clockMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.expandedView = "dashboard";
                        root.expanded = true;
                    }
                }
            }

            // Right M3 Expressive Connected Utility Group (Weather + Volume)
            Row {
                id: utilityGroup
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3

                // Weather Pill (left half of connected group when visible)
                Rectangle {
                    id: weatherPill
                    visible: !!root.weatherTemp
                    anchors.verticalCenter: parent.verticalCenter
                    width: weatherRow.implicitWidth + 16
                    height: 28
                    topLeftRadius: weatherMouse.pressed ? 10 : 14
                    bottomLeftRadius: weatherMouse.pressed ? 10 : 14
                    topRightRadius: weatherMouse.pressed ? 10 : 6
                    bottomRightRadius: weatherMouse.pressed ? 10 : 6
                    color: weatherMouse.containsMouse
                        ? LivePalette.color.surfaceContainerHigh
                        : LivePalette.color.surfaceContainer
                    scale: weatherMouse.pressed ? 0.94 : 1.0
                    Behavior on topLeftRadius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on bottomLeftRadius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on topRightRadius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on bottomRightRadius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                    Row {
                        id: weatherRow
                        anchors.centerIn: parent
                        spacing: 4

                        SymbolIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: 13
                            implicitHeight: 13
                            iconName: root.weatherIcon
                            tint: LivePalette.color.primary
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.weatherTemp
                            color: LivePalette.color.onSurface
                            font.family: root.uiFontFamily
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }

                    MouseArea {
                        id: weatherMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.expandedView = "dashboard";
                            root.expanded = true;
                        }
                    }
                }

                // Volume Pill (right half of connected group; morphs to full capsule while scrolling/muted)
                Rectangle {
                    id: volPill
                    readonly property bool detachedShape: !weatherPill.visible || root.volumeScrolling || root.volumeMuted
                    anchors.verticalCenter: parent.verticalCenter
                    width: volumeContent.implicitWidth + 16
                    height: 28
                    topLeftRadius: volMouse.pressed ? 10 : (detachedShape ? 14 : 6)
                    bottomLeftRadius: volMouse.pressed ? 10 : (detachedShape ? 14 : 6)
                    topRightRadius: volMouse.pressed ? 10 : 14
                    bottomRightRadius: volMouse.pressed ? 10 : 14
                    color: root.volumeMuted
                        ? LivePalette.color.errorContainer
                        : (root.volumeScrolling
                            ? LivePalette.color.primaryContainer
                            : (volMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer))
                    scale: volMouse.pressed ? 0.94 : 1.0
                    Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on topLeftRadius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on bottomLeftRadius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on topRightRadius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on bottomRightRadius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                    Row {
                        id: volumeContent
                        anchors.centerIn: parent
                        spacing: 5

                        SymbolIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: 13
                            implicitHeight: 13
                            iconName: root.volumeMuted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
                            tint: root.volumeMuted ? LivePalette.color.error : LivePalette.color.primary
                        }

                        // Live inline volume bar shown dynamically during wheel adjustment
                        Rectangle {
                            visible: width > 1
                            anchors.verticalCenter: parent.verticalCenter
                            width: root.volumeScrolling && !root.volumeMuted ? 46 : 0
                            height: 5
                            radius: 2.5
                            clip: true
                            color: Qt.alpha(LivePalette.color.surface, 0.65)
                            Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                            Rectangle {
                                width: parent.width * Math.max(0, Math.min(100, root.volumePercent)) / 100
                                height: parent.height
                                radius: 2.5
                                color: LivePalette.color.primary
                                Behavior on width { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.volumeMuted ? "Muted"
                                : root.volumeAvailable ? root.volumePercent + "%" : "—"
                            color: root.volumeMuted ? LivePalette.color.error : LivePalette.color.onSurface
                            font.family: root.uiFontFamily
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }

                    MouseArea {
                        id: volMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
                        onWheel: function(wheel) {
                            root.volumeScrolling = true;
                            volScrollReset.restart();
                            const amount = wheel.angleDelta.y > 0 ? "2%+" : "2%-";
                            Quickshell.execDetached([
                                "wpctl", "set-volume", "-l", "1",
                                "@DEFAULT_AUDIO_SINK@", amount
                            ]);
                        }
                    }
                }
            }
        }

        // ================= Expanded Sheet Content (seamlessly replaces strip) =================
        Item {
            id: dashboardViewport
            anchors.fill: parent
            anchors.margins: 14
            clip: true
            visible: opacity > 0.01
            opacity: root.expanded ? 1 : 0
            scale: root.expanded ? 1.0 : 0.96
            transformOrigin: Item.Top
            enabled: root.expanded

            Behavior on opacity {
                NumberAnimation {
                    duration: root.expanded ? 220 : 100
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: root.expanded ? 260 : 120
                    easing.type: Easing.OutCubic
                }
            }

            Dashboard {
                readonly property bool activeView: root.expandedView === "dashboard"
                x: activeView ? 0 : 24
                opacity: activeView ? 1 : 0
                visible: opacity > 0.01
                enabled: root.expanded && activeView
                width: parent.width
                height: root.dashboardHeight - 28
                Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                panelDate: root.panelDate
                player: root.player
                volumePercent: root.volumePercent
                volumeMuted: root.volumeMuted
                volumeAvailable: root.volumeAvailable
                weatherCity: root.settingsController.weatherCity
                weatherTemp: root.weatherTemp
                weatherDescription: root.weatherDescription
                weatherIcon: root.weatherIcon
                onSettingsRequested: {
                    root.expanded = false;
                    root.settingsController.open(root.screen);
                }
                onCloseRequested: root.expanded = false
            }

            EarthquakePanel {
                readonly property bool activeView: root.expandedView === "earthquake"
                x: activeView ? 0 : -24
                opacity: activeView ? 1 : 0
                visible: opacity > 0.01
                enabled: root.expanded && activeView
                width: parent.width
                height: root.earthquakeHeight - 28
                Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                history: root.earthquakeHistory
                loading: root.earthquakeLoading
                liveMode: root.earthquakeLive
                onRefreshRequested: root.earthquakeRefreshRequested()
                onCloseRequested: root.expanded = false
            }
        }

        // ================= Alcove-style Notch Drop Receiver Banner (Collapsed) =================
        Rectangle {
            id: islandDropBanner
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 8
                rightMargin: 8
            }
            height: 38
            radius: 19
            color: root.dropDragActive ? LivePalette.color.primary : LivePalette.color.primaryContainer
            opacity: root.dropBannerActive ? 1.0 : 0.0
            scale: root.dropBannerActive ? 1.0 : 0.88
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

            Row {
                id: islandDropBannerRow
                anchors.centerIn: parent
                spacing: 8

                SymbolIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: 16; implicitHeight: 16
                    iconName: root.dropDragActive ? "document-save-symbolic" : "object-select-symbolic"
                    tint: root.dropDragActive ? LivePalette.color.onPrimary : LivePalette.color.primary
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.dropDragActive ? "離して Drop Shelf に追加" : root.islandDropMessage
                    font.family: root.uiFontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: root.dropDragActive ? LivePalette.color.onPrimary : LivePalette.color.primary
                }
                Rectangle {
                    visible: (root.shellState?.shelfItems?.length ?? 0) > 0
                    anchors.verticalCenter: parent.verticalCenter
                    implicitHeight: 20
                    implicitWidth: islandDropCnt.implicitWidth + 12
                    radius: 10
                    color: root.dropDragActive
                        ? Qt.alpha(LivePalette.color.onPrimary, 0.18)
                        : Qt.alpha(LivePalette.color.primary, 0.16)
                    Text {
                        id: islandDropCnt
                        anchors.centerIn: parent
                        text: String(root.shellState?.shelfItems?.length ?? 0) + " 件"
                        font.family: root.uiFontFamily
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: root.dropDragActive ? LivePalette.color.onPrimary : LivePalette.color.primary
                    }
                }
            }
        }

        // Expanded-mode subtle bottom drop feedback pill
        Rectangle {
            readonly property bool shown: root.expanded && (root.dropDragActive || root.islandDropFlash)
            z: 65
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: shown ? 16 : 6
            implicitHeight: 34
            implicitWidth: expDropRow.implicitWidth + 24
            radius: 17
            color: root.dropDragActive ? LivePalette.color.primary : LivePalette.color.primaryContainer
            opacity: shown ? 1.0 : 0.0
            scale: shown ? 1.0 : 0.88
            visible: opacity > 0.01
            Behavior on anchors.bottomMargin { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
            Row {
                id: expDropRow
                anchors.centerIn: parent
                spacing: 6
                SymbolIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: 14; implicitHeight: 14
                    iconName: root.dropDragActive ? "document-save-symbolic" : "object-select-symbolic"
                    tint: root.dropDragActive ? LivePalette.color.onPrimary : LivePalette.color.primary
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.dropDragActive ? "離して Drop Shelf に追加" : root.islandDropMessage
                    font.family: root.uiFontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                    color: root.dropDragActive ? LivePalette.color.onPrimary : LivePalette.color.primary
                }
            }
        }

        // Passive DropArea on DynamicIsland notch (Alcove-style direct drop even while closed)
        DropArea {
            id: islandDropArea
            anchors.fill: parent
            z: 70
            enabled: !(root.shellState && root.shellState.shelfDraggingOut)
            onEntered: function(drag) {
                if (drag.hasUrls || drag.hasText) drag.accept(Qt.CopyAction);
            }
            onDropped: function(drop) {
                if (!root.shellState) return;
                if (drop.hasUrls && drop.urls.length > 0) {
                    if (root.shellState.addShelfUrls(drop.urls)) {
                        drop.accept(Qt.CopyAction);
                        const n = drop.urls.length;
                        root.triggerIslandDropFlash(n > 1 ? (n + " 件を棚に追加しました") : "棚に追加しました");
                    }
                } else if (drop.hasText && drop.text.trim().length > 0) {
                    if (root.shellState.addShelfText(drop.text)) {
                        drop.accept(Qt.CopyAction);
                        root.triggerIslandDropFlash("棚に追加しました");
                    }
                }
            }
        }
    }
}
