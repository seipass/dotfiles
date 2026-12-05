import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.Mpris
import QtQuick
import QtQuick.Shapes
import QtQuick.Controls
import QtQuick.Layouts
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
    readonly property var player: Mpris.players.values.find(p => p.isPlaying)
        || Mpris.players.values[0] || null

    FontLoader { id: uiFont; source: "fonts/GoogleSansFlex.ttf" }
    readonly property string uiFontFamily: uiFont.status === FontLoader.Ready ? uiFont.name : Theme.font.ui

    implicitHeight: root.screen ? root.screen.height : 1080
    color: "transparent"
    exclusiveZone: Theme.shape.islandReservation
    mask: root.expanded || island.height > Theme.shape.islandHeight + 1 ? null : islandRegion
    focusable: false

    anchors {
        left: true
        right: true
        top: true
    }

    WlrLayershell.layer: WlrLayer.Overlay

    Region { id: islandRegion; item: island }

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
    readonly property real dashboardHeight: Math.min(700, maxPanelHeight)
    readonly property real earthquakeHeight: Math.min(640, maxPanelHeight)
    readonly property real targetExpandedHeight: expandedView === "earthquake" ? earthquakeHeight : dashboardHeight
    readonly property real collapsedWidth: 556
    readonly property real expandedWidth: 604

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

    Rectangle {
        id: island

        x: Math.round((root.screen.width - width) / 2 - (root.screen.width - parent.width))
        y: root.entered ? Theme.shape.islandInset : -Theme.shape.islandHeight
        width: Math.min(parent.width - 32, root.expanded ? root.expandedWidth : root.collapsedWidth)
        height: root.expanded ? root.targetExpandedHeight : Theme.shape.islandHeight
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
                duration: root.expanded ? Theme.motion.spatial : Theme.motion.spatialFast
                easing.type: root.expanded ? Easing.OutBack : Easing.OutCubic
                easing.overshoot: root.expanded ? 0.55 : 0
            }
        }
        Behavior on height {
            NumberAnimation {
                duration: root.expanded ? Theme.motion.spatialSlow : Theme.motion.spatialFast
                easing.type: root.expanded ? Easing.OutBack : Easing.OutCubic
                easing.overshoot: root.expanded ? Theme.motion.overshootGentle : 0
            }
        }
        Behavior on bottomLeftRadius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }
        Behavior on bottomRightRadius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: Theme.motion.spatialSlow; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: Theme.motion.standard; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }

        // Swallow clicks inside the island body
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: function(event) { event.accepted = true; }
        }

        // Smooth top-left & top-right concave fillets (16x16 organic merge with frame edge)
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

        // ================= Top Bar Strip (3-zone balanced M3 Expressive pills) =================
        Item {
            id: topStrip
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: Theme.shape.islandHeight

            // Left Zone: Extension Pill (Music / Earthquake / Battery / Custom)
            Rectangle {
                id: extPill
                visible: islandExtension.source.toString() !== ""
                anchors.left: parent.left
                anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                width: 178
                height: 28
                radius: 14
                color: LivePalette.color.surfaceContainer

                Loader {
                    id: islandExtension
                    anchors.fill: parent
                    anchors.leftMargin: 6
                    anchors.rightMargin: 4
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

            // Center Zone: Interactive Clock & Date Pill
            Rectangle {
                id: clockPill
                anchors.centerIn: parent
                width: clockRow.implicitWidth + 24
                height: 30
                radius: clockMouse.pressed ? 10 : 15
                color: root.expanded && root.expandedView === "dashboard"
                    ? LivePalette.color.primaryContainer
                    : (clockMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent")
                scale: clockMouse.pressed ? 0.94 : (clockMouse.containsMouse ? 1.03 : 1.0)

                Behavior on radius { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 0.7 } }

                Row {
                    id: clockRow
                    anchors.centerIn: parent
                    spacing: 8

                    RollingClock {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Qt.formatDateTime(root.panelDate, "HH:mm")
                        fontFamily: root.clockFontFamily
                        fontPixelSize: 19
                        fontWeight: Font.Normal
                        textColor: root.expanded && root.expandedView === "dashboard"
                            ? LivePalette.color.primary
                            : LivePalette.color.onSurface
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Qt.formatDateTime(root.panelDate, "M/d (ddd)")
                        font.family: root.uiFontFamily
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: root.expanded && root.expandedView === "dashboard"
                            ? LivePalette.color.onSurface
                            : LivePalette.color.onSurfaceVariant
                    }
                }

                MouseArea {
                    id: clockMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.expanded && root.expandedView === "dashboard") root.expanded = false;
                        else { root.expandedView = "dashboard"; root.expanded = true; }
                    }
                }
            }

            // Right Zone: Weather & Volume Tonal Pills
            Row {
                id: statusItems
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                // Weather Pill
                Rectangle {
                    width: weatherRow.implicitWidth + 16
                    height: 28
                    radius: weatherMouse.pressed ? 9 : 14
                    color: weatherMouse.containsMouse
                        ? LivePalette.color.surfaceContainerHigh
                        : LivePalette.color.surfaceContainer
                    scale: weatherMouse.pressed ? 0.93 : (weatherMouse.containsMouse ? 1.03 : 1.0)
                    Behavior on radius { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: 0.7 } }

                    Row {
                        id: weatherRow
                        anchors.centerIn: parent
                        spacing: 5

                        SymbolIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: 14
                            implicitHeight: 14
                            iconName: root.weatherTemp ? root.weatherIcon : "weather-severe-alert-symbolic"
                            tint: LivePalette.color.primary
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.weatherTemp || "—"
                            color: LivePalette.color.onSurface
                            font.family: root.uiFontFamily
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                    }

                    MouseArea {
                        id: weatherMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.expanded && root.expandedView === "dashboard") root.expanded = false;
                            else { root.expandedView = "dashboard"; root.expanded = true; }
                        }
                    }
                }

                // Volume Pill
                Rectangle {
                    id: volPill
                    width: volumeContent.implicitWidth + 16
                    height: 28
                    radius: volMouse.pressed ? 9 : 14
                    color: root.volumeMuted
                        ? Qt.alpha(LivePalette.color.errorContainer, volMouse.containsMouse ? 0.9 : 0.7)
                        : (volMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer)
                    scale: volMouse.pressed ? 0.93 : (volMouse.containsMouse ? 1.03 : 1.0)
                    Behavior on radius { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: 0.7 } }

                    Row {
                        id: volumeContent
                        anchors.centerIn: parent
                        spacing: 5

                        SymbolIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: 14
                            implicitHeight: 14
                            iconName: root.volumeMuted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
                            tint: root.volumeMuted ? LivePalette.color.error : LivePalette.color.primary
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.volumeMuted ? "MUTE"
                                : root.volumeAvailable ? root.volumePercent + "%" : "—"
                            color: root.volumeMuted ? LivePalette.color.error : LivePalette.color.onSurface
                            font.family: root.uiFontFamily
                            font.pixelSize: 12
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

        // ================= Expanded Content Viewport =================
        Item {
            id: dashboardViewport
            x: 20
            y: 48
            width: parent.width - 40
            height: Math.max(0, island.height - y - 16)
            clip: true
            visible: height > 0
            opacity: root.expanded ? 1 : 0
            enabled: root.expanded
            Behavior on opacity {
                NumberAnimation {
                    duration: root.expanded ? Theme.motion.standard : Theme.motion.fast
                    easing.type: Easing.OutCubic
                }
            }

            Dashboard {
                readonly property bool activeView: root.expandedView === "dashboard"
                x: activeView ? 0 : 28
                opacity: activeView ? 1 : 0
                scale: activeView ? 1 : 0.97
                visible: opacity > 0
                enabled: root.expanded && activeView
                width: parent.width
                height: root.dashboardHeight - 64
                transformOrigin: Item.Top
                Behavior on x { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast + 30; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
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
            }

            EarthquakePanel {
                readonly property bool activeView: root.expandedView === "earthquake"
                x: activeView ? 0 : -28
                opacity: activeView ? 1 : 0
                scale: activeView ? 1 : 0.97
                visible: opacity > 0
                enabled: root.expanded && activeView
                width: parent.width
                height: root.earthquakeHeight - 64
                transformOrigin: Item.Top
                Behavior on x { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast + 30; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
                history: root.earthquakeHistory
                loading: root.earthquakeLoading
                liveMode: root.earthquakeLive
                onRefreshRequested: root.earthquakeRefreshRequested()
                onCloseRequested: root.expanded = false
            }
        }
    }
}
