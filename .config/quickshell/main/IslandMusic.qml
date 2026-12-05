import QtQuick
import QtQuick.Layouts
import Quickshell.Hyprland
import "Theme.js" as Theme

Item {
    id: root
    property var player

    FontLoader { id: uiFont; source: "fonts/GoogleSansFlex.ttf" }
    readonly property string uiFontFamily: uiFont.status === FontLoader.Ready ? uiFont.name : Theme.font.ui

    RowLayout {
        anchors.fill: parent
        spacing: 6

        // Compact Album Art / Music Badge
        Rectangle {
            Layout.preferredWidth: 20
            Layout.preferredHeight: 20
            radius: 6
            color: root.player && root.player.isPlaying
                ? LivePalette.color.primaryContainer
                : LivePalette.color.surfaceContainerHigh
            clip: true

            Image {
                anchors.fill: parent
                source: root.player && root.player.trackArtUrl ? root.player.trackArtUrl : ""
                fillMode: Image.PreserveAspectCrop
                visible: status === Image.Ready
            }

            SymbolIcon {
                anchors.centerIn: parent
                visible: !root.player || !root.player.trackArtUrl
                implicitWidth: 12
                implicitHeight: 12
                iconName: "audio-x-generic-symbolic"
                tint: LivePalette.color.primary
            }
        }

        // Track Title
        Text {
            Layout.fillWidth: true
            text: root.player
                ? (root.player.trackTitle || root.player.identity || "Playing")
                : (Hyprland.activeToplevel && Hyprland.activeToplevel.title ? Hyprland.activeToplevel.title : "Idle")
            textFormat: Text.PlainText
            color: root.player && root.player.isPlaying ? LivePalette.color.onSurface : LivePalette.color.onSurfaceVariant
            font.family: root.uiFontFamily
            font.pixelSize: 11
            font.weight: Font.Medium
            elide: Text.ElideRight
        }

        // Play/Pause Morphing Button
        Rectangle {
            id: playButton
            visible: !!root.player
            Layout.preferredWidth: 22
            Layout.preferredHeight: 22
            radius: playBtnMouse.pressed ? 6 : ((root.player && root.player.isPlaying) ? 7 : 11)
            color: root.player && root.player.isPlaying ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainerHigh
            opacity: root.player && root.player.canTogglePlaying ? 1 : 0.45
            scale: playBtnMouse.pressed ? 0.88 : (playBtnMouse.containsMouse ? 1.06 : 1.0)
            Behavior on radius { NumberAnimation { duration: 140; easing.type: Easing.OutBack; easing.overshoot: 0.7 } }
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
            Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack; easing.overshoot: 0.7 } }

            SymbolIcon {
                anchors.centerIn: parent
                implicitWidth: 12
                implicitHeight: 12
                iconName: root.player && root.player.isPlaying ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                tint: LivePalette.color.primary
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
