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

                // 1. Authentic Windows 11 24H2 Fluent 2 MSN Weather Widget Card
                Rectangle {
                    id: weatherCard
                    readonly property var wd: (root.shellState && root.shellState.weatherDetails) ? root.shellState.weatherDetails : ({})
                    readonly property string condLow: String(root.weatherDescription || "").toLowerCase()
                    readonly property bool isStorm: /thunder|storm/.test(condLow)
                    readonly property bool isRain: /rain|drizzle|shower/.test(condLow)
                    readonly property bool isSnow: /snow|sleet|blizzard|ice/.test(condLow)
                    readonly property bool isCloud: /cloud|overcast|fog|mist|haze/.test(condLow)
                    readonly property string heroNumber: {
                        const cleaned = Theme.cleanTemp(root.weatherTemp);
                        if (!cleaned) return "--";
                        return cleaned.replace(/°C$/i, "").replace(/°$/, "");
                    }

                    Layout.fillWidth: true
                    implicitHeight: weatherCardCol.implicitHeight + 30
                    radius: Theme.shape.flyoutRadius
                    border.width: 1
                    border.color: "#2cffffff"
                    clip: true

                    // Translucent Fluent atmospheric gradient (lets live Acrylic blur breathe through!)
                    gradient: Gradient {
                        orientation: Gradient.Vertical
                        GradientStop {
                            position: 0.0
                            color: weatherCard.isStorm ? "#7028265c"
                                : weatherCard.isRain ? "#6e1b4878"
                                : weatherCard.isSnow ? "#68294c70"
                                : weatherCard.isCloud ? "#662d3d52"
                                : "#721d62ad"
                        }
                        GradientStop {
                            position: 1.0
                            color: weatherCard.isStorm ? "#4c151636"
                                : weatherCard.isRain ? "#48112640"
                                : weatherCard.isSnow ? "#46182c42"
                                : weatherCard.isCloud ? "#461a2330"
                                : "#4a123564"
                        }
                    }

                    // Ambient Fluent atmospheric glow orb in top-right corner
                    Rectangle {
                        width: 170; height: 170; radius: 85
                        anchors { right: parent.right; top: parent.top; rightMargin: -42; topMargin: -56 }
                        color: weatherCard.isStorm ? "#248b7cff"
                            : weatherCard.isRain ? "#2260cdff"
                            : weatherCard.isSnow ? "#26c4e8ff"
                            : weatherCard.isCloud ? "#1cc8d8ee"
                            : "#2cffd166"
                    }

                    // Crisp 1px Fluent top specular highlight
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 6; rightMargin: 6 }
                        height: 1; color: "#34ffffff"
                    }

                    ColumnLayout {
                        id: weatherCardCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
                        spacing: 12

                        // Row 1: Location selector + Daily High/Low pill + Refresh
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                implicitHeight: 26
                                implicitWidth: locRow.implicitWidth + 14
                                radius: Theme.shape.controlRadius
                                color: locM.containsMouse ? "#20ffffff" : "transparent"
                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                Row {
                                    id: locRow
                                    anchors.centerIn: parent
                                    spacing: 5
                                    FluentIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        implicitWidth: 13; implicitHeight: 13
                                        name: "globe"
                                        tint: "#d8ecff"
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: (root.shellState && root.shellState.settingsController && root.shellState.settingsController.weatherCity)
                                            ? root.shellState.settingsController.weatherCity : "現在地"
                                        font.family: Theme.font.ui; font.pixelSize: 13; font.weight: Font.DemiBold; color: "#ffffff"
                                    }
                                    FluentIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        implicitWidth: 10; implicitHeight: 10
                                        name: "chevron-right"
                                        tint: "#b8d8f8"
                                    }
                                }
                                MouseArea {
                                    id: locM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.closeBoard();
                                        if (root.shellState) root.shellState.openSettingsPage(root.screen, 3);
                                    }
                                }
                            }

                            Item { Layout.fillWidth: true }

                            Rectangle {
                                visible: !!(weatherCard.wd.maxTemp || weatherCard.wd.minTemp)
                                implicitHeight: 22
                                implicitWidth: hlTxt.implicitWidth + 14
                                radius: Theme.shape.controlRadius
                                color: "#1cffffff"
                                border.width: 1; border.color: "#1effffff"
                                Text {
                                    id: hlTxt
                                    anchors.centerIn: parent
                                    text: "最高 " + (weatherCard.wd.maxTemp || "--") + "°  最低 " + (weatherCard.wd.minTemp || "--") + "°"
                                    font.family: Theme.font.ui; font.pixelSize: 11; color: "#e6f2ff"
                                }
                            }

                            Rectangle {
                                width: 26; height: 26; radius: Theme.shape.controlRadius
                                color: wRefMouse.containsMouse ? "#24ffffff" : "transparent"
                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                FluentIcon { anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13; name: "refresh"; tint: "#e8f4ff" }
                                MouseArea {
                                    id: wRefMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: if (root.shellState) root.shellState.refreshWeather()
                                }
                            }
                        }

                        // Row 2: Sculpted Fluent Weather Icon + Hero Temp + Condition + Telemetry
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            FluentWeatherIcon {
                                implicitWidth: 54; implicitHeight: 54
                                condition: root.weatherDescription
                            }

                            Row {
                                spacing: 2
                                Text {
                                    text: weatherCard.heroNumber + "°"
                                    font.family: Theme.font.ui; font.pixelSize: 44; font.weight: Font.Light; color: "#ffffff"
                                }
                                Text {
                                    anchors.top: parent.top; anchors.topMargin: 10
                                    text: "C"
                                    font.family: Theme.font.ui; font.pixelSize: 14; color: "#cce4ff"
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    Layout.fillWidth: true
                                    text: Theme.translateWeather(root.weatherDescription) || "取得中..."
                                    font.family: Theme.font.ui; font.pixelSize: 15; font.weight: Font.DemiBold; color: "#ffffff"
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: weatherCard.wd.feelsLike ? ("体感 " + weatherCard.wd.feelsLike + "°C") : "最新の天気情報"
                                    font.family: Theme.font.ui; font.pixelSize: 12; color: "#cce2fa"
                                    elide: Text.ElideRight
                                }
                            }

                            // Compact right-hand Fluent telemetry metrics
                            ColumnLayout {
                                visible: !!(weatherCard.wd.humidity || weatherCard.wd.windKmph)
                                spacing: 3
                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    text: weatherCard.wd.rainChance !== "" ? ("降水 " + weatherCard.wd.rainChance + "%") : ""
                                    visible: text !== ""
                                    font.family: Theme.font.ui; font.pixelSize: 11; color: "#90dcff"
                                }
                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    text: weatherCard.wd.humidity ? ("湿度 " + weatherCard.wd.humidity + "%") : ""
                                    visible: text !== ""
                                    font.family: Theme.font.ui; font.pixelSize: 11; color: "#d8eaff"
                                }
                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    text: weatherCard.wd.windKmph ? ("風速 " + weatherCard.wd.windKmph + " km/h") : ""
                                    visible: text !== ""
                                    font.family: Theme.font.ui; font.pixelSize: 11; color: "#d8eaff"
                                }
                            }
                        }

                        // Row 3: 5-Slot Fluent Hourly Forecast Strip
                        Rectangle {
                            visible: weatherCard.wd.hourly && weatherCard.wd.hourly.length > 0
                            Layout.fillWidth: true
                            height: 1
                            color: "#1effffff"
                        }

                        RowLayout {
                            visible: weatherCard.wd.hourly && weatherCard.wd.hourly.length > 0
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: weatherCard.wd.hourly || []
                                delegate: Rectangle {
                                    id: hSlot
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    implicitHeight: 74
                                    radius: Theme.shape.controlRadius
                                    color: index === 0 ? "#1cffffff" : "#0cffffff"
                                    border.width: 1
                                    border.color: index === 0 ? "#2cffffff" : "#12ffffff"

                                    Column {
                                        anchors.centerIn: parent
                                        spacing: 3
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: hSlot.modelData.label || ""
                                            font.family: Theme.font.ui; font.pixelSize: 11
                                            font.weight: hSlot.index === 0 ? Font.DemiBold : Font.Normal
                                            color: hSlot.index === 0 ? "#ffffff" : "#cce2fa"
                                        }
                                        FluentWeatherIcon {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            implicitWidth: 22; implicitHeight: 22
                                            condition: hSlot.modelData.desc || ""
                                        }
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: hSlot.modelData.temp || ""
                                            font.family: Theme.font.ui; font.pixelSize: 13; font.weight: Font.DemiBold; color: "#ffffff"
                                        }
                                        Text {
                                            visible: (hSlot.modelData.rain || 0) > 0
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: hSlot.modelData.rain + "%"
                                            font.family: Theme.font.ui; font.pixelSize: 10; color: "#80d8ff"
                                        }
                                    }
                                }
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
                                        Layout.fillWidth: true; height: 4; radius: 2; color: "#24ffffff"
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
