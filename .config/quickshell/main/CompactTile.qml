import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

// WinUI 3 Fluent CompactTile
Rectangle {
    id: cTile
    property string iconName: ""
    property string title: ""
    property string badge: ""
    property bool active: false
    signal clicked()

    implicitHeight: 40
    radius: Theme.shape.controlRadius
    color: active
        ? "#1e60cdff"
        : (cMouse.containsMouse ? Theme.color.surfaceCardHover : Theme.color.surfaceCard)
    border.width: 1
    border.color: active ? "#4460cdff" : Theme.color.outlineVariant
    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 10
        spacing: 8

        SymbolIcon {
            implicitWidth: 16
            implicitHeight: 16
            iconName: cTile.iconName
            tint: cTile.active ? Theme.color.primary : Theme.color.onSurface
        }

        Text {
            Layout.fillWidth: true
            text: cTile.title
            font.family: Theme.font.ui
            font.pixelSize: 12
            font.weight: cTile.active ? Font.DemiBold : Font.Normal
            color: Theme.color.onSurface
            elide: Text.ElideRight
        }

        Rectangle {
            visible: cTile.badge !== ""
            radius: Theme.shape.controlRadius
            color: cTile.active ? Theme.color.primary : Theme.color.surfaceControl
            implicitWidth: cTile.badge !== "" ? (cBadgeText.implicitWidth + 10) : 0
            implicitHeight: 18

            Text {
                id: cBadgeText
                anchors.centerIn: parent
                text: cTile.badge
                font.family: Theme.font.mono
                font.pixelSize: 10
                font.weight: Font.Medium
                color: cTile.active ? Theme.color.onPrimary : Theme.color.onSurfaceVariant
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
