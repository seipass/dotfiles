import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

Rectangle {
    id: qTile
    property string iconName: ""
    property string title: ""
    property string subtitle: ""
    property bool active: false
    property bool hasChevron: true
    property bool splitAction: false
    property string chevronGlyph: "›"
    property bool chevronExpanded: false
    signal clicked()
    signal secondaryClicked()

    readonly property bool anyPressed: qMouse.pressed || (splitAction && chevMouse.pressed)
    readonly property bool anyHovered: qMouse.containsMouse || (splitAction && chevMouse.containsMouse)

    onActiveChanged: activePopAnim.restart()

    SequentialAnimation {
        id: activePopAnim
        NumberAnimation { target: iconGlyph; property: "scale"; to: 1.20; duration: 110; easing.type: Easing.OutCubic }
        NumberAnimation { target: iconGlyph; property: "scale"; to: 1.0; duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast }
    }

    implicitHeight: 68
    radius: anyPressed ? 13 : (active ? height / 2 : (anyHovered ? 22 : 18))
    color: active ? LivePalette.color.primary : LivePalette.color.surfaceContainer
    scale: anyPressed ? 0.945 : (anyHovered ? 1.015 : 1.0)

    Behavior on radius {
        NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard }
    }
    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
    Behavior on scale {
        NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast }
    }

    // M3 State Layer (main body)
    Rectangle {
        anchors.fill: parent
        radius: parent.radius
        color: qTile.active ? LivePalette.color.onPrimary : LivePalette.color.onSurface
        opacity: qMouse.pressed ? 0.16 : (qMouse.containsMouse ? 0.08 : 0)
        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: qTile.splitAction && qTile.hasChevron ? 6 : 12
        spacing: 9

        Rectangle {
            Layout.preferredWidth: 38
            Layout.preferredHeight: 38
            radius: qMouse.pressed ? 10 : (qTile.active ? 19 : (qMouse.containsMouse ? 16 : 13))
            scale: qMouse.pressed ? 0.90 : (qMouse.containsMouse ? 1.06 : 1.0)
            color: qTile.active
                ? Qt.alpha(LivePalette.color.onPrimary, 0.18)
                : LivePalette.color.surfaceContainerHigh
            Behavior on radius { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

            SymbolIcon {
                id: iconGlyph
                anchors.centerIn: parent
                implicitWidth: 17
                implicitHeight: 17
                iconName: qTile.iconName
                tint: qTile.active ? LivePalette.color.onPrimary : LivePalette.color.onSurface
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1

            Text {
                Layout.fillWidth: true
                text: qTile.title
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: qTile.active ? LivePalette.color.onPrimary : LivePalette.color.onSurface
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                text: qTile.subtitle
                font.pixelSize: 11
                color: qTile.active
                    ? Qt.alpha(LivePalette.color.onPrimary, 0.80)
                    : LivePalette.color.onSurfaceVariant
                elide: Text.ElideRight
            }
        }

        // Split hairline divider when splitAction is enabled
        Rectangle {
            visible: qTile.splitAction && qTile.hasChevron
            Layout.preferredWidth: 1
            Layout.preferredHeight: qTile.anyHovered ? 28 : 22
            color: qTile.active
                ? Qt.alpha(LivePalette.color.onPrimary, 0.24)
                : Qt.alpha(LivePalette.color.outlineVariant, 0.55)
            Behavior on Layout.preferredHeight { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }
        }

        // Trailing chevron (interactive zone when splitAction is enabled)
        Rectangle {
            id: chevZone
            visible: qTile.hasChevron
            Layout.preferredWidth: qTile.splitAction ? 28 : 12
            Layout.preferredHeight: qTile.splitAction ? 44 : 24
            radius: chevMouse.pressed ? 9 : (qTile.splitAction ? 14 : 0)
            scale: chevMouse.pressed ? 0.88 : (chevMouse.containsMouse ? 1.08 : 1.0)
            color: qTile.splitAction
                ? Qt.alpha(
                    qTile.active ? LivePalette.color.onPrimary : LivePalette.color.onSurface,
                    chevMouse.pressed ? 0.20 : (chevMouse.containsMouse ? 0.12 : 0)
                )
                : "transparent"
            Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

            Text {
                anchors.centerIn: parent
                text: qTile.chevronGlyph
                font.pixelSize: 16
                font.weight: Font.Medium
                rotation: qTile.chevronExpanded ? 90 : 0
                transform: Translate {
                    x: (!qTile.chevronExpanded && (chevMouse.containsMouse || (!qTile.splitAction && qMouse.containsMouse))) ? 2 : 0
                    Behavior on x { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                }
                Behavior on rotation { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                color: qTile.active
                    ? Qt.alpha(LivePalette.color.onPrimary, qTile.anyHovered ? 0.98 : 0.72)
                    : Qt.alpha(LivePalette.color.onSurfaceVariant, qTile.anyHovered ? 0.95 : 0.55)
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
            }
        }
    }

    MouseArea {
        id: qMouse
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: qTile.splitAction && qTile.hasChevron ? chevHit.left : parent.right
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton && qTile.splitAction) qTile.secondaryClicked();
            else qTile.clicked();
        }
    }

    Item {
        id: chevHit
        visible: qTile.splitAction && qTile.hasChevron
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 36

        MouseArea {
            id: chevMouse
            anchors.fill: parent
            enabled: qTile.splitAction && qTile.hasChevron
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: qTile.secondaryClicked()
        }
    }
}
