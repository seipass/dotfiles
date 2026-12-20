import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

// Authentic WinUI 3 Settings Card with 40x20 Windows 11 ToggleSwitch
Rectangle {
    id: tgRow
    property string iconName: ""
    property string title: ""
    property string subtitle: ""
    property bool checked: false
    signal toggled()

    implicitHeight: subtitle ? 64 : 56
    radius: Theme.shape.controlRadius
    color: tgMouse.pressed ? Theme.color.surfaceControlPressed
        : (tgMouse.containsMouse ? Theme.color.surfaceCardHover : Theme.color.surfaceCard)
    border.width: 1
    border.color: Theme.color.outlineVariant
    opacity: enabled ? 1.0 : 0.45
    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        spacing: 14

        SymbolIcon {
            visible: tgRow.iconName !== ""
            implicitWidth: 18
            implicitHeight: 18
            iconName: tgRow.iconName
            tint: Theme.color.onSurface
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                Layout.fillWidth: true
                text: tgRow.title
                font.family: Theme.font.ui
                font.pixelSize: 14
                color: Theme.color.onSurface
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                visible: tgRow.subtitle !== ""
                text: tgRow.subtitle
                font.family: Theme.font.ui
                font.pixelSize: 12
                color: Theme.color.onSurfaceMuted
                elide: Text.ElideRight
            }
        }

        // "オン" / "オフ" label (authentic Japanese Windows 11 Settings)
        Text {
            text: tgRow.checked ? "オン" : "オフ"
            font.family: Theme.font.ui
            font.pixelSize: Theme.type.body
            color: Theme.color.onSurface
        }

        // Exact WinUI 3 ToggleSwitch (40x20 pill)
        Rectangle {
            Layout.preferredWidth: 40
            Layout.preferredHeight: 20
            radius: 10
            color: tgRow.checked
                ? (tgMouse.containsMouse ? Theme.color.primaryHover : Theme.color.primary)
                : (tgMouse.containsMouse ? "#12ffffff" : "transparent")
            border.width: tgRow.checked ? 0 : 1
            border.color: "#9e9e9e"
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

            Rectangle {
                readonly property real knobW: tgMouse.pressed ? 16 : (tgMouse.containsMouse ? 14 : 12)
                x: tgRow.checked ? parent.width - width - 4 : 4
                anchors.verticalCenter: parent.verticalCenter
                width: knobW
                height: tgMouse.containsMouse ? 14 : 12
                radius: height / 2
                color: tgRow.checked ? Theme.color.onPrimary : "#cccccc"
                Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.enterCurve } }
                Behavior on width { NumberAnimation { duration: Theme.motion.fast } }
                Behavior on height { NumberAnimation { duration: Theme.motion.fast } }
            }
        }
    }

    MouseArea {
        id: tgMouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: tgRow.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: tgRow.toggled()
    }
}
