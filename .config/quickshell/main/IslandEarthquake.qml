import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

Item {
    id: root
    property var earthquakeInfo: ({})
    property bool loading: false
    signal clicked()

    FontLoader { id: uiFont; source: "fonts/GoogleSansFlex.ttf" }
    readonly property string uiFontFamily: uiFont.status === FontLoader.Ready ? uiFont.name : Theme.font.ui
    implicitWidth: Math.min(188, eqRow.implicitWidth + 6)
    implicitHeight: 26

    readonly property int maxScale: Number(earthquakeInfo?.maxScale ?? -1)
    readonly property string scaleLabel: {
        switch (maxScale) {
        case 10: return "1";
        case 20: return "2";
        case 30: return "3";
        case 40: return "4";
        case 45: return "5-";
        case 50: return "5+";
        case 55: return "6-";
        case 60: return "6+";
        case 70: return "7";
        default: return "—";
        }
    }
    readonly property color badgeBg: maxScale >= 45 ? LivePalette.color.errorContainer
        : maxScale >= 30 ? LivePalette.color.primaryContainer
        : LivePalette.color.surfaceContainerHigh
    readonly property color badgeFg: maxScale >= 45 ? LivePalette.color.error
        : maxScale >= 30 ? LivePalette.color.primary
        : LivePalette.color.onSurface

    scale: eqMouse.pressed ? 0.95 : 1.0
    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: LivePalette.color.onSurface
        opacity: eqMouse.pressed ? 0.12 : eqMouse.containsMouse ? 0.07 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
    }

    RowLayout {
        id: eqRow
        anchors.fill: parent
        anchors.leftMargin: 0
        anchors.rightMargin: 2
        spacing: 6

        // M3 Intensity Pill Badge
        Rectangle {
            Layout.preferredWidth: 22
            Layout.preferredHeight: 22
            radius: eqMouse.pressed ? 7 : 11
            color: root.badgeBg
            Behavior on radius { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

            Text {
                anchors.centerIn: parent
                text: root.scaleLabel
                color: root.badgeFg
                font.family: root.uiFontFamily
                font.pixelSize: 10
                font.weight: Font.Bold
            }
        }

        Text {
            Layout.fillWidth: true
            text: root.earthquakeInfo?.place || (root.loading ? "取得中…" : "地震情報")
            color: LivePalette.color.onSurface
            font.family: root.uiFontFamily
            font.pixelSize: 11
            font.weight: Font.Medium
            elide: Text.ElideRight
        }
    }

    MouseArea {
        id: eqMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
