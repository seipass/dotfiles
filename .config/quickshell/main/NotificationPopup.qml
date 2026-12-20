import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

PanelWindow {
    id: root
    property var notifications
    property bool selectingScreen: false
    property bool suppressed: false
    readonly property var hyprMonitor: Hyprland.monitorFor(root.screen)
    readonly property bool fullscreenActive: !!(hyprMonitor && hyprMonitor.activeWorkspace && hyprMonitor.activeWorkspace.hasFullscreen)

    anchors { bottom: true; right: true }
    margins { bottom: Theme.shape.taskbarHeight + 12; right: 12 }
    implicitWidth: 364
    implicitHeight: Math.max(1, Math.min(600, (root.screen ? root.screen.height : 1080) - Theme.shape.taskbarHeight - 32))
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "win11-acrylic"
    mask: (root.fullscreenActive || root.suppressed) ? emptyRegion : contentRegion
    Region { id: emptyRegion; width: 0; height: 0 }
    Region { id: contentRegion; item: content }

    ListView {
        id: content
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Math.min(contentHeight, root.implicitHeight)
        implicitHeight: height
        verticalLayoutDirection: ListView.BottomToTop
        spacing: 10
        clip: true
        opacity: (root.selectingScreen || root.fullscreenActive || root.suppressed) ? 0 : 1
        enabled: !root.fullscreenActive && !root.suppressed

        add: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.enterCurve }
            NumberAnimation { property: "x"; from: 36; to: 0; duration: Theme.motion.flyoutEnter; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.enterCurve }
        }
        remove: Transition {
            NumberAnimation { property: "opacity"; to: 0; duration: Theme.motion.flyoutExit; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.exitCurve }
            NumberAnimation { property: "x"; to: 42; duration: Theme.motion.flyoutExit; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.exitCurve }
        }
        displaced: Transition {
            NumberAnimation { properties: "x,y"; duration: Theme.motion.standard; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.enterCurve }
        }

        model: root.notifications
        delegate: Rectangle {
            id: card
            required property var modelData
            required property int index
            property bool closing: false
            property bool expired: false
            function closeCard(isExpired) {
                if (closing) return;
                expired = isExpired;
                closing = true;
                closeDelay.start();
            }

            width: content.width
            height: closing ? 0 : Math.min(220, bodyColumn.implicitHeight + 28)
            opacity: closing ? 0 : 1
            clip: true
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline

            Behavior on height { NumberAnimation { duration: Theme.motion.exit; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: Theme.motion.exit; easing.type: Easing.OutCubic } }

            Timer {
                id: closeDelay
                interval: Theme.motion.exit + 20
                onTriggered: {
                    if (card.expired) card.modelData.expire();
                    else card.modelData.dismiss();
                }
            }
            Timer {
                running: card.modelData.expireTimeout !== 0
                interval: card.modelData.expireTimeout > 0 ? Math.max(1000, card.modelData.expireTimeout * 1000) : 6000
                onTriggered: card.closeCard(true)
            }

            ColumnLayout {
                id: bodyColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 14
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    FluentIcon {
                        implicitWidth: 14; implicitHeight: 14
                        name: "bell"
                        tint: Theme.color.primary
                    }
                    Text {
                        text: card.modelData.appName || "通知"
                        font.family: Theme.font.ui
                        color: Theme.color.onSurfaceVariant
                        font.pixelSize: 12
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 24
                        radius: Theme.shape.controlRadius
                        color: closeMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                        FluentIcon {
                            anchors.centerIn: parent
                            implicitWidth: 11; implicitHeight: 11
                            name: "close"
                            tint: Theme.color.onSurfaceVariant
                        }
                        MouseArea {
                            id: closeMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: card.closeCard(false)
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    text: card.modelData.summary
                    textFormat: Text.PlainText
                    font.family: Theme.font.ui
                    color: Theme.color.onSurface
                    font.weight: Font.DemiBold
                    font.pixelSize: 13
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: card.modelData.body
                    textFormat: Text.PlainText
                    font.family: Theme.font.ui
                    color: Theme.color.onSurfaceVariant
                    font.pixelSize: 12
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    visible: text.length > 0
                }

                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 8
                    visible: card.modelData.actions && card.modelData.actions.length > 0
                    Repeater {
                        model: card.modelData.actions
                        delegate: Rectangle {
                            id: actPill
                            required property var modelData
                            width: Math.max(88, actionText.implicitWidth + 24)
                            height: 30
                            radius: Theme.shape.controlRadius
                            color: actMouse.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                            border.width: 1
                            border.color: Theme.color.outlineVariant

                            Text {
                                id: actionText
                                anchors.centerIn: parent
                                text: actPill.modelData.text
                                font.family: Theme.font.ui
                                color: Theme.color.onSurface
                                font.pixelSize: 12
                            }
                            MouseArea {
                                id: actMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: actPill.modelData.invoke()
                            }
                        }
                    }
                }
            }
        }
    }
}
