import QtQuick
import "Theme.js" as Theme

// WinUI 3 Subtle Icon Button (32x32, 4px radius)
Rectangle {
    id: hBtn
    property string iconName: ""
    property string label: ""
    signal clicked()

    implicitWidth: 32
    implicitHeight: 32
    radius: Theme.shape.controlRadius
    color: hMouse.pressed ? Theme.color.surfacePressed : (hMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

    SymbolIcon {
        anchors.centerIn: parent
        implicitWidth: 15
        implicitHeight: 15
        iconName: hBtn.iconName
        tint: Theme.color.onSurface
    }
    MouseArea {
        id: hMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        Accessible.name: hBtn.label
        onClicked: hBtn.clicked()
    }
}
