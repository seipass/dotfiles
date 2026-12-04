import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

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

    readonly property real outerR: cardMouse.pressed && card.interactive ? 14 : 22
    readonly property real innerR: cardMouse.pressed && card.interactive ? 10 : 6
    readonly property bool isTop: position === "single" || position === "top"
    readonly property bool isBottom: position === "single" || position === "bottom"

    implicitHeight: Math.max(64, rowLay.implicitHeight + 24)
    topLeftRadius: isTop ? outerR : innerR
    topRightRadius: isTop ? outerR : innerR
    bottomLeftRadius: isBottom ? outerR : innerR
    bottomRightRadius: isBottom ? outerR : innerR

    color: active ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
    scale: cardMouse.pressed && card.interactive ? 0.985 : 1.0

    Behavior on topLeftRadius { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
    Behavior on topRightRadius { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
    Behavior on bottomLeftRadius { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
    Behavior on bottomRightRadius { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

    // M3 State Layer
    Rectangle {
        anchors.fill: parent
        topLeftRadius: parent.topLeftRadius
        topRightRadius: parent.topRightRadius
        bottomLeftRadius: parent.bottomLeftRadius
        bottomRightRadius: parent.bottomRightRadius
        visible: card.interactive && !card.busy
        color: LivePalette.color.onSurface
        opacity: cardMouse.pressed ? 0.12 : (cardMouse.containsMouse ? 0.06 : 0)
        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
    }

    RowLayout {
        id: rowLay
        anchors {
            left: parent.left; right: parent.right
            verticalCenter: parent.verticalCenter
            leftMargin: 16; rightMargin: 16
        }
        spacing: 14

        Rectangle {
            visible: card.iconName !== ""
            Layout.preferredWidth: 40
            Layout.preferredHeight: 40
            radius: 20
            color: card.active
                ? Qt.alpha(LivePalette.color.primary, 0.22)
                : LivePalette.color.surfaceContainerHigh

            SymbolIcon {
                anchors.centerIn: parent
                implicitWidth: 20
                implicitHeight: 20
                iconName: card.iconName
                tint: card.active ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Text {
                Layout.fillWidth: true
                text: card.title
                textFormat: Text.PlainText
                font.family: card.fontFamily
                font.pixelSize: 15
                font.weight: Font.Medium
                color: LivePalette.color.onSurface
                elide: Text.ElideRight
            }

            Text {
                Layout.fillWidth: true
                visible: card.subtitle !== ""
                text: card.subtitle
                textFormat: Text.PlainText
                font.family: card.fontFamily
                font.pixelSize: 13
                color: LivePalette.color.onSurfaceVariant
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
            font.pixelSize: 13
            font.weight: Font.Medium
            color: LivePalette.color.onSurfaceVariant
        }

        Rectangle {
            visible: card.badge !== ""
            implicitWidth: badgeTxt.implicitWidth + 20
            implicitHeight: 28
            radius: 14
            color: card.active ? LivePalette.color.primary : LivePalette.color.surfaceContainerHigh

            Text {
                id: badgeTxt
                anchors.centerIn: parent
                text: card.badge
                textFormat: Text.PlainText
                font.family: card.fontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: card.active ? LivePalette.color.onPrimary : LivePalette.color.onSurface
            }
        }

        SymbolIcon {
            visible: card.showChevron && card.badge === ""
            implicitWidth: 16
            implicitHeight: 16
            iconName: "go-next-symbolic"
            tint: LivePalette.color.onSurfaceVariant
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
