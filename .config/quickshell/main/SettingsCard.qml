import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

// Authentic WinUI 3 SettingsCard (Windows 11 Settings style)
Rectangle {
    id: card

    property string iconName: ""
    property string title: ""
    property string subtitle: ""
    property string badge: ""
    property string valueText: ""
    property bool active: false
    property bool busy: false
    property bool interactive: true
    property bool showChevron: false
    property string position: "single" // "single" | "top" | "middle" | "bottom"
    property string fontFamily: Theme.font.ui
    signal clicked()

    implicitHeight: Math.max(60, rowLay.implicitHeight + 24)
    radius: Theme.shape.cardRadius
    color: active
        ? "#1e60cdff"
        : (cardMouse.pressed && interactive ? Theme.color.surfaceControlPressed
            : (cardMouse.containsMouse && interactive ? Theme.color.surfaceCardHover : Theme.color.surfaceCard))
    border.width: 1
    border.color: active ? "#4a60cdff" : Theme.color.outlineVariant
    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

    // WinUI 3 subtle top bevel highlight
    Rectangle {
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 2; rightMargin: 2 }
        height: 1
        color: card.active ? "#2460cdff" : "#0effffff"
    }

    RowLayout {
        id: rowLay
        anchors {
            left: parent.left; right: parent.right
            verticalCenter: parent.verticalCenter
            leftMargin: 16; rightMargin: 16
        }
        spacing: 14

        SymbolIcon {
            visible: card.iconName !== ""
            implicitWidth: 19
            implicitHeight: 19
            iconName: card.iconName
            tint: card.active ? Theme.color.primary : Theme.color.onSurface
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                Layout.fillWidth: true
                text: card.title
                textFormat: Text.PlainText
                font.family: card.fontFamily
                font.pixelSize: 14
                font.weight: Font.Normal
                color: Theme.color.onSurface
                elide: Text.ElideRight
            }

            Text {
                Layout.fillWidth: true
                visible: card.subtitle !== ""
                text: card.subtitle
                textFormat: Text.PlainText
                font.family: card.fontFamily
                font.pixelSize: 12
                color: Theme.color.onSurfaceMuted
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }

        Text {
            visible: card.valueText !== ""
            text: card.valueText
            textFormat: Text.PlainText
            font.family: card.fontFamily
            font.pixelSize: 12
            color: Theme.color.onSurfaceVariant
        }

        Rectangle {
            visible: card.badge !== ""
            implicitWidth: badgeTxt.implicitWidth + 16
            implicitHeight: 24
            radius: Theme.shape.controlRadius
            color: card.active ? Theme.color.primary : Theme.color.surfaceControl
            border.width: card.active ? 0 : 1
            border.color: Theme.color.outlineVariant

            Text {
                id: badgeTxt
                anchors.centerIn: parent
                text: card.badge
                textFormat: Text.PlainText
                font.family: card.fontFamily
                font.pixelSize: 12
                font.weight: Font.Medium
                color: card.active ? Theme.color.onPrimary : Theme.color.onSurface
            }
        }

        FluentIcon {
            visible: card.showChevron && card.badge === ""
            implicitWidth: 13
            implicitHeight: 13
            name: "chevron-right"
            tint: Theme.color.onSurfaceVariant
        }
    }

    MouseArea {
        id: cardMouse
        anchors.fill: parent
        hoverEnabled: card.interactive
        enabled: card.interactive && !card.busy
        cursorShape: card.interactive && !card.busy ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: card.clicked()
    }
}
