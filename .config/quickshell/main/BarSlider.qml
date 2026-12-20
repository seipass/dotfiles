import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

// Authentic WinUI 3 Fluent Slider
Slider {
    id: control
    property bool wavy: false
    property bool waveAnimated: false
    property real waveAmplitude: 2.0
    property real waveLength: 24.0
    property real wavePhase: 0.0

    implicitHeight: 28
    leftPadding: 2
    rightPadding: 2

    background: Rectangle {
        x: control.leftPadding
        y: control.topPadding + control.availableHeight / 2 - height / 2
        width: control.availableWidth
        height: 4
        radius: 2
        color: "#525252"

        Rectangle {
            width: control.visualPosition * parent.width
            height: parent.height
            radius: 2
            color: control.enabled ? Theme.color.primary : Theme.color.outlineVariant
        }
    }

    handle: Rectangle {
        x: control.leftPadding + control.visualPosition * (control.availableWidth - width)
        y: control.topPadding + control.availableHeight / 2 - height / 2
        width: 20
        height: 20
        radius: 10
        color: "#454545"
        border.width: 1
        border.color: "#2cffffff"

        Rectangle {
            anchors.centerIn: parent
            width: control.pressed ? 8 : (control.hovered ? 14 : 11)
            height: width
            radius: width / 2
            color: control.enabled ? Theme.color.primary : Theme.color.onSurfaceMuted
            Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.enterCurve } }
        }
    }
}
