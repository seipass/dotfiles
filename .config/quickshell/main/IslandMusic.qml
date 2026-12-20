import QtQuick
import QtQuick.Layouts
import Quickshell.Hyprland
import Quickshell.Widgets
import "Theme.js" as Theme

Item {
    id: root
    property var player

    Item { id: uiFont; visible: false; readonly property int status: 0; readonly property string name: "Noto Sans CJK JP" }
    readonly property string uiFontFamily: uiFont.status === FontLoader.Ready ? uiFont.name : Theme.font.ui
    readonly property bool playing: !!(root.player && root.player.isPlaying)

    implicitWidth: Math.min(194, rowLay.implicitWidth)
    implicitHeight: 26

    RowLayout {
        id: rowLay
        anchors.fill: parent
        spacing: 6

        // Compact GPU-Rounded Album Art / Music Badge
        ClippingRectangle {
            Layout.preferredWidth: 20
            Layout.preferredHeight: 20
            radius: 6
            color: root.playing ? LivePalette.color.primary : LivePalette.color.surfaceContainerHigh

            Image {
                anchors.fill: parent
                source: root.player && root.player.trackArtUrl ? root.player.trackArtUrl : ""
                fillMode: Image.PreserveAspectCrop
                visible: status === Image.Ready
            }

            SymbolIcon {
                anchors.centerIn: parent
                visible: !root.player || !root.player.trackArtUrl
                implicitWidth: 11
                implicitHeight: 11
                iconName: "audio-x-generic-symbolic"
                tint: root.playing ? LivePalette.color.onPrimary : LivePalette.color.primary
            }
        }

        // Animated 3-Bar Live Equalizer while playing
        Row {
            visible: root.playing
            Layout.alignment: Qt.AlignVCenter
            spacing: 2

            Repeater {
                model: [
                    { lo: 4, hi: 12, dur: 420 },
                    { lo: 5, hi: 14, dur: 340 },
                    { lo: 3, hi: 10, dur: 480 }
                ]
                delegate: Rectangle {
                    required property var modelData
                    width: 2
                    height: modelData.lo
                    radius: 1
                    anchors.verticalCenter: parent.verticalCenter
                    color: LivePalette.color.primary

                    SequentialAnimation on height {
                        running: root.playing && root.visible
                        loops: Animation.Infinite
                        NumberAnimation { to: modelData.hi; duration: modelData.dur; easing.type: Easing.InOutSine }
                        NumberAnimation { to: modelData.lo; duration: modelData.dur; easing.type: Easing.InOutSine }
                    }
                }
            }
        }

        // Track Title
        Text {
            Layout.fillWidth: true
            Layout.maximumWidth: 116
            text: root.player
                ? (root.player.trackTitle || root.player.identity || "Playing")
                : (Hyprland.activeToplevel && Hyprland.activeToplevel.title ? Hyprland.activeToplevel.title : "Idle")
            textFormat: Text.PlainText
            color: root.playing ? LivePalette.color.onSurface : LivePalette.color.onSurfaceVariant
            font.family: root.uiFontFamily
            font.pixelSize: 11
            font.weight: Font.Medium
            elide: Text.ElideRight
        }

        // Play/Pause Morphing Button
        Rectangle {
            id: playButton
            visible: !!root.player
            Layout.preferredWidth: 20
            Layout.preferredHeight: 20
            radius: 4
            color: root.playing ? LivePalette.color.primary : LivePalette.color.surfaceContainerHigh
            opacity: root.player && root.player.canTogglePlaying ? 1 : 0.45
            scale: playBtnMouse.pressed ? 0.88 : (playBtnMouse.containsMouse ? 1.06 : 1.0)
            Behavior on radius { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

            SymbolIcon {
                anchors.centerIn: parent
                implicitWidth: 11
                implicitHeight: 11
                iconName: root.playing ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                tint: root.playing ? LivePalette.color.onPrimary : LivePalette.color.primary
            }

            MouseArea {
                id: playBtnMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: !!root.player && root.player.canTogglePlaying
                cursorShape: Qt.PointingHandCursor
                onClicked: root.player.togglePlaying()
            }
        }
    }
}
