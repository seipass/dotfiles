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
    readonly property string iconName: {
        if (label === "Brightness") return "display-brightness-symbolic";
        if (muted || percent <= 0) return "audio-volume-muted-symbolic";
        if (percent < 35) return "audio-volume-low-symbolic";
        if (percent < 70) return "audio-volume-medium-symbolic";
        return "audio-volume-high-symbolic";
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
    implicitWidth: 224
    implicitHeight: 54
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    focusable: false
    mask: Region { width: 0; height: 0 }
    WlrLayershell.layer: WlrLayer.Overlay
    Timer { id: hideDelay; interval: 1400; onTriggered: root.showing = false }

    // Windows 11 22H2+ Compact Bottom-Center Hardware Flyout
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
            Behavior on y { NumberAnimation { duration: Theme.motion.standard; easing.type: Easing.OutExpo } }
        }
        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 12

            SymbolIcon {
                implicitWidth: 18
                implicitHeight: 18
                iconName: root.iconName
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
                font.weight: Font.Medium
                color: Theme.color.onSurface
            }
        }
    }
}
