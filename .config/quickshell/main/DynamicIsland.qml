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
    property var settingsController
    property bool entered: false
    property bool expanded: false
    property string expandedView: "dashboard"
    property bool volumeScrolling: false

    readonly property var player: Mpris.players.values.find(p => p.isPlaying)
        || Mpris.players.values[0] || null
    readonly property bool musicPlaying: !!(player && player.isPlaying)

    FontLoader { id: uiFont; source: "fonts/GoogleSansFlex.ttf" }
    readonly property string uiFontFamily: uiFont.status === FontLoader.Ready ? uiFont.name : Theme.font.ui

    implicitHeight: root.screen ? root.screen.height : 1080
    color: "transparent"
    exclusiveZone: Theme.shape.islandReservation
    mask: root.expanded || island.height > 44 ? null : islandRegion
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
    readonly property real dashboardHeight: Math.min(648, maxPanelHeight)
    readonly property real earthquakeHeight: Math.min(600, maxPanelHeight)
    readonly property real targetExpandedHeight: expandedView === "earthquake" ? earthquakeHeight : dashboardHeight
    readonly property real availWidth: root.width > 0 ? root.width : (root.screen ? root.screen.width - Theme.shape.railReservation : 1860)
    readonly property real collapsedHeight: Theme.shape.islandHeight
    readonly property real collapsedWidth: Math.min(availWidth - 180, Math.max(280, collapsedRow.implicitWidth + 24))
    readonly property real expandedWidth: Math.min(availWidth - 32, 588)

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

    // Top-attached Dynamic Island Notch (borderless, flush to top edge with concave fillets)
    Rectangle {
        id: island

        x: Math.round((root.screen.width - width) / 2 - (root.screen.width - parent.width))
        y: root.entered ? Theme.shape.islandInset : -root.collapsedHeight
        width: root.expanded ? root.expandedWidth : root.collapsedWidth
        height: root.expanded ? root.targetExpandedHeight : root.collapsedHeight
        color: LivePalette.color.surface
        topLeftRadius: 0
        topRightRadius: 0
        bottomLeftRadius: root.expanded ? 28 : 20
        bottomRightRadius: root.expanded ? 28 : 20
        border.width: 0
        opacity: root.entered ? 1 : 0
        clip: false

        Behavior on width {
            NumberAnimation {
                duration: root.expanded ? Theme.motion.spatial : 240
                easing.type: root.expanded ? Easing.OutBack : Easing.OutCubic
                easing.overshoot: root.expanded ? 0.55 : 0
            }
        }
        Behavior on height {
            NumberAnimation {
                duration: root.expanded ? Theme.motion.spatialSlow : 220
                easing.type: root.expanded ? Easing.OutBack : Easing.OutCubic
                easing.overshoot: root.expanded ? Theme.motion.overshootGentle : 0
            }
        }
        Behavior on bottomLeftRadius { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on bottomRightRadius { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: Theme.motion.spatialSlow; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: Theme.motion.standard; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

        // Smooth top-left & top-right concave fillets seamlessly merging with top edge
        Shape {
            x: -16
            y: 0
            width: 16
            height: 16
            antialiasing: true
            ShapePath {
                fillColor: LivePalette.color.surface
                strokeWidth: 0
                startX: 0; startY: 0
                PathLine { x: 16; y: 0 }
                PathLine { x: 16; y: 16 }
                PathCubic { control1X: 16; control1Y: 7.16; control2X: 8.84; control2Y: 0; x: 0; y: 0 }
            }
        }

        Shape {
            x: island.width
            y: 0
            width: 16
            height: 16
            antialiasing: true
            ShapePath {
                fillColor: LivePalette.color.surface
                strokeWidth: 0
                startX: 16; startY: 0
                PathLine { x: 0; y: 0 }
                PathLine { x: 0; y: 16 }
                PathCubic { control1X: 0; control1Y: 7.16; control2X: 7.16; control2Y: 0; x: 16; y: 0 }
            }
        }

        // Clipped inner sheen (playing / expanded accent glow)
        Rectangle {
            anchors.fill: parent
            topLeftRadius: 0; topRightRadius: 0
            bottomLeftRadius: island.bottomLeftRadius
            bottomRightRadius: island.bottomRightRadius
            color: "transparent"
            clip: true

            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: root.expanded ? 96 : parent.height
                opacity: root.musicPlaying ? 0.14 : (root.expanded ? 0.06 : 0.0)
                Behavior on opacity { NumberAnimation { duration: 240 } }
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 1.0; color: LivePalette.color.primary }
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
        Row {
            id: collapsedRow
            anchors.centerIn: parent
            height: root.collapsedHeight
            spacing: 6
            opacity: root.expanded ? 0 : 1
            scale: root.expanded ? 0.92 : 1.0
            visible: opacity > 0.01
            enabled: !root.expanded

            Behavior on opacity { NumberAnimation { duration: root.expanded ? 90 : 180; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            // Left Activity Pill (Music / Earthquake / Battery / Custom)
            Rectangle {
                id: extPill
                visible: islandExtension.source.toString() !== ""
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(208, Math.max(68, (islandExtension.item ? islandExtension.item.implicitWidth : 80) + 14))
                height: 26
                radius: 13
                color: root.musicPlaying
                    ? Qt.alpha(LivePalette.color.primaryContainer, 0.72)
                    : LivePalette.color.surfaceContainer

                Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                Loader {
                    id: islandExtension
                    anchors.fill: parent
                    anchors.leftMargin: 7
                    anchors.rightMargin: 7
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

            // Center Clock & Date Trigger Pill
            Rectangle {
                id: clockPill
                anchors.verticalCenter: parent.verticalCenter
                width: clockRow.implicitWidth + 18
                height: 26
                radius: clockMouse.pressed ? 9 : 13
                color: clockMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent"
                scale: clockMouse.pressed ? 0.94 : 1.0
                Behavior on radius { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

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

            // Weather Pill
            Rectangle {
                visible: !!root.weatherTemp
                anchors.verticalCenter: parent.verticalCenter
                width: weatherRow.implicitWidth + 14
                height: 26
                radius: weatherMouse.pressed ? 9 : 13
                color: weatherMouse.containsMouse
                    ? LivePalette.color.surfaceContainerHigh
                    : LivePalette.color.surfaceContainer
                scale: weatherMouse.pressed ? 0.93 : 1.0
                Behavior on radius { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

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

            // Volume Pill (expands dynamically with live progress track while scrolling!)
            Rectangle {
                id: volPill
                anchors.verticalCenter: parent.verticalCenter
                width: volumeContent.implicitWidth + 14
                height: 26
                radius: volMouse.pressed ? 9 : 13
                color: root.volumeMuted
                    ? Qt.alpha(LivePalette.color.errorContainer, volMouse.containsMouse ? 0.9 : 0.72)
                    : (root.volumeScrolling
                        ? LivePalette.color.primaryContainer
                        : (volMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer))
                scale: volMouse.pressed ? 0.93 : 1.0
                Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on radius { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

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
                        text: root.volumeMuted ? "MUTE"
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

        // ================= Expanded Sheet Content (seamlessly replaces strip) =================
        Item {
            id: dashboardViewport
            anchors.fill: parent
            anchors.margins: 20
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
                height: root.dashboardHeight - 40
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
                height: root.earthquakeHeight - 40
                Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                history: root.earthquakeHistory
                loading: root.earthquakeLoading
                liveMode: root.earthquakeLive
                onRefreshRequested: root.earthquakeRefreshRequested()
                onCloseRequested: root.expanded = false
            }
        }
    }
}
