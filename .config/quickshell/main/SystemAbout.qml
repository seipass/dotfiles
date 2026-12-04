import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import "Theme.js" as Theme

ColumnLayout {
    id: root
    required property string fontFamily
    property var info: ({ summary: {}, monitors: [], sections: [] })
    property bool failed: false
    property string copiedBadge: ""

    readonly property bool isNarrow: width < 540

    spacing: 16

    function copyToClipboard(text, label) {
        if (!text) return;
        Quickshell.clipboardText = text;
        root.copiedBadge = label || "Copied";
        copiedTimer.restart();
    }

    Timer {
        id: copiedTimer
        interval: 1600
        onTriggered: root.copiedBadge = ""
    }

    onVisibleChanged: if (visible) collector.running = true
    Component.onCompleted: if (visible) collector.running = true

    Process {
        id: collector
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/system-info.py"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.info = JSON.parse(text);
                    root.failed = false;
                } catch (_) {
                    root.failed = true;
                }
            }
        }
        onExited: code => { if (code !== 0) root.failed = true; }
    }

    // Device Header Card
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: headerRow.implicitHeight + 32
        radius: 24
        color: LivePalette.color.surfaceContainer

        RowLayout {
            id: headerRow
            anchors.fill: parent
            anchors.margins: 16
            spacing: 14

            Rectangle {
                Layout.preferredWidth: 52
                Layout.preferredHeight: 52
                radius: 16
                color: LivePalette.color.primaryContainer

                SymbolIcon {
                    anchors.centerIn: parent
                    implicitWidth: 26
                    implicitHeight: 26
                    iconName: "computer-symbolic"
                    tint: LivePalette.color.primary
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                Text {
                    Layout.fillWidth: true
                    text: (root.info.summary && root.info.summary.hostname) || "Desktop"
                    color: LivePalette.color.onSurface
                    font.family: root.fontFamily
                    font.pixelSize: 20
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    text: {
                        const s = root.info.summary || {};
                        const parts = [s.osPretty, s.arch, s.hyprland].filter(Boolean);
                        return parts.length ? parts.join(" · ") : "Linux";
                    }
                    color: LivePalette.color.onSurfaceVariant
                    font.family: root.fontFamily
                    font.pixelSize: 13
                    elide: Text.ElideRight
                }
            }

            Rectangle {
                visible: opacity > 0.01
                opacity: root.copiedBadge !== "" ? 1.0 : 0.0
                scale: root.copiedBadge !== "" ? 1.0 : 0.85
                radius: 999
                color: LivePalette.color.primaryContainer
                implicitWidth: copiedLbl.implicitWidth + 18
                implicitHeight: 30
                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                Text {
                    id: copiedLbl
                    anchors.centerIn: parent
                    text: root.copiedBadge
                    color: LivePalette.color.primary
                    font.family: root.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.Medium
                }
            }

            Button {
                id: copyBtn
                implicitHeight: 34
                implicitWidth: copyRow.implicitWidth + 22
                hoverEnabled: true
                background: Rectangle {
                    radius: copyBtn.down ? 10 : 17
                    color: copyBtn.down
                        ? LivePalette.color.primaryContainer
                        : (copyBtn.hovered ? Qt.alpha(LivePalette.color.onSurface, 0.08) : LivePalette.color.surfaceContainerHigh)
                    scale: copyBtn.down ? 0.94 : 1.0
                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                }
                contentItem: Row {
                    id: copyRow
                    anchors.centerIn: parent
                    spacing: 6
                    SymbolIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: 14
                        implicitHeight: 14
                        iconName: "edit-copy-symbolic"
                        tint: LivePalette.color.primary
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Copy"
                        color: LivePalette.color.onSurface
                        font.family: root.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Medium
                    }
                }
                onClicked: {
                    const txt = root.info.summary && root.info.summary.fetchText;
                    if (txt) root.copyToClipboard(txt, "Copied");
                }
            }

            Button {
                id: refreshBtn
                implicitWidth: 34
                implicitHeight: 34
                hoverEnabled: true
                background: Rectangle {
                    radius: refreshBtn.down ? 10 : 17
                    color: refreshBtn.down
                        ? LivePalette.color.primaryContainer
                        : (refreshBtn.hovered ? LivePalette.color.surfaceContainerHigh : "transparent")
                    scale: refreshBtn.down ? 0.90 : 1.0
                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                }
                contentItem: SymbolIcon {
                    anchors.centerIn: parent
                    implicitWidth: 16
                    implicitHeight: 16
                    iconName: "view-refresh-symbolic"
                    tint: refreshBtn.hovered ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                }
                onClicked: collector.running = true
            }
        }
    }

    // Quick Hardware Summary Tiles
    GridLayout {
        Layout.fillWidth: true
        columns: root.isNarrow ? 1 : 3
        columnSpacing: 10
        rowSpacing: 10

        Repeater {
            model: {
                const s = root.info.summary || {};
                return [
                    {
                        icon: "utilities-system-monitor-symbolic",
                        label: "Processor",
                        value: s.cpuShort || "—",
                        detail: s.cpuTemp ? (s.cpuCores || "") + " · " + s.cpuTemp : (s.cpuCores || "")
                    },
                    {
                        icon: "drive-harddisk-symbolic",
                        label: "Memory",
                        value: s.memory || "—",
                        detail: s.memPct !== undefined ? s.memPct + "% used" : ""
                    },
                    {
                        icon: "folder-symbolic",
                        label: "Storage",
                        value: s.storage || "—",
                        detail: s.nvmeTemp ? (s.diskPct || 0) + "% used · " + s.nvmeTemp : ((s.diskPct || 0) + "% used")
                    }
                ];
            }

            delegate: Rectangle {
                id: tile
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: tileCol.implicitHeight + 24
                radius: 18
                color: LivePalette.color.surfaceContainer

                ColumnLayout {
                    id: tileCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 4

                    RowLayout {
                        spacing: 6
                        SymbolIcon {
                            implicitWidth: 14
                            implicitHeight: 14
                            iconName: tile.modelData.icon
                            tint: LivePalette.color.primary
                        }
                        Text {
                            text: tile.modelData.label
                            color: LivePalette.color.onSurfaceVariant
                            font.family: root.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: tile.modelData.value
                        color: LivePalette.color.onSurface
                        font.family: root.fontFamily
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: tile.modelData.detail
                        color: LivePalette.color.onSurfaceVariant
                        font.family: root.fontFamily
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    // Displays
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 8
        visible: (root.info.monitors || []).length > 0

        Text {
            Layout.leftMargin: 4
            text: "Displays"
            color: LivePalette.color.onSurfaceVariant
            font.family: root.fontFamily
            font.pixelSize: 13
            font.weight: Font.DemiBold
        }

        GridLayout {
            Layout.fillWidth: true
            columns: root.isNarrow ? 1 : Math.min(3, Math.max(1, (root.info.monitors || []).length))
            columnSpacing: 10
            rowSpacing: 10

            Repeater {
                model: root.info.monitors || []
                delegate: Rectangle {
                    id: monCard
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: monCol.implicitHeight + 24
                    radius: 18
                    color: modelData.focused ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer

                    ColumnLayout {
                        id: monCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 3

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: monCard.modelData.name
                                color: monCard.modelData.focused ? LivePalette.color.primary : LivePalette.color.onSurface
                                font.family: root.fontFamily
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                            Text {
                                text: monCard.modelData.refresh
                                color: monCard.modelData.focused ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                font.family: root.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                        }

                        Text {
                            text: monCard.modelData.res + " · " + monCard.modelData.scale
                            color: LivePalette.color.onSurfaceVariant
                            font.family: root.fontFamily
                            font.pixelSize: 12
                        }
                    }
                }
            }
        }
    }

    // System Specifications
    Repeater {
        model: root.info.sections || []
        delegate: ColumnLayout {
            id: sectionItem
            required property var modelData
            Layout.fillWidth: true
            spacing: 8

            Text {
                Layout.leftMargin: 4
                text: sectionItem.modelData.title || ""
                color: LivePalette.color.onSurfaceVariant
                font.family: root.fontFamily
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }

            Rectangle {
                Layout.fillWidth: true
                radius: 20
                color: LivePalette.color.surfaceContainer
                implicitHeight: rowsCol.implicitHeight + 12

                ColumnLayout {
                    id: rowsCol
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 2

                    Repeater {
                        model: sectionItem.modelData.rows
                        delegate: Rectangle {
                            id: rowBtn
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: Math.max(38, rowContent.implicitHeight + 14)
                            radius: rowHover.pressed ? 11 : 14
                            color: rowHover.pressed
                                ? Qt.alpha(LivePalette.color.onSurface, 0.10)
                                : (rowHover.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent")
                            scale: rowHover.pressed ? 0.985 : 1.0

                            Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                            MouseArea {
                                id: rowHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.copyToClipboard(rowBtn.modelData[1], rowBtn.modelData[0] + " copied")
                            }

                            RowLayout {
                                id: rowContent
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 16

                                Text {
                                    Layout.preferredWidth: Math.min(150, Math.max(96, rowContent.width * 0.28))
                                    Layout.alignment: Qt.AlignVCenter
                                    text: rowBtn.modelData[0]
                                    color: LivePalette.color.onSurfaceVariant
                                    font.family: root.fontFamily
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    text: rowBtn.modelData[1] || "Unavailable"
                                    color: LivePalette.color.onSurface
                                    font.family: root.fontFamily
                                    font.pixelSize: 13
                                    wrapMode: Text.Wrap
                                    textFormat: Text.PlainText
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
