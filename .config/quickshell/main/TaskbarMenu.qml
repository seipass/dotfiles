import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

// Windows 11 WinUI 3 MenuFlyout
Menu {
    id: root
    property bool pinned: false
    property bool canPin: true
    property bool canClose: false
    property bool canLaunchNew: false
    signal toggleRequested()
    signal closeRequested()
    signal newWindowRequested()
    popupType: Popup.Window
    padding: 5
    implicitWidth: 236

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 130; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.enterCurve }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: 90; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.exitCurve }
    }

    background: Rectangle {
        radius: Theme.shape.flyoutRadius
        color: Theme.color.surfaceFlyout
        border.width: 1
        border.color: Theme.color.outline
    }

    MenuItem {
        id: newWindowItem
        visible: root.canLaunchNew
        enabled: root.canLaunchNew
        height: visible ? implicitHeight : 0
        implicitHeight: visible ? 34 : 0
        leftPadding: 10
        rightPadding: 10
        text: "新しいウィンドウを開く"
        contentItem: RowLayout {
            spacing: 10
            FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "window-new"; tint: Theme.color.onSurface }
            Text {
                Layout.fillWidth: true
                text: newWindowItem.text
                color: Theme.color.onSurface
                font.family: Theme.font.ui
                font.pixelSize: Theme.type.body
                verticalAlignment: Text.AlignVCenter
            }
        }
        background: Rectangle {
            radius: Theme.shape.controlRadius
            color: newWindowItem.highlighted ? Theme.color.surfaceHover : "transparent"
        }
        onTriggered: root.newWindowRequested()
    }

    MenuItem {
        id: pinItem
        text: !root.canPin ? "ピン留め不可 (.desktop 未検出)"
            : (root.pinned ? "タスクバーからピン留めを外す" : "タスクバーにピン留めする")
        enabled: root.canPin
        implicitHeight: 34
        leftPadding: 10
        rightPadding: 10
        contentItem: RowLayout {
            spacing: 10
            FluentIcon {
                implicitWidth: 16; implicitHeight: 16
                name: "pin"
                tint: pinItem.enabled ? Theme.color.onSurface : Theme.color.onSurfaceMuted
            }
            Text {
                Layout.fillWidth: true
                text: pinItem.text
                color: pinItem.enabled ? Theme.color.onSurface : Theme.color.onSurfaceMuted
                font.family: Theme.font.ui
                font.pixelSize: Theme.type.body
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }
        }
        background: Rectangle {
            radius: Theme.shape.controlRadius
            color: pinItem.highlighted ? Theme.color.surfaceHover : "transparent"
        }
        onTriggered: root.toggleRequested()
    }

    MenuItem {
        id: closeItem
        visible: root.canClose
        enabled: root.canClose
        height: visible ? implicitHeight : 0
        implicitHeight: visible ? 34 : 0
        leftPadding: 10
        rightPadding: 10
        text: "ウィンドウを閉じる"
        contentItem: RowLayout {
            spacing: 10
            FluentIcon { implicitWidth: 15; implicitHeight: 15; name: "close"; tint: Theme.color.onSurface }
            Text {
                Layout.fillWidth: true
                text: closeItem.text
                color: Theme.color.onSurface
                font.family: Theme.font.ui
                font.pixelSize: Theme.type.body
                verticalAlignment: Text.AlignVCenter
            }
        }
        background: Rectangle {
            radius: Theme.shape.controlRadius
            color: closeItem.highlighted ? Theme.color.surfaceHover : "transparent"
        }
        onTriggered: root.closeRequested()
    }
}
