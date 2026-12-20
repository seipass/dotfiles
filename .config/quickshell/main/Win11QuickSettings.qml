import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

PanelWindow {
    id: root

    property var shellState
    property int volumePercent: 0
    property bool volumeMuted: false
    property bool volumeAvailable: false
    property string networkLabel: "OFF"

    property bool opened: false
    property bool closing: false
    property int cpuPercent: 0
    property int ramPercent: 0
    property real lastIdle: 0
    property real lastTotal: 0

    readonly property var player: Mpris.players.values.find(p => p.isPlaying)
        || Mpris.players.values[0] || null

    function toggle() {
        if (opened) closeFlyout();
        else openFlyout();
    }
    function openFlyout() {
        closeTimer.stop();
        closing = false;
        opened = true;
        metricsProc.running = true;
    }
    function closeFlyout() {
        if (!opened) return;
        opened = false;
        closing = true;
        closeTimer.restart();
    }

    function setVolumePercent(pct) {
        const clamped = Math.max(0, Math.min(100, Math.round(pct)));
        Quickshell.execDetached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", (clamped / 100).toFixed(2)]);
    }
    function toggleVolumeMute() {
        Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]);
    }

    visible: opened || closing
    anchors { left: true; right: true; top: true; bottom: true }
    color: "transparent"
    focusable: opened
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    mask: opened ? null : emptyRegion
    Region { id: emptyRegion; width: 0; height: 0 }

    Timer { id: closeTimer; interval: Theme.motion.exit + 20; onTriggered: root.closing = false }

    Process {
        id: metricsProc
        command: ["sh", "-c", "awk '/^cpu / {idle=$5+$6; total=0; for(i=2;i<=NF;i++) total+=$i; print idle,total}' /proc/stat; awk '/MemTotal:/ {t=$2} /MemAvailable:/ {a=$2} END {if(t) printf \"%.0f\\n\",100*(t-a)/t}' /proc/meminfo"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.trim().split("\n");
                if (lines.length >= 1) {
                    const cpu = lines[0].split(/\s+/).map(Number);
                    if (root.lastTotal > 0 && cpu[1] > root.lastTotal) {
                        root.cpuPercent = Math.round(100 * (1 - (cpu[0] - root.lastIdle) / (cpu[1] - root.lastTotal)));
                    }
                    root.lastIdle = cpu[0] || 0;
                    root.lastTotal = cpu[1] || 0;
                }
                if (lines.length >= 2) root.ramPercent = parseInt(lines[1], 10) || 0;
            }
        }
    }

    Timer {
        interval: 2500
        repeat: true
        running: root.opened
        onTriggered: metricsProc.running = true
    }

    // Outside click to dismiss
    MouseArea {
        anchors.fill: parent
        enabled: root.opened
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: root.closeFlyout()
    }

    // Floating Stack anchored Bottom-Right above Taskbar
    ColumnLayout {
        id: flyoutStack
        anchors {
            right: parent.right
            bottom: parent.bottom
            rightMargin: 12
            bottomMargin: Theme.shape.taskbarHeight + 12
        }
        width: 360
        spacing: 10

        opacity: root.opened ? 1.0 : 0.0
        transform: Translate {
            y: root.opened ? 0 : 20
            Behavior on y {
                NumberAnimation {
                    duration: root.opened ? Theme.motion.emphasized : Theme.motion.exit
                    easing.type: Easing.OutExpo
                }
            }
        }
        Behavior on opacity {
            NumberAnimation {
                duration: root.opened ? Theme.motion.standard : Theme.motion.exit
                easing.type: Easing.OutCubic
            }
        }

        // Optional Windows 11 Media Controls Card (Docked above Quick Settings)
        Rectangle {
            visible: !!root.player && !!(root.player.trackTitle || root.player.identity)
            Layout.fillWidth: true
            implicitHeight: 96
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline

            MouseArea { anchors.fill: parent }

            RowLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12

                // Album Art
                Rectangle {
                    Layout.preferredWidth: 56
                    Layout.preferredHeight: 56
                    radius: Theme.shape.cardRadius
                    color: Theme.color.surfaceContainerHigh
                    clip: true

                    Image {
                        anchors.fill: parent
                        source: root.player && root.player.trackArtUrl ? root.player.trackArtUrl : ""
                        fillMode: Image.PreserveAspectCrop
                        visible: status === Image.Ready
                    }
                    SymbolIcon {
                        anchors.centerIn: parent
                        visible: !(root.player && root.player.trackArtUrl)
                        implicitWidth: 22; implicitHeight: 22
                        iconName: "audio-x-generic-symbolic"
                        tint: Theme.color.onSurfaceVariant
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        Layout.fillWidth: true
                        text: root.player ? (root.player.trackTitle || root.player.identity || "メディア") : ""
                        font.family: Theme.font.ui
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: Theme.color.onSurface
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.player ? (root.player.trackArtist || root.player.identity || "") : ""
                        font.family: Theme.font.ui
                        font.pixelSize: 11
                        color: Theme.color.onSurfaceVariant
                        elide: Text.ElideRight
                    }
                }

                Row {
                    spacing: 4
                    Repeater {
                        model: [
                            { icon: "media-skip-backward-symbolic", act: "prev" },
                            { icon: root.player && root.player.isPlaying ? "media-playback-pause-symbolic" : "media-playback-start-symbolic", act: "play" },
                            { icon: "media-skip-forward-symbolic", act: "next" }
                        ]
                        delegate: Rectangle {
                            id: mBtn
                            required property var modelData
                            width: 30; height: 30
                            radius: Theme.shape.controlRadius
                            color: mMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                            SymbolIcon {
                                anchors.centerIn: parent
                                implicitWidth: 14; implicitHeight: 14
                                iconName: mBtn.modelData.icon
                                tint: Theme.color.onSurface
                            }
                            MouseArea {
                                id: mMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!root.player) return;
                                    if (mBtn.modelData.act === "prev") root.player.previous();
                                    else if (mBtn.modelData.act === "play") root.player.togglePlaying();
                                    else if (mBtn.modelData.act === "next") root.player.next();
                                }
                            }
                        }
                    }
                }
            }
        }

        // Main Windows 11 Quick Settings Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: qsMainCol.implicitHeight
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline
            clip: true

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: qsMainCol
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 0

                // Quick Toggle Grid (3 columns x 2 rows) + Volume Slider
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.margins: 18
                    spacing: 18

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: 10
                        rowSpacing: 14

                        Repeater {
                            model: [
                                {
                                    id: "network",
                                    label: root.networkLabel === "WIFI" ? "Wi-Fi" : (root.networkLabel === "ETH" ? "イーサネット" : "ネットワーク"),
                                    icon: root.networkLabel === "WIFI" ? "network-wireless-signal-excellent-symbolic"
                                        : (root.networkLabel === "ETH" ? "network-wired-symbolic" : "network-wireless-offline-symbolic"),
                                    active: root.networkLabel !== "OFF"
                                },
                                {
                                    id: "nightlight",
                                    label: "夜間モード",
                                    icon: "night-light-symbolic",
                                    active: !!(root.shellState && root.shellState.nightLightActive)
                                },
                                {
                                    id: "dnd",
                                    label: "応答不可",
                                    icon: "notifications-disabled-symbolic",
                                    active: !!(root.shellState && root.shellState.doNotDisturb)
                                },
                                {
                                    id: "caffeine",
                                    label: "スリープ防止",
                                    icon: "preferences-desktop-screensaver-symbolic",
                                    active: !!(root.shellState && root.shellState.caffeineActive)
                                },
                                {
                                    id: "mic",
                                    label: (root.shellState && root.shellState.micMuted) ? "マイクオフ" : "マイク",
                                    icon: (root.shellState && root.shellState.micMuted) ? "microphone-sensitivity-muted-symbolic" : "audio-input-microphone-symbolic",
                                    active: !(root.shellState && root.shellState.micMuted)
                                },
                                {
                                    id: "capture",
                                    label: "切り取り領域",
                                    icon: "applets-screenshooter-symbolic",
                                    active: false
                                }
                            ]

                            delegate: ColumnLayout {
                                id: tileCol
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 6

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 48
                                    radius: Theme.shape.controlRadius
                                    color: tileCol.modelData.active
                                        ? (tileMouse.containsMouse ? Theme.color.primaryHover : Theme.color.primary)
                                        : (tileMouse.containsMouse ? "#3c3c3c" : "#303030")
                                    border.width: 1
                                    border.color: tileCol.modelData.active ? "transparent" : Theme.color.outlineVariant
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                    SymbolIcon {
                                        anchors.centerIn: parent
                                        implicitWidth: 18; implicitHeight: 18
                                        iconName: tileCol.modelData.icon
                                        tint: tileCol.modelData.active ? Theme.color.onPrimary : Theme.color.onSurface
                                    }

                                    MouseArea {
                                        id: tileMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const id = tileCol.modelData.id;
                                            if (id === "network") {
                                                root.closeFlyout();
                                                if (root.shellState) root.shellState.openSettings(root.screen);
                                            } else if (id === "nightlight" && root.shellState) {
                                                root.shellState.toggleNightLight();
                                            } else if (id === "dnd" && root.shellState) {
                                                root.shellState.doNotDisturb = !root.shellState.doNotDisturb;
                                            } else if (id === "caffeine" && root.shellState) {
                                                root.shellState.toggleCaffeine();
                                            } else if (id === "mic" && root.shellState) {
                                                root.shellState.toggleMicMute();
                                            } else if (id === "capture" && root.shellState) {
                                                root.closeFlyout();
                                                root.shellState.openCapture("region");
                                            }
                                        }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: tileCol.modelData.label
                                    font.family: Theme.font.ui
                                    font.pixelSize: 11
                                    color: Theme.color.onSurface
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }

                    // Windows 11 Volume Slider Row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 32; height: 32
                            radius: Theme.shape.controlRadius
                            color: muteBtnMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                            SymbolIcon {
                                anchors.centerIn: parent
                                implicitWidth: 17; implicitHeight: 17
                                iconName: root.volumeMuted || root.volumePercent <= 0
                                    ? "audio-volume-muted-symbolic"
                                    : root.volumePercent < 35
                                        ? "audio-volume-low-symbolic"
                                        : root.volumePercent < 70
                                            ? "audio-volume-medium-symbolic"
                                            : "audio-volume-high-symbolic"
                                tint: Theme.color.onSurface
                            }
                            MouseArea {
                                id: muteBtnMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleVolumeMute()
                            }
                        }

                        // Custom WinUI 3 Fluent Slider
                        Item {
                            id: volTrackArea
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28

                            readonly property real fraction: root.volumeMuted ? 0 : Math.max(0, Math.min(1, root.volumePercent / 100))

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
                                height: 4
                                radius: 2
                                color: "#4d4d4d"

                                Rectangle {
                                    width: parent.width * volTrackArea.fraction
                                    height: parent.height
                                    radius: 2
                                    color: Theme.color.primary
                                }
                            }

                            // WinUI 3 Thumb (Outer dark ring + Inner accent dot that scales on hover)
                            Rectangle {
                                x: Math.max(0, Math.min(parent.width - width, volTrackArea.fraction * parent.width - width / 2))
                                anchors.verticalCenter: parent.verticalCenter
                                width: 18; height: 18; radius: 9
                                color: "#454545"
                                border.width: 1
                                border.color: "#22ffffff"

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: volSliderMouse.pressed ? 8 : (volSliderMouse.containsMouse ? 12 : 10)
                                    height: width
                                    radius: width / 2
                                    color: Theme.color.primary
                                    Behavior on width { NumberAnimation { duration: Theme.motion.fast } }
                                }
                            }

                            MouseArea {
                                id: volSliderMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                function updateFromX(mx) {
                                    root.setVolumePercent((mx / Math.max(1, width)) * 100);
                                }
                                onPressed: mouse => updateFromX(mouse.x)
                                onPositionChanged: mouse => { if (pressed) updateFromX(mouse.x); }
                            }
                        }

                        Text {
                            Layout.preferredWidth: 32
                            horizontalAlignment: Text.AlignRight
                            text: root.volumeMuted ? "0%" : (root.volumePercent + "%")
                            font.family: Theme.font.ui
                            font.pixelSize: 12
                            color: Theme.color.onSurfaceVariant
                        }
                    }
                }

                // Footer Bar (System Stats + Settings Gear)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
                    color: Theme.color.surfaceFooter

                    Rectangle {
                        anchors { left: parent.left; right: parent.right; top: parent.top }
                        height: 1
                        color: Theme.color.outlineVariant
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 12
                        spacing: 12

                        Row {
                            spacing: 10
                            Text {
                                text: "CPU " + root.cpuPercent + "%"
                                font.family: Theme.font.ui
                                font.pixelSize: 11
                                color: Theme.color.onSurfaceVariant
                            }
                            Text {
                                text: "RAM " + root.ramPercent + "%"
                                font.family: Theme.font.ui
                                font.pixelSize: 11
                                color: Theme.color.onSurfaceVariant
                            }
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            width: 32; height: 32
                            radius: Theme.shape.controlRadius
                            color: qsSettingsMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                            SymbolIcon {
                                anchors.centerIn: parent
                                implicitWidth: 15; implicitHeight: 15
                                iconName: "emblem-system-symbolic"
                                tint: Theme.color.onSurface
                            }
                            MouseArea {
                                id: qsSettingsMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.closeFlyout();
                                    if (root.shellState) root.shellState.openSettings(root.screen);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
