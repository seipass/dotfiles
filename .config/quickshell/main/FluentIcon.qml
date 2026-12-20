import QtQuick
import QtQuick.Effects
import "Theme.js" as Theme

Item {
    id: root
    property string name: "info"
    property color tint: Theme.color.onSurface
    implicitWidth: 16
    implicitHeight: 16

    Image {
        anchors.fill: parent
        visible: root.name !== ""
        source: root.name ? Qt.resolvedUrl("icons/fluent/" + root.name + ".svg") : ""
        sourceSize.width: Math.max(24, Math.ceil(root.width * 2))
        sourceSize.height: Math.max(24, Math.ceil(root.height * 2))
        smooth: true
        mipmap: true
        layer.enabled: true
        layer.effect: MultiEffect {
            brightness: 1
            colorization: 1
            colorizationColor: root.tint
        }
    }
}
