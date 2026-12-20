import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

// WinUI 3 Fluent ToolCard (no M3 pill morph or bounce)
Rectangle {
    id: tCard
    property string iconName: ""
    property string title: ""
    property string subtitle: ""
    property string badge: ""
    property bool active: false
    property bool busy: false
    signal clicked()

    implicitHeight: subtitle ? 58 : 46
    radius: Theme.shape.controlRadius
    color: active
        ? (tMouse.containsMouse ? Theme.color.primaryHover : Theme.color.primary)
        : (tMouse.containsMouse ? Theme.color.surfaceCardHover : Theme.color.surfaceCard)
    border.width: 1
    border.color: active ? "transparent" : Theme.color.outlineVariant
    opacity: enabled ? 1.0 : 0.45
    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        spacing: 12

        SymbolIcon {
            visible: tCard.iconName !== ""
            implicitWidth: 17
            implicitHeight: 17
            iconName: tCard.iconName
            tint: tCard.active ? Theme.color.onPrimary : Theme.color.onSurface
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1

            Text {
                Layout.fillWidth: true
                text: tCard.title
                font.family: Theme.font.ui
                font.pixelSize: 13
                font.weight: tCard.active ? Font.DemiBold : Font.Normal
                color: tCard.active ? Theme.color.onPrimary : Theme.color.onSurface
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                visible: tCard.subtitle !== ""
                text: tCard.subtitle
                font.family: Theme.font.ui
                font.pixelSize: 11
                color: tCard.active ? Qt.alpha(Theme.color.onPrimary, 0.78) : Theme.color.onSurfaceMuted
                elide: Text.ElideRight
            }
        }

        Rectangle {
            visible: tCard.badge !== ""
            radius: Theme.shape.controlRadius
            color: tCard.active ? Qt.alpha(Theme.color.onPrimary, 0.16) : Theme.color.surfaceControl
            border.width: tCard.active ? 0 : 1
            border.color: Theme.color.outlineVariant
            implicitWidth: badgeText.implicitWidth + 14
            implicitHeight: 22

            Text {
                id: badgeText
                anchors.centerIn: parent
                text: tCard.badge
                font.family: Theme.font.ui
                font.pixelSize: 11
                font.weight: Font.Medium
                color: tCard.active ? Theme.color.onPrimary : Theme.color.onSurface
            }
        }
    }

    MouseArea {
        id: tMouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: tCard.enabled && !tCard.busy
        cursorShape: Qt.PointingHandCursor
        onClicked: tCard.clicked()
    }
}
