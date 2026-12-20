import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

// Authentic WinUI 3 Standard / Accent Button
Button {
    id: action
    property bool primary: false
    property string iconName: ""
    font.family: Theme.font.ui
    font.pixelSize: Theme.type.body
    font.weight: Font.Normal
    horizontalPadding: 14
    implicitHeight: 32

    contentItem: Row {
        spacing: 7
        anchors.centerIn: parent

        SymbolIcon {
            visible: action.iconName !== ""
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: 14
            implicitHeight: 14
            iconName: action.iconName
            tint: action.primary ? Theme.color.onPrimary : Theme.color.onSurface
        }

        Text {
            text: action.text
            font: action.font
            anchors.verticalCenter: parent.verticalCenter
            color: !action.enabled
                ? Theme.color.onSurfaceMuted
                : (action.primary ? Theme.color.onPrimary : Theme.color.onSurface)
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    background: Rectangle {
        radius: Theme.shape.controlRadius
        color: !action.enabled
            ? "#08ffffff"
            : action.primary
                ? (action.down ? Theme.color.primaryPressed : (action.hovered ? Theme.color.primaryHover : Theme.color.primary))
                : (action.down ? Theme.color.surfaceControlPressed : (action.hovered ? Theme.color.surfaceControlHover : Theme.color.surfaceControl))
        border.width: action.primary ? 0 : 1
        border.color: action.hovered ? Theme.color.outlineTop : Theme.color.outlineVariant
        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

        // WinUI 3 ControlStrokeColorSecondary top specular bevel
        Rectangle {
            visible: !action.primary && action.enabled
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 1; rightMargin: 1 }
            height: 1
            color: "#1cffffff"
        }
    }
}
