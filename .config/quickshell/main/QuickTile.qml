import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

// WinUI 3 Fluent QuickTile (zero Material Expressive morphing/bounce)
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

    readonly property bool anyHovered: qMouse.containsMouse || (splitAction && chevMouse.containsMouse)

    implicitHeight: 56
    radius: Theme.shape.controlRadius
    color: active
        ? (anyHovered ? Theme.color.primaryHover : Theme.color.primary)
        : (anyHovered ? Theme.color.surfaceCardHover : Theme.color.surfaceCard)
    border.width: 1
    border.color: active ? "transparent" : Theme.color.outlineVariant
    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: qTile.splitAction && qTile.hasChevron ? 4 : 12
        spacing: 10

        SymbolIcon {
            implicitWidth: 18
            implicitHeight: 18
            iconName: qTile.iconName
            tint: qTile.active ? Theme.color.onPrimary : Theme.color.onSurface
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1

            Text {
                Layout.fillWidth: true
                text: qTile.title
                font.family: Theme.font.ui
                font.pixelSize: 13
                font.weight: Font.Medium
                color: qTile.active ? Theme.color.onPrimary : Theme.color.onSurface
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: qTile.subtitle
                font.family: Theme.font.ui
                font.pixelSize: 11
                color: qTile.active ? Qt.alpha(Theme.color.onPrimary, 0.78) : Theme.color.onSurfaceMuted
                elide: Text.ElideRight
            }
        }

        Rectangle {
            visible: qTile.splitAction && qTile.hasChevron
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            Layout.topMargin: 8
            Layout.bottomMargin: 8
            color: qTile.active ? "#26000000" : Theme.color.outlineVariant
        }

        Rectangle {
            id: chevZone
            visible: qTile.hasChevron
            Layout.preferredWidth: qTile.splitAction ? 28 : 14
            Layout.preferredHeight: qTile.splitAction ? 40 : 20
            radius: Theme.shape.controlRadius
            color: qTile.splitAction && chevMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

            FluentIcon {
                anchors.centerIn: parent
                implicitWidth: 12; implicitHeight: 12
                name: qTile.chevronExpanded ? "chevron-down" : "chevron-right"
                tint: qTile.active ? Theme.color.onPrimary : Theme.color.onSurfaceVariant
            }
        }
    }

    MouseArea {
        id: qMouse
        anchors.fill: parent
        anchors.rightMargin: qTile.splitAction && qTile.hasChevron ? 34 : 0
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: qTile.clicked()
    }
    MouseArea {
        id: chevMouse
        visible: qTile.splitAction && qTile.hasChevron
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: 34
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: qTile.secondaryClicked()
    }
}
