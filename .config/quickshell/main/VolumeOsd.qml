import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

PanelWindow {
    id: root
    required property int percent
    required property bool muted
    required property bool available
    property string label: "Volume"
    property bool ready: false
    property bool showing: false
    readonly property var monitor: Hyprland.monitorFor(screen)
    readonly property string fluentIconName: {
        if (label === "Brightness") return "brightness";
        if (muted || percent <= 0) return "volume-mute";
        if (percent < 34) return "volume-1";
        if (percent < 67) return "volume-2";
        return "volume-3";
    }
    function flash() {
        if (!ready || !available || !monitor?.focused || monitor?.activeWorkspace?.hasFullscreen) return;
        showing = true;
        hideDelay.restart();
    }
    Component.onCompleted: ready = true
    onPercentChanged: flash()
    onMutedChanged: flash()

    visible: showing || chip.opacity > 0.01
    anchors.bottom: true
    margins.bottom: Theme.shape.taskbarHeight + 14
    implicitWidth: 212
    implicitHeight: 54
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    focusable: false
    mask: Region { width: 0; height: 0 }
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "win11-acrylic"
    Timer { id: hideDelay; interval: 1400; onTriggered: root.showing = false }

    // Authentic Windows 11 22H2+ Compact Hardware Indicator Flyout
    Rectangle {
        id: chip
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 48
        radius: Theme.shape.flyoutRadius
        color: Theme.color.surfaceContainer
        border.width: 1
        border.color: Theme.color.outline
        opacity: root.showing ? 1.0 : 0.0

        transform: Translate {
            y: root.showing ? 0 : 10
            Behavior on y {
                NumberAnimation {
                    duration: root.showing ? Theme.motion.standard : Theme.motion.flyoutExit
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.showing ? Theme.motion.enterCurve : Theme.motion.exitCurve
                }
            }
        }
        Behavior on opacity {
            NumberAnimation {
                duration: root.showing ? 120 : 95
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.showing ? Theme.motion.enterCurve : Theme.motion.exitCurve
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 12

            FluentIcon {
                implicitWidth: 18
                implicitHeight: 18
                name: root.fluentIconName
                tint: root.muted ? Theme.color.onSurfaceMuted : Theme.color.onSurface
            }

            Rectangle {
                Layout.fillWidth: true
                height: 4
                radius: 2
                color: "#4a4a4a"

                Rectangle {
                    width: root.muted ? 0 : parent.width * Math.max(0, Math.min(100, root.percent)) / 100
                    height: parent.height
                    radius: 2
                    color: Theme.color.primary
                    Behavior on width { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
                }
            }

            Text {
                Layout.preferredWidth: 26
                horizontalAlignment: Text.AlignRight
                text: root.muted ? "0" : String(root.percent)
                font.family: Theme.font.ui
                font.pixelSize: 12
                color: Theme.color.onSurface
            }
        }
    }
}
