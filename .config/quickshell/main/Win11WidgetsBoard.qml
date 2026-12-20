import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

// Authentic Windows 11 Widgets Board (slides in from left edge above Taskbar)
PanelWindow {
    id: root

    property var shellState
    property var panelDate: new Date()
    property string weatherTemp: ""
    property string weatherDescription: ""
    property bool opened: false
    property bool closing: false

    property int cpuPercent: 0
    property int ramPercent: 0
    property int diskPercent: 0
    property real lastIdle: 0
    property real lastTotal: 0

    signal openLegacyTools()

    function toggle() {
        if (opened) closeBoard();
        else openBoard();
    }
    function openBoard() {
        closing = false;
        opened = true;
        motion.open();
    }
    function closeBoard() {
        if (!opened && !motion.windowVisible) return;
        opened = false;
        closing = true;
        motion.close();
    }

    visible: motion.windowVisible
    anchors { left: true; bottom: true }
    margins.bottom: Theme.shape.taskbarHeight
    implicitWidth: 484
    implicitHeight: Math.min(860, (root.screen ? root.screen.height : 1080) - Theme.shape.taskbarHeight - 8)
    color: "transparent"
    focusable: opened
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "win11-acrylic"
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    PanelWindow {
        id: scrimWin
        screen: root.screen
        visible: root.opened
        anchors { left: true; right: true; top: true; bottom: true }
        margins.bottom: Theme.shape.taskbarHeight
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "win11-scrim"

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.closeBoard()
        }
    }

    Win11Motion {
        id: motion
        enterDuration: 300
        exitDuration: 185
        onEntered: statsProc.running = true
        onExited: root.closing = false
    }

    Process {
        id: statsProc
        command: ["sh", "-c", "read _ u1 n1 s1 i1 w1 q1 sq1 _ </proc/stat; sleep 0.12; read _ u2 n2 s2 i2 w2 q2 sq2 _ </proc/stat; t1=$((u1+n1+s1+i1+w1+q1+sq1)); t2=$((u2+n2+s2+i2+w2+q2+sq2)); dt=$((t2-t1)); di=$(( (i2+w2)-(i1+w1) )); if [ $dt -gt 0 ]; then echo $((100*(dt-di)/dt)); else echo 0; fi; awk '/MemTotal:/ {t=$2} /MemAvailable:/ {a=$2} END {if(t) printf \"%.0f\\n\",100*(t-a)/t}' /proc/meminfo; df -P / | awk 'NR==2 {gsub(/%/,\"\",$5); print $5}'"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.trim().split("\n");
                if (lines.length >= 1) root.cpuPercent = Math.max(0, Math.min(100, parseInt(lines[0], 10) || 0));
                if (lines.length >= 2) root.ramPercent = parseInt(lines[1], 10) || 0;
                if (lines.length >= 3) root.diskPercent = parseInt(lines[2], 10) || 0;
            }
        }
    }
    Timer { interval: 3000; repeat: true; running: root.opened; onTriggered: statsProc.running = true }

    MouseArea {
        anchors.fill: parent
        enabled: root.opened
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: root.closeBoard()
    }

    Rectangle {
        id: boardCard
        anchors {
            left: parent.left
            bottom: parent.bottom
            leftMargin: 12
            bottomMargin: 12
        }
        width: 460
        height: Math.min(parent.height - 20, Math.max(540, boardCol.implicitHeight + 40))
        radius: Theme.shape.flyoutRadius
        color: Theme.color.surfaceContainer
        border.width: 1
        border.color: Theme.color.outline
        clip: true

        // Authentic Win11 Widgets Board: glides cleanly in from left screen edge (zero blur pop)
        transform: Translate {
            x: -(1.0 - motion.progress) * (boardCard.width + 24)
        }

        MouseArea { anchors.fill: parent }

        Flickable {
            anchors.fill: parent
            anchors.margins: 18
            contentHeight: boardCol.implicitHeight + 8
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: boardCol
                width: parent.width
                spacing: 12

                // Top Bar: Time + Date + Quick Tools / Settings Buttons
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    ColumnLayout {
                        spacing: 1
                        Text {
                            text: Qt.formatDateTime(root.panelDate, "H:mm")
                            font.family: Theme.font.ui; font.pixelSize: 22; font.weight: Font.DemiBold; color: Theme.color.onSurface
                        }
                        Text {
                            text: Qt.formatDateTime(root.panelDate, "yyyy年M月d日 (") + Theme.jpWeekday(root.panelDate) + ")"
                            font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurfaceVariant
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        implicitWidth: qtTxt.implicitWidth + 18
                        implicitHeight: 30
                        radius: Theme.shape.controlRadius
                        color: qtMouse.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                        border.width: 1; border.color: Theme.color.outlineVariant
                        Text { id: qtTxt; anchors.centerIn: parent; text: "ツールを開く"; font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface }
                        MouseArea {
                            id: qtMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.openLegacyTools()
                        }
                    }

                    Rectangle {
                        width: 30; height: 30; radius: Theme.shape.controlRadius
                        color: wSetMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                        FluentIcon { anchors.centerIn: parent; implicitWidth: 15; implicitHeight: 15; name: "settings"; tint: Theme.color.onSurface }
                        MouseArea {
                            id: wSetMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.closeBoard();
                                if (root.shellState) root.shellState.openSettings(root.screen);
                            }
                        }
                    }
                }

                // 1. Windows 11 Gradient Weather Widget Card
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 132
                    radius: Theme.shape.flyoutRadius
                    border.width: 1
                    border.color: "#22ffffff"
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "#cc1b3556" }
                        GradientStop { position: 1.0; color: "#cc232c3d" }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 14

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Text {
                                text: (root.shellState && root.shellState.settingsController && root.shellState.settingsController.weatherCity)
                                    ? root.shellState.settingsController.weatherCity : "現在地"
                                font.family: Theme.font.ui; font.pixelSize: 12; font.weight: Font.Medium; color: "#cce4ff"
                            }
                            RowLayout {
                                spacing: 10
                                FluentWeatherIcon { implicitWidth: 42; implicitHeight: 42; condition: root.weatherDescription }
                                Text {
                                    text: Theme.cleanTemp(root.weatherTemp) || "--°C"
                                    font.family: Theme.font.ui; font.pixelSize: 34; font.weight: Font.Light; color: "#ffffff"
                                }
                            }
                            Text {
                                text: Theme.translateWeather(root.weatherDescription) || "天気情報を取得中"
                                font.family: Theme.font.ui; font.pixelSize: 13; color: "#e6f2ff"
                            }
                        }

                        Rectangle {
                            Layout.alignment: Qt.AlignTop
                            width: 28; height: 28; radius: Theme.shape.controlRadius
                            color: wRefMouse.containsMouse ? "#22ffffff" : "transparent"
                            FluentIcon { anchors.centerIn: parent; implicitWidth: 14; implicitHeight: 14; name: "refresh"; tint: "#ffffff" }
                            MouseArea {
                                id: wRefMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: if (root.shellState) root.shellState.refreshWeather()
                            }
                        }
                    }
                }

                // 2. Two-Column Widgets Row: System Monitor + Focus Session
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    // System Monitor Widget
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: 148
                        radius: Theme.shape.flyoutRadius
                        color: Theme.color.surfaceCard
                        border.width: 1; border.color: Theme.color.outlineVariant

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 10

                            Text {
                                text: "システム パフォーマンス"
                                font.family: Theme.font.ui; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.color.onSurface
                            }

                            Repeater {
                                model: [
                                    { label: "CPU", val: root.cpuPercent, color: "#60cdff" },
                                    { label: "メモリ", val: root.ramPercent, color: "#9b8cff" },
                                    { label: "ディスク", val: root.diskPercent, color: "#6ccb5f" }
                                ]
                                delegate: ColumnLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 3
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: modelData.label; font.family: Theme.font.ui; font.pixelSize: 11; color: Theme.color.onSurfaceVariant }
                                        Item { Layout.fillWidth: true }
                                        Text { text: modelData.val + "%"; font.family: Theme.font.ui; font.pixelSize: 11; color: Theme.color.onSurface }
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true; height: 4; radius: 2; color: "#3d3d3d"
                                        Rectangle { width: parent.width * Math.max(0, Math.min(100, modelData.val)) / 100; height: parent.height; radius: 2; color: modelData.color }
                                    }
                                }
                            }
                        }
                    }

                    // Focus Timer Widget
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: 148
                        radius: Theme.shape.flyoutRadius
                        color: Theme.color.surfaceCard
                        border.width: 1; border.color: Theme.color.outlineVariant

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                FluentIcon { implicitWidth: 14; implicitHeight: 14; name: "timer"; tint: Theme.color.primary }
                                Text { text: "フォーカス"; font.family: Theme.font.ui; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.color.onSurface }
                            }

                            Text {
                                text: (root.shellState && root.shellState.focusTimerActive)
                                    ? root.shellState.formatTimerClock(root.shellState.focusTimerSeconds)
                                    : "25:00"
                                font.family: Theme.font.ui; font.pixelSize: 26; font.weight: Font.DemiBold; color: Theme.color.onSurface
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: [15, 25, 45]
                                    delegate: Rectangle {
                                        required property int modelData
                                        Layout.fillWidth: true
                                        implicitHeight: 28
                                        radius: Theme.shape.controlRadius
                                        color: fBtnM.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                                        border.width: 1; border.color: Theme.color.outlineVariant
                                        Text { anchors.centerIn: parent; text: modelData + "m"; font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface }
                                        MouseArea {
                                            id: fBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: if (root.shellState) root.shellState.startFocusTimer(modelData, "Focus", "focus")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 3. Recent Clipboard Widget Card
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: clipWidgetCol.implicitHeight + 28
                    radius: Theme.shape.flyoutRadius
                    color: Theme.color.surfaceCard
                    border.width: 1; border.color: Theme.color.outlineVariant

                    ColumnLayout {
                        id: clipWidgetCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            FluentIcon { implicitWidth: 14; implicitHeight: 14; name: "clipboard"; tint: Theme.color.primary }
                            Text { text: "最近のクリップボード"; font.family: Theme.font.ui; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.color.onSurface }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: root.shellState ? (root.shellState.clipboardHistory.length + " 件") : ""
                                font.family: Theme.font.ui; font.pixelSize: 11; color: Theme.color.onSurfaceMuted
                            }
                        }

                        Repeater {
                            model: root.shellState ? root.shellState.clipboardHistory.slice(0, 4) : []
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 34
                                radius: Theme.shape.controlRadius
                                color: cwMouse.containsMouse ? Theme.color.surfaceHover : "#10ffffff"

                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.type === "image" ? "[画像] " + (modelData.width || "") + "×" + (modelData.height || "") : (modelData.text || "").replace(/\s+/g, " ")
                                        font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface; elide: Text.ElideRight
                                    }
                                    Text { text: modelData.time || ""; font.family: Theme.font.ui; font.pixelSize: 10; color: Theme.color.onSurfaceMuted }
                                }
                                MouseArea {
                                    id: cwMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (root.shellState) root.shellState.copyClipboardEntry(modelData);
                                        root.closeBoard();
                                    }
                                }
                            }
                        }

                        Text {
                            visible: !root.shellState || root.shellState.clipboardHistory.length === 0
                            text: "クリップボード履歴は空です"
                            font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurfaceMuted
                        }
                    }
                }

                // 4. Quick Utilities Widget Card
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: utilCol.implicitHeight + 28
                    radius: Theme.shape.flyoutRadius
                    color: Theme.color.surfaceCard
                    border.width: 1; border.color: Theme.color.outlineVariant

                    ColumnLayout {
                        id: utilCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        Text { text: "クイック ユーティリティ"; font.family: Theme.font.ui; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.color.onSurface }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: 8
                            rowSpacing: 8

                            Repeater {
                                model: [
                                    { id: "snip", label: "切り取り領域", icon: "snip" },
                                    { id: "record", label: "画面録画", icon: "record" },
                                    { id: "files", label: "エクスプローラー", icon: "folder" },
                                    { id: "tools", label: "Drop Shelf / メモ", icon: "more" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: 38
                                    radius: Theme.shape.controlRadius
                                    color: uBtnM.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                                    border.width: 1; border.color: Theme.color.outlineVariant

                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 10; spacing: 8
                                        FluentIcon { implicitWidth: 15; implicitHeight: 15; name: modelData.icon; tint: Theme.color.primary }
                                        Text { text: modelData.label; font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface; Layout.fillWidth: true; elide: Text.ElideRight }
                                    }
                                    MouseArea {
                                        id: uBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (modelData.id === "snip" && root.shellState) { root.closeBoard(); root.shellState.openCapture("screenshot"); }
                                            else if (modelData.id === "record" && root.shellState) { root.closeBoard(); root.shellState.toggleRecording(); }
                                            else if (modelData.id === "files") { root.closeBoard(); Quickshell.execDetached(["dolphin", Quickshell.env("HOME")]); }
                                            else if (modelData.id === "tools") { root.openLegacyTools(); }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
