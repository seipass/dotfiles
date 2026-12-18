import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

Rectangle {
    id: cTile
    property string iconName: ""
    property string title: ""
    property string badge: ""
    property bool active: false
    signal clicked()

    implicitHeight: 48
    radius: cMouse.pressed ? 12 : (active ? 24 : (cMouse.containsMouse ? 22 : 18))
    color: active ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
    scale: cMouse.pressed ? 0.935 : (cMouse.containsMouse ? 1.022 : 1.0)

    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

    Rectangle {
        anchors.fill: parent
        radius: parent.radius
        color: LivePalette.color.onSurface
        opacity: cMouse.pressed ? 0.14 : cMouse.containsMouse ? 0.08 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 13
        anchors.rightMargin: 11
        spacing: 9

        SymbolIcon {
            implicitWidth: 17
            implicitHeight: 17
            iconName: cTile.iconName
            scale: cMouse.pressed ? 0.88 : (cMouse.containsMouse ? 1.13 : 1.0)
            tint: (cTile.active || cMouse.containsMouse) ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
        }

        Text {
            Layout.fillWidth: true
            text: cTile.title
            font.pixelSize: 13
            font.weight: cTile.active ? Font.DemiBold : Font.Medium
            color: LivePalette.color.onSurface
            elide: Text.ElideRight
        }

        Rectangle {
            visible: scale > 0.05
            scale: cTile.badge !== "" ? 1.0 : 0.0
            radius: 10
            color: cTile.active
                ? LivePalette.color.primary
                : LivePalette.color.surfaceContainerHigh
            implicitWidth: cTile.badge !== "" ? (cBadgeText.implicitWidth + 11) : 0
            implicitHeight: 20
            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

            Text {
                id: cBadgeText
                anchors.centerIn: parent
                text: cTile.badge
                font.family: Theme.font.mono
                font.pixelSize: 10
                font.weight: Font.DemiBold
                color: cTile.active ? LivePalette.color.onPrimary : LivePalette.color.onSurfaceVariant
            }
        }
    }

    MouseArea {
        id: cMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: cTile.clicked()
    }
}
