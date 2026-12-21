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

                // 1. Pure Fluent 2 / WinUI 3 Weather Widget Card
                Rectangle {
                    id: weatherCard
                    property int activeTab: 0 // 0: 時間別, 1: 3日間, 2: 詳細
                    property int selectedHourIdx: 0
                    readonly property var wd: (root.shellState && root.shellState.weatherDetails) ? root.shellState.weatherDetails : ({})
                    readonly property var hourlyList: Array.isArray(wd.hourly) ? wd.hourly : []
                    readonly property var dailyList: Array.isArray(wd.daily) ? wd.daily : []
                    readonly property var selectedSlot: (hourlyList.length > 0)
                        ? hourlyList[Math.min(selectedHourIdx, hourlyList.length - 1)] : null
                    readonly property string heroNumber: {
                        const cleaned = Theme.cleanTemp(root.weatherTemp);
                        if (!cleaned) return "--";
                        return cleaned.replace(/°C$/i, "").replace(/°$/, "");
                    }
                    readonly property int dailyMinAll: {
                        if (!dailyList.length) return 0;
                        let m = dailyList[0].minNum;
                        for (let i = 1; i < dailyList.length; ++i) if (dailyList[i].minNum < m) m = dailyList[i].minNum;
                        return m;
                    }
                    readonly property int dailyMaxAll: {
                        if (!dailyList.length) return 1;
                        let m = dailyList[0].maxNum;
                        for (let i = 1; i < dailyList.length; ++i) if (dailyList[i].maxNum > m) m = dailyList[i].maxNum;
                        return m;
                    }
                    readonly property real dayProgress: {
                        const sr = wd.sunriseMin || 360;
                        const ss = wd.sunsetMin || 1080;
                        const d = root.panelDate || new Date();
                        const nowMin = d.getHours() * 60 + d.getMinutes();
                        if (ss <= sr) return 0.5;
                        return Math.max(0.0, Math.min(1.0, (nowMin - sr) / (ss - sr)));
                    }
                    function uvLevelText(raw) {
                        const v = parseInt(raw, 10);
                        if (isNaN(v)) return "";
                        if (v <= 2) return "弱い";
                        if (v <= 5) return "中程度";
                        if (v <= 7) return "強い";
                        if (v <= 10) return "非常に強い";
                        return "極端";
                    }

                    onHourlyListChanged: {
                        if (selectedHourIdx >= hourlyList.length) selectedHourIdx = 0;
                    }

                    Layout.fillWidth: true
                    implicitHeight: weatherCardCol.implicitHeight + 32
                    radius: Theme.shape.flyoutRadius
                    color: Theme.color.surfaceCard
                    border.width: 1
                    border.color: Theme.color.outlineVariant
                    clip: true

                    ColumnLayout {
                        id: weatherCardCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
                        spacing: 12

                        // Row 1: Clean Fluent Header (Location + High/Low plain text + Refresh)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Rectangle {
                                implicitHeight: 28
                                implicitWidth: locRow.implicitWidth + 10
                                radius: Theme.shape.controlRadius
                                color: locM.pressed ? Theme.color.surfacePressed : (locM.containsMouse ? Theme.color.surfaceHover : "transparent")
                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                Row {
                                    id: locRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: (root.shellState && root.shellState.settingsController && root.shellState.settingsController.weatherCity)
                                            ? root.shellState.settingsController.weatherCity : "現在地"
                                        font.family: Theme.font.ui
                                        font.pixelSize: Theme.type.body
                                        font.weight: Font.DemiBold
                                        color: Theme.color.onSurface
                                    }
                                    FluentIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        implicitWidth: 10; implicitHeight: 10
                                        name: "chevron-right"
                                        tint: Theme.color.onSurfaceMuted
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

                            Text {
                                visible: !!(weatherCard.wd.maxTemp || weatherCard.wd.minTemp)
                                text: "最高 " + (weatherCard.wd.maxTemp || "--") + "°  最低 " + (weatherCard.wd.minTemp || "--") + "°"
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.type.caption
                                color: Theme.color.onSurfaceVariant
                            }

                            Rectangle {
                                width: 28; height: 28; radius: Theme.shape.controlRadius
                                color: wRefMouse.pressed ? Theme.color.surfacePressed : (wRefMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                FluentIcon {
                                    anchors.centerIn: parent
                                    implicitWidth: 14; implicitHeight: 14
                                    name: "refresh"
                                    tint: Theme.color.onSurfaceVariant
                                    RotationAnimation on rotation {
                                        id: refreshSpin
                                        from: 0; to: 360; duration: 480
                                        easing.type: Easing.OutCubic
                                        running: false
                                    }
                                }
                                MouseArea {
                                    id: wRefMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        refreshSpin.restart();
                                        if (root.shellState) root.shellState.refreshWeather();
                                    }
                                }
                            }
                        }

                        // Row 2: Hero Display (Icon + Strong Display Temp + Condition) + Borderless Fluent 2 Pivot
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            FluentWeatherIcon {
                                implicitWidth: 44; implicitHeight: 44
                                condition: root.weatherDescription
                            }

                            Row {
                                spacing: 2
                                Text {
                                    text: weatherCard.heroNumber + "°"
                                    font.family: Theme.font.ui
                                    font.pixelSize: 38
                                    font.weight: Font.DemiBold
                                    color: Theme.color.onSurface
                                }
                                Text {
                                    anchors.top: parent.top; anchors.topMargin: 8
                                    text: "C"
                                    font.family: Theme.font.ui
                                    font.pixelSize: 14
                                    font.weight: Font.Medium
                                    color: Theme.color.onSurfaceVariant
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    Layout.fillWidth: true
                                    text: Theme.translateWeather(root.weatherDescription) || "取得中..."
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.type.body
                                    font.weight: Font.DemiBold
                                    color: Theme.color.onSurface
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: weatherCard.wd.feelsLike ? ("体感 " + weatherCard.wd.feelsLike + "°C") : ""
                                    visible: text !== ""
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.type.caption
                                    color: Theme.color.onSurfaceVariant
                                    elide: Text.ElideRight
                                }
                            }

                            // Authentic borderless WinUI 3 Pivot
                            Row {
                                Layout.alignment: Qt.AlignBottom
                                spacing: 4
                                Repeater {
                                    model: ["時間別", "3日間", "詳細"]
                                    delegate: Item {
                                        required property string modelData
                                        required property int index
                                        readonly property bool selected: weatherCard.activeTab === index
                                        implicitHeight: 28
                                        implicitWidth: tabTxt.implicitWidth + 14

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: Theme.shape.controlRadius
                                            color: tabM.containsMouse && !selected ? Theme.color.surfaceHover : "transparent"
                                        }

                                        Text {
                                            id: tabTxt
                                            anchors.centerIn: parent
                                            anchors.verticalCenterOffset: -1
                                            text: modelData
                                            font.family: Theme.font.ui
                                            font.pixelSize: Theme.type.caption
                                            font.weight: selected ? Font.DemiBold : Font.Normal
                                            color: selected ? Theme.color.onSurface : Theme.color.onSurfaceMuted
                                        }

                                        Rectangle {
                                            visible: selected
                                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                                            width: 16; height: 3; radius: 2
                                            color: Theme.color.primary
                                        }

                                        MouseArea {
                                            id: tabM
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: weatherCard.activeTab = index
                                        }
                                    }
                                }
                            }
                        }

                        // Single hairline divider
                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: Theme.color.divider
                        }

                        // TAB 0: Borderless 6-Column Hourly Forecast (WinUI 3 GridView style)
                        ColumnLayout {
                            visible: weatherCard.activeTab === 0
                            Layout.fillWidth: true
                            spacing: 10

                            RowLayout {
                                visible: weatherCard.hourlyList.length > 0
                                Layout.fillWidth: true
                                spacing: 4

                                Repeater {
                                    model: weatherCard.hourlyList
                                    delegate: Rectangle {
                                        id: hSlot
                                        required property var modelData
                                        required property int index
                                        readonly property bool selected: weatherCard.selectedHourIdx === index
                                        Layout.fillWidth: true
                                        implicitHeight: 78
                                        radius: Theme.shape.controlRadius
                                        color: selected ? Theme.color.surfaceControlHover
                                            : (hSlotMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                        Column {
                                            anchors.centerIn: parent
                                            spacing: 4
                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: hSlot.modelData.label || ""
                                                font.family: Theme.font.ui
                                                font.pixelSize: 11
                                                font.weight: hSlot.selected ? Font.DemiBold : Font.Normal
                                                color: hSlot.selected ? Theme.color.onSurface : Theme.color.onSurfaceMuted
                                            }
                                            FluentWeatherIcon {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                implicitWidth: 22; implicitHeight: 22
                                                condition: hSlot.modelData.desc || ""
                                            }
                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: hSlot.modelData.temp || ""
                                                font.family: Theme.font.ui
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                color: Theme.color.onSurface
                                            }
                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: (hSlot.modelData.rain || 0) >= 10 ? (hSlot.modelData.rain + "%") : ""
                                                visible: text !== ""
                                                font.family: Theme.font.ui
                                                font.pixelSize: 10
                                                color: Theme.color.primary
                                            }
                                        }

                                        // Subtle bottom selection indicator
                                        Rectangle {
                                            visible: hSlot.selected
                                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 2 }
                                            width: 14; height: 2; radius: 1
                                            color: Theme.color.primary
                                        }

                                        MouseArea {
                                            id: hSlotMouse
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: weatherCard.selectedHourIdx = hSlot.index
                                        }
                                    }
                                }
                            }

                            // Selected hour summary line
                            RowLayout {
                                visible: !!weatherCard.selectedSlot
                                Layout.fillWidth: true
                                spacing: 12

                                Text {
                                    text: weatherCard.selectedSlot
                                        ? ((weatherCard.selectedSlot.label || "") + "  " + Theme.translateWeather(weatherCard.selectedSlot.desc || ""))
                                        : ""
                                    font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; color: Theme.color.onSurfaceVariant
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                                Text {
                                    visible: !!(weatherCard.selectedSlot && weatherCard.selectedSlot.humidity)
                                    text: "湿度 " + (weatherCard.selectedSlot ? weatherCard.selectedSlot.humidity : "") + "%"
                                    font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; color: Theme.color.onSurfaceMuted
                                }
                                Text {
                                    visible: !!(weatherCard.selectedSlot && weatherCard.selectedSlot.windKmph)
                                    text: "風速 " + (weatherCard.selectedSlot ? weatherCard.selectedSlot.windKmph : "") + " km/h"
                                    font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; color: Theme.color.onSurfaceMuted
                                }
                            }
                        }

                        // TAB 1: Clean Borderless WinUI 3 ListView for 3-Day Forecast
                        ColumnLayout {
                            visible: weatherCard.activeTab === 1
                            Layout.fillWidth: true
                            spacing: 2

                            Repeater {
                                model: weatherCard.dailyList
                                delegate: Rectangle {
                                    id: dayRow
                                    required property var modelData
                                    required property int index
                                    readonly property real span: Math.max(1, weatherCard.dailyMaxAll - weatherCard.dailyMinAll)
                                    readonly property real startFrac: (modelData.minNum - weatherCard.dailyMinAll) / span
                                    readonly property real endFrac: (modelData.maxNum - weatherCard.dailyMinAll) / span
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    radius: Theme.shape.controlRadius
                                    color: dayRowM.containsMouse ? Theme.color.surfaceHover : "transparent"
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 6; anchors.rightMargin: 6
                                        spacing: 10

                                        Text {
                                            Layout.preferredWidth: 76
                                            text: dayRow.modelData.label || ""
                                            font.family: Theme.font.ui
                                            font.pixelSize: 13
                                            font.weight: dayRow.index === 0 ? Font.DemiBold : Font.Normal
                                            color: Theme.color.onSurface
                                        }

                                        FluentWeatherIcon {
                                            implicitWidth: 20; implicitHeight: 20
                                            condition: dayRow.modelData.desc || ""
                                        }

                                        Text {
                                            Layout.preferredWidth: 34
                                            horizontalAlignment: Text.AlignRight
                                            text: (dayRow.modelData.rain || 0) >= 10 ? (dayRow.modelData.rain + "%") : ""
                                            font.family: Theme.font.ui
                                            font.pixelSize: Theme.type.caption
                                            color: Theme.color.primary
                                        }

                                        Text {
                                            Layout.preferredWidth: 28
                                            horizontalAlignment: Text.AlignRight
                                            text: (dayRow.modelData.minTemp || "--") + "°"
                                            font.family: Theme.font.ui
                                            font.pixelSize: 13
                                            color: Theme.color.onSurfaceMuted
                                        }

                                        // Minimal Fluent 2 range track
                                        Rectangle {
                                            Layout.fillWidth: true
                                            height: 4; radius: 2
                                            color: Theme.color.surfaceControlHover
                                            Rectangle {
                                                x: parent.width * dayRow.startFrac
                                                width: Math.max(12, parent.width * Math.max(0.08, dayRow.endFrac - dayRow.startFrac))
                                                height: parent.height; radius: 2
                                                color: Theme.color.primary
                                            }
                                        }

                                        Text {
                                            Layout.preferredWidth: 28
                                            horizontalAlignment: Text.AlignRight
                                            text: (dayRow.modelData.maxTemp || "--") + "°"
                                            font.family: Theme.font.ui
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: Theme.color.onSurface
                                        }
                                    }

                                    MouseArea { id: dayRowM; anchors.fill: parent; hoverEnabled: true }
                                }
                            }
                        }

                        // TAB 2: Clean Typography-First Key-Value Metrics + Linear Daylight Track
                        ColumnLayout {
                            visible: weatherCard.activeTab === 2
                            Layout.fillWidth: true
                            spacing: 12

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 3
                                columnSpacing: 16
                                rowSpacing: 12

                                Repeater {
                                    model: [
                                        { label: "湿度", val: (weatherCard.wd.humidity || "--") + "%" },
                                        { label: "風", val: (weatherCard.wd.windKmph || "--") + " km/h" + (weatherCard.wd.windDir ? (" " + weatherCard.wd.windDir) : "") },
                                        { label: "UV 指数", val: (weatherCard.wd.uvIndex || "--") + (weatherCard.uvLevelText(weatherCard.wd.uvIndex) ? (" · " + weatherCard.uvLevelText(weatherCard.wd.uvIndex)) : "") },
                                        { label: "気圧", val: (weatherCard.wd.pressure || "--") + " hPa" },
                                        { label: "視程", val: (weatherCard.wd.visibility || "--") + " km" },
                                        { label: "雲量", val: (weatherCard.wd.cloudcover || "--") + "%" }
                                    ]
                                    delegate: ColumnLayout {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        spacing: 2

                                        Text {
                                            text: modelData.label
                                            font.family: Theme.font.ui
                                            font.pixelSize: 11
                                            color: Theme.color.onSurfaceMuted
                                        }
                                        Text {
                                            text: modelData.val
                                            font.family: Theme.font.ui
                                            font.pixelSize: 14
                                            font.weight: Font.DemiBold
                                            color: Theme.color.onSurface
                                            elide: Text.ElideRight
                                            Layout.fillWidth: true
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                height: 1
                                color: Theme.color.divider
                            }

                            // Clean linear daylight progress bar (Sunrise -> Sunset)
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                Text {
                                    text: "日の出 " + (weatherCard.wd.sunrise || "--:--")
                                    font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; color: Theme.color.onSurfaceVariant
                                }

                                Item {
                                    Layout.fillWidth: true
                                    implicitHeight: 12

                                    Rectangle {
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                        height: 3; radius: 2
                                        color: Theme.color.surfaceControlHover

                                        Rectangle {
                                            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                            width: parent.width * weatherCard.dayProgress
                                            radius: 2
                                            color: Theme.color.primary
                                        }
                                    }

                                    Rectangle {
                                        width: 8; height: 8; radius: 4
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: Math.max(0, Math.min(parent.width - width, parent.width * weatherCard.dayProgress - width / 2))
                                        color: Theme.color.onSurface
                                        border.width: 2
                                        border.color: Theme.color.primary
                                    }
                                }

                                Text {
                                    text: "日の入り " + (weatherCard.wd.sunset || "--:--")
                                    font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; color: Theme.color.onSurfaceVariant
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
