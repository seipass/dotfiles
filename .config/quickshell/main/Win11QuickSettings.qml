import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

PanelWindow {
    id: root

    property var shellState
    property int volumePercent: 0
    property bool volumeMuted: false
    property bool volumeAvailable: false
    property string networkLabel: "OFF"

    property bool opened: false
    property bool closing: false
    property string subPage: "" // "" | "wifi" | "bluetooth" | "audio"
    property int cpuPercent: 0
    property int ramPercent: 0
    property real lastIdle: 0
    property real lastTotal: 0

    // Live Wi-Fi & Bluetooth & Brightness state
    property bool wifiEnabled: true
    property var wifiList: []
    property bool btPowered: false
    property var btDevices: []
    property int brightness: -1

    readonly property var player: Mpris.players.values.find(p => p.isPlaying)
        || Mpris.players.values[0] || null

    function toggle() {
        if (opened) closeFlyout();
        else openFlyout();
    }
    function openFlyout() {
        closing = false;
        subPage = "";
        opened = true;
        if (shellState) shellState.rightFlyoutOpen = true;
        motion.open();
    }
    function closeFlyout() {
        if (!opened && !motion.windowVisible) return;
        opened = false;
        if (shellState) shellState.rightFlyoutOpen = false;
        closing = true;
        motion.close();
    }
    function setVolumePercent(pct) {
        const clamped = Math.max(0, Math.min(100, Math.round(pct)));
        Quickshell.execDetached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", (clamped / 100).toFixed(2)]);
    }
    function toggleVolumeMute() {
        Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]);
    }
    function openWifiSubpage() {
        subPage = "wifi";
        if (!wifiListProc.running) wifiListProc.running = true;
    }
    function openBtSubpage() {
        subPage = "bluetooth";
        if (!btListProc.running) btListProc.running = true;
    }

    visible: motion.windowVisible
    anchors { right: true; bottom: true }
    margins { right: 12; bottom: Theme.shape.taskbarHeight }
    implicitWidth: 364
    implicitHeight: Math.min(680, (root.screen ? root.screen.height : 1080) - Theme.shape.taskbarHeight - 8)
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
            onClicked: root.closeFlyout()
        }
    }

    Win11Motion {
        id: motion
        enterDuration: 270
        exitDuration: 170
        onEntered: {
            metricsProc.running = true;
            btStateProc.running = true;
            wifiRadioProc.running = true;
            if (root.screen && root.screen.name && !brightnessReadProc.running) {
                brightnessReadProc.command = ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/monitor-brightness.py", root.screen.name, "read"];
                brightnessReadProc.running = true;
            }
        }
        onExited: root.closing = false
    }

    Process {
        id: metricsProc
        command: ["sh", "-c", "read _ u1 n1 s1 i1 w1 q1 sq1 _ </proc/stat; sleep 0.12; read _ u2 n2 s2 i2 w2 q2 sq2 _ </proc/stat; t1=$((u1+n1+s1+i1+w1+q1+sq1)); t2=$((u2+n2+s2+i2+w2+q2+sq2)); dt=$((t2-t1)); di=$(( (i2+w2)-(i1+w1) )); if [ $dt -gt 0 ]; then echo $((100*(dt-di)/dt)); else echo 0; fi; awk '/MemTotal:/ {t=$2} /MemAvailable:/ {a=$2} END {if(t) printf \"%.0f\\n\",100*(t-a)/t}' /proc/meminfo"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.trim().split("\n");
                if (lines.length >= 1) root.cpuPercent = Math.max(0, Math.min(100, parseInt(lines[0], 10) || 0));
                if (lines.length >= 2) root.ramPercent = parseInt(lines[1], 10) || 0;
            }
        }
    }

    Process {
        id: wifiRadioProc
        command: ["nmcli", "radio", "wifi"]
        stdout: StdioCollector {
            onStreamFinished: root.wifiEnabled = this.text.trim() === "enabled"
        }
    }

    Process {
        id: wifiListProc
        command: ["nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const seen = {};
                const res = [];
                for (const line of this.text.trim().split("\n")) {
                    if (!line) continue;
                    const p = line.split(":");
                    if (p.length < 3 || !p[1]) continue;
                    if (seen[p[1]]) continue;
                    seen[p[1]] = true;
                    res.push({ inUse: p[0] === "*", ssid: p[1], signal: parseInt(p[2], 10) || 0, sec: p[3] || "" });
                }
                res.sort((a, b) => (b.inUse ? 1 : 0) - (a.inUse ? 1 : 0) || b.signal - a.signal);
                root.wifiList = res.slice(0, 10);
            }
        }
    }

    Process {
        id: btStateProc
        command: ["bluetoothctl", "show"]
        stdout: StdioCollector {
            onStreamFinished: root.btPowered = /Powered:\s+yes/.test(this.text)
        }
    }

    Process {
        id: btListProc
        command: ["sh", "-c", "bluetoothctl devices Paired | while read -r _ mac name; do conn=$(bluetoothctl info \"$mac\" | grep -q 'Connected: yes' && echo 1 || echo 0); printf '%s|%s|%s\\n' \"$mac\" \"$conn\" \"$name\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const res = [];
                for (const line of this.text.trim().split("\n")) {
                    if (!line) continue;
                    const p = line.split("|");
                    if (p.length >= 3) res.push({ mac: p[0], connected: p[1] === "1", name: p.slice(2).join("|") });
                }
                root.btDevices = res;
            }
        }
    }

    Process {
        id: brightnessReadProc
        stdout: StdioCollector {
            onStreamFinished: {
                const v = parseInt(this.text.trim(), 10);
                if (!isNaN(v) && v >= 0 && v <= 100) root.brightness = v;
            }
        }
    }
    Timer {
        id: brightDebounce
        interval: 120
        property int targetVal: 50
        onTriggered: {
            if (root.screen && root.screen.name) {
                Quickshell.execDetached(["python3", Quickshell.env("HOME") + "/.config/quickshell/main/monitor-brightness.py", root.screen.name, "set", String(targetVal)]);
            }
        }
    }

    Timer {
        interval: 2500
        repeat: true
        running: root.opened
        onTriggered: metricsProc.running = true
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.opened
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: root.closeFlyout()
    }

    ColumnLayout {
        id: flyoutStack
        anchors {
            right: parent.right
            bottom: parent.bottom
            bottomMargin: 12
        }
        width: 360
        spacing: 10

        // Authentic Win11 Quick Settings: slides cleanly up from behind Taskbar seam (zero blur pop)
        transform: Translate {
            y: (1.0 - motion.progress) * (flyoutStack.height + 28)
        }

        // Docked Windows 11 Media Control Card (above Quick Settings when media active)
        Rectangle {
            visible: !!root.player && !!(root.player.trackTitle || root.player.identity)
            Layout.fillWidth: true
            implicitHeight: 104
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8

                Text {
                    text: root.player ? (root.player.identity || "メディア") : ""
                    font.family: Theme.font.ui
                    font.pixelSize: 10
                    color: Theme.color.onSurfaceMuted
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        Layout.preferredWidth: 52
                        Layout.preferredHeight: 52
                        radius: Theme.shape.controlRadius
                        color: Theme.color.surfaceContainerHigh
                        clip: true

                        Image {
                            anchors.fill: parent
                            source: root.player && root.player.trackArtUrl ? root.player.trackArtUrl : ""
                            fillMode: Image.PreserveAspectCrop
                            visible: status === Image.Ready
                        }
                        FluentIcon {
                            anchors.centerIn: parent
                            visible: !(root.player && root.player.trackArtUrl)
                            implicitWidth: 22; implicitHeight: 22
                            name: "music"
                            tint: Theme.color.onSurfaceVariant
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            Layout.fillWidth: true
                            text: root.player ? (root.player.trackTitle || "再生中") : ""
                            font.family: Theme.font.ui
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: Theme.color.onSurface
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            text: root.player ? (root.player.trackArtist || "") : ""
                            font.family: Theme.font.ui
                            font.pixelSize: 12
                            color: Theme.color.onSurfaceVariant
                            elide: Text.ElideRight
                        }
                    }

                    Row {
                        spacing: 2
                        Repeater {
                            model: [
                                { icon: "prev", act: "prev" },
                                { icon: root.player && root.player.isPlaying ? "pause" : "play", act: "play" },
                                { icon: "next", act: "next" }
                            ]
                            delegate: Rectangle {
                                id: mBtn
                                required property var modelData
                                width: 32; height: 32
                                radius: Theme.shape.controlRadius
                                color: mMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                                FluentIcon {
                                    anchors.centerIn: parent
                                    implicitWidth: 14; implicitHeight: 14
                                    name: mBtn.modelData.icon
                                    tint: Theme.color.onSurface
                                }
                                MouseArea {
                                    id: mMouse
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!root.player) return;
                                        if (mBtn.modelData.act === "prev") root.player.previous();
                                        else if (mBtn.modelData.act === "play") root.player.togglePlaying();
                                        else if (mBtn.modelData.act === "next") root.player.next();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Main Windows 11 Quick Settings Flyout Card
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: qsMainCol.implicitHeight
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline
            clip: true

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: qsMainCol
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 0

                // MAIN GRID VIEW
                ColumnLayout {
                    visible: root.subPage === ""
                    Layout.fillWidth: true
                    Layout.margins: 20
                    spacing: 20

                    // 3x2 Windows 11 Quick Toggle Grid (with Authentic Split Buttons on Wi-Fi & Bluetooth!)
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: 12
                        rowSpacing: 16

                        // 1. Wi-Fi / Network Split Button
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            readonly property bool active: root.networkLabel !== "OFF" || root.wifiEnabled

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 48
                                radius: Theme.shape.controlRadius
                                color: parent.active ? Theme.color.primary : Theme.color.surfaceControl
                                border.width: 1
                                border.color: parent.active ? "transparent" : Theme.color.outlineVariant
                                clip: true

                                RowLayout {
                                    anchors.fill: parent
                                    spacing: 0

                                    // Left toggle portion
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        color: wifiLeftMouse.containsMouse
                                            ? (parent.parent.parent.active ? "#18ffffff" : Theme.color.surfaceHover)
                                            : "transparent"

                                        FluentIcon {
                                            anchors.centerIn: parent
                                            implicitWidth: 18; implicitHeight: 18
                                            name: root.networkLabel === "ETH" ? "ethernet" : (parent.parent.parent.parent.active ? "wifi-4" : "wifi-off")
                                            tint: parent.parent.parent.parent.active ? Theme.color.onPrimary : Theme.color.onSurface
                                        }
                                        MouseArea {
                                            id: wifiLeftMouse
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                const next = !root.wifiEnabled;
                                                root.wifiEnabled = next;
                                                Quickshell.execDetached(["nmcli", "radio", "wifi", next ? "on" : "off"]);
                                            }
                                        }
                                    }

                                    // Authentic 1px vertical split divider
                                    Rectangle {
                                        Layout.preferredWidth: 1
                                        Layout.fillHeight: true
                                        color: parent.parent.parent.active ? "#26000000" : Theme.color.outlineVariant
                                    }

                                    // Right chevron subpage trigger
                                    Rectangle {
                                        Layout.preferredWidth: 32
                                        Layout.fillHeight: true
                                        color: wifiRightMouse.containsMouse
                                            ? (parent.parent.parent.active ? "#18ffffff" : Theme.color.surfaceHover)
                                            : "transparent"

                                        FluentIcon {
                                            anchors.centerIn: parent
                                            implicitWidth: 12; implicitHeight: 12
                                            name: "chevron-right"
                                            tint: parent.parent.parent.parent.active ? Theme.color.onPrimary : Theme.color.onSurface
                                        }
                                        MouseArea {
                                            id: wifiRightMouse
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.openWifiSubpage()
                                        }
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: root.networkLabel === "ETH" ? "イーサネット" : "Wi-Fi"
                                font.family: Theme.font.ui
                                font.pixelSize: 12
                                color: Theme.color.onSurface
                                elide: Text.ElideRight
                            }
                        }

                        // 2. Bluetooth Split Button
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 48
                                radius: Theme.shape.controlRadius
                                color: root.btPowered ? Theme.color.primary : Theme.color.surfaceControl
                                border.width: 1
                                border.color: root.btPowered ? "transparent" : Theme.color.outlineVariant
                                clip: true

                                RowLayout {
                                    anchors.fill: parent
                                    spacing: 0

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        color: btLeftMouse.containsMouse
                                            ? (root.btPowered ? "#18ffffff" : Theme.color.surfaceHover)
                                            : "transparent"

                                        FluentIcon {
                                            anchors.centerIn: parent
                                            implicitWidth: 18; implicitHeight: 18
                                            name: "bluetooth"
                                            tint: root.btPowered ? Theme.color.onPrimary : Theme.color.onSurface
                                        }
                                        MouseArea {
                                            id: btLeftMouse
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                const next = !root.btPowered;
                                                root.btPowered = next;
                                                Quickshell.execDetached(["bluetoothctl", "power", next ? "on" : "off"]);
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: 1
                                        Layout.fillHeight: true
                                        color: root.btPowered ? "#26000000" : Theme.color.outlineVariant
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: 32
                                        Layout.fillHeight: true
                                        color: btRightMouse.containsMouse
                                            ? (root.btPowered ? "#18ffffff" : Theme.color.surfaceHover)
                                            : "transparent"

                                        FluentIcon {
                                            anchors.centerIn: parent
                                            implicitWidth: 12; implicitHeight: 12
                                            name: "chevron-right"
                                            tint: root.btPowered ? Theme.color.onPrimary : Theme.color.onSurface
                                        }
                                        MouseArea {
                                            id: btRightMouse
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.openBtSubpage()
                                        }
                                    }
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: "Bluetooth"
                                font.family: Theme.font.ui
                                font.pixelSize: 12
                                color: Theme.color.onSurface
                            }
                        }

                        // 3-6. Standard Fluent Toggle Tiles
                        Repeater {
                            model: [
                                {
                                    id: "nightlight",
                                    label: "夜間モード",
                                    icon: "night-light",
                                    active: !!(root.shellState && root.shellState.nightLightActive)
                                },
                                {
                                    id: "dnd",
                                    label: "応答不可",
                                    icon: "bell-off",
                                    active: !!(root.shellState && root.shellState.doNotDisturb)
                                },
                                {
                                    id: "caffeine",
                                    label: "スリープ防止",
                                    icon: "caffeine",
                                    active: !!(root.shellState && root.shellState.caffeineActive)
                                },
                                {
                                    id: "capture",
                                    label: "切り取り領域",
                                    icon: "snip",
                                    active: false
                                }
                            ]

                            delegate: ColumnLayout {
                                id: tileCol
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 6

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 48
                                    radius: Theme.shape.controlRadius
                                    color: tileCol.modelData.active
                                        ? (tileMouse.containsMouse ? Theme.color.primaryHover : Theme.color.primary)
                                        : (tileMouse.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl)
                                    border.width: 1
                                    border.color: tileCol.modelData.active ? "transparent" : "#1cffffff"
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                    FluentIcon {
                                        anchors.centerIn: parent
                                        implicitWidth: 18; implicitHeight: 18
                                        name: tileCol.modelData.icon
                                        tint: tileCol.modelData.active ? Theme.color.onPrimary : Theme.color.onSurface
                                    }

                                    MouseArea {
                                        id: tileMouse
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const id = tileCol.modelData.id;
                                            if (id === "nightlight" && root.shellState) root.shellState.toggleNightLight();
                                            else if (id === "dnd" && root.shellState) root.shellState.doNotDisturb = !root.shellState.doNotDisturb;
                                            else if (id === "caffeine" && root.shellState) root.shellState.toggleCaffeine();
                                            else if (id === "capture" && root.shellState) {
                                                root.closeFlyout();
                                                root.shellState.openCapture("screenshot");
                                            }
                                        }
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: tileCol.modelData.label
                                    font.family: Theme.font.ui
                                    font.pixelSize: 12
                                    color: Theme.color.onSurface
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }

                    // Brightness Slider Row (shown when monitor supports DDC/backlight)
                    RowLayout {
                        visible: root.brightness >= 0
                        Layout.fillWidth: true
                        spacing: 12

                        Item {
                            width: 30; height: 30
                            FluentIcon { anchors.centerIn: parent; implicitWidth: 18; implicitHeight: 18; name: "brightness"; tint: Theme.color.onSurface }
                        }

                        Item {
                            id: brightTrack
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28
                            readonly property real fraction: Math.max(0, Math.min(1, root.brightness / 100))

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width; height: 4; radius: 2
                                color: "#36ffffff"
                                Rectangle { width: parent.width * brightTrack.fraction; height: parent.height; radius: 2; color: Theme.color.primary }
                            }
                            Rectangle {
                                x: Math.max(0, Math.min(parent.width - width, brightTrack.fraction * parent.width - width / 2))
                                anchors.verticalCenter: parent.verticalCenter
                                width: 18; height: 18; radius: 9
                                color: "#454545"; border.width: 1; border.color: "#22ffffff"
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: brightMouse.pressed ? 8 : (brightMouse.containsMouse ? 12 : 10)
                                    height: width; radius: width / 2
                                    color: Theme.color.primary
                                    Behavior on width { NumberAnimation { duration: Theme.motion.fast } }
                                }
                            }
                            MouseArea {
                                id: brightMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                function applyX(mx) {
                                    const pct = Math.max(5, Math.min(100, Math.round((mx / Math.max(1, width)) * 100)));
                                    root.brightness = pct;
                                    brightDebounce.targetVal = pct;
                                    brightDebounce.restart();
                                }
                                onPressed: mouse => applyX(mouse.x)
                                onPositionChanged: mouse => { if (pressed) applyX(mouse.x); }
                            }
                        }

                        Item { width: 30; height: 30 }
                    }

                    // Volume Slider Row (Speaker + Fluent Slider + Output Selector Button)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 30; height: 30
                            radius: Theme.shape.controlRadius
                            color: muteBtnMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                            FluentIcon {
                                anchors.centerIn: parent
                                implicitWidth: 18; implicitHeight: 18
                                name: root.volumeMuted || root.volumePercent <= 0
                                    ? "volume-mute"
                                    : root.volumePercent < 34 ? "volume-1" : root.volumePercent < 67 ? "volume-2" : "volume-3"
                                tint: Theme.color.onSurface
                            }
                            MouseArea {
                                id: muteBtnMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleVolumeMute()
                            }
                        }

                        Item {
                            id: volTrackArea
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28
                            readonly property real fraction: root.volumeMuted ? 0 : Math.max(0, Math.min(1, root.volumePercent / 100))

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width; height: 4; radius: 2
                                color: "#36ffffff"
                                Rectangle { width: parent.width * volTrackArea.fraction; height: parent.height; radius: 2; color: Theme.color.primary }
                            }

                            Rectangle {
                                x: Math.max(0, Math.min(parent.width - width, volTrackArea.fraction * parent.width - width / 2))
                                anchors.verticalCenter: parent.verticalCenter
                                width: 20; height: 20; radius: 10
                                color: "#454545"; border.width: 1; border.color: "#2cffffff"
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: volSliderMouse.pressed ? 9 : (volSliderMouse.containsMouse ? 14 : 12)
                                    height: width; radius: width / 2
                                    color: Theme.color.primary
                                    Behavior on width { NumberAnimation { duration: Theme.motion.fast } }
                                }
                            }

                            MouseArea {
                                id: volSliderMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                function updateFromX(mx) { root.setVolumePercent((mx / Math.max(1, width)) * 100); }
                                onPressed: mouse => updateFromX(mouse.x)
                                onPositionChanged: mouse => { if (pressed) updateFromX(mouse.x); }
                            }
                        }

                        // Sound Output Selector Button (Win11 right-side audio mixer button)
                        Rectangle {
                            width: 30; height: 30
                            radius: Theme.shape.controlRadius
                            color: outSelMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                            FluentIcon {
                                anchors.centerIn: parent
                                implicitWidth: 16; implicitHeight: 16
                                name: "sound-output"
                                tint: Theme.color.onSurface
                            }
                            MouseArea {
                                id: outSelMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.subPage = "audio"
                            }
                        }
                    }
                }

                // SUBPAGE VIEW (Wi-Fi / Bluetooth / Sound Output)
                ColumnLayout {
                    visible: root.subPage !== ""
                    Layout.fillWidth: true
                    Layout.margins: 16
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            width: 30; height: 30; radius: Theme.shape.controlRadius
                            color: subBackMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                            FluentIcon { anchors.centerIn: parent; implicitWidth: 14; implicitHeight: 14; name: "chevron-left"; tint: Theme.color.onSurface }
                            MouseArea {
                                id: subBackMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.subPage = ""
                            }
                        }

                        Text {
                            text: root.subPage === "wifi" ? "Wi-Fi"
                                : root.subPage === "bluetooth" ? "Bluetooth"
                                : "サウンド出力"
                            font.family: Theme.font.ui
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            color: Theme.color.onSurface
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            visible: root.subPage === "wifi" || root.subPage === "bluetooth"
                            width: 28; height: 28; radius: Theme.shape.controlRadius
                            color: subRefMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                            FluentIcon { anchors.centerIn: parent; implicitWidth: 14; implicitHeight: 14; name: "refresh"; tint: Theme.color.onSurfaceVariant }
                            MouseArea {
                                id: subRefMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.subPage === "wifi" && !wifiListProc.running) wifiListProc.running = true;
                                    if (root.subPage === "bluetooth" && !btListProc.running) btListProc.running = true;
                                }
                            }
                        }
                    }

                    // Wi-Fi list
                    ListView {
                        visible: root.subPage === "wifi"
                        Layout.fillWidth: true
                        Layout.preferredHeight: 220
                        clip: true
                        spacing: 4
                        model: root.wifiList
                        delegate: Rectangle {
                            id: wRow
                            required property var modelData
                            width: ListView.view.width
                            height: 44
                            radius: Theme.shape.controlRadius
                            color: wMouse.containsMouse ? Theme.color.surfaceHover : (modelData.inUse ? Theme.color.surfaceActive : "transparent")

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "wifi-4"; tint: wRow.modelData.inUse ? Theme.color.primary : Theme.color.onSurface }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 1
                                    Text { text: wRow.modelData.ssid; font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface; elide: Text.ElideRight; Layout.fillWidth: true }
                                    Text { text: wRow.modelData.inUse ? "接続済み · セキュリティ保護あり" : (wRow.modelData.signal + "%"); font.family: Theme.font.ui; font.pixelSize: 10; color: Theme.color.onSurfaceMuted }
                                }
                            }
                            MouseArea {
                                id: wMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Quickshell.execDetached(["nmcli", "device", "wifi", "connect", wRow.modelData.ssid]);
                                    root.subPage = "";
                                }
                            }
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: root.wifiList.length === 0
                            text: "Wi-Fi ネットワークを検出できません"
                            font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurfaceMuted
                        }
                    }

                    // Bluetooth list
                    ListView {
                        visible: root.subPage === "bluetooth"
                        Layout.fillWidth: true
                        Layout.preferredHeight: 220
                        clip: true
                        spacing: 4
                        model: root.btDevices
                        delegate: Rectangle {
                            id: bRow
                            required property var modelData
                            width: ListView.view.width
                            height: 44
                            radius: Theme.shape.controlRadius
                            color: bMouse.containsMouse ? Theme.color.surfaceHover : (modelData.connected ? Theme.color.surfaceActive : "transparent")

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "bluetooth"; tint: bRow.modelData.connected ? Theme.color.primary : Theme.color.onSurface }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 1
                                    Text { text: bRow.modelData.name; font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface; elide: Text.ElideRight; Layout.fillWidth: true }
                                    Text { text: bRow.modelData.connected ? "接続済み" : "ペアリング済み"; font.family: Theme.font.ui; font.pixelSize: 10; color: Theme.color.onSurfaceMuted }
                                }
                            }
                            MouseArea {
                                id: bMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const act = bRow.modelData.connected ? "disconnect" : "connect";
                                    Quickshell.execDetached(["bluetoothctl", act, bRow.modelData.mac]);
                                    root.subPage = "";
                                }
                            }
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: root.btDevices.length === 0
                            text: "ペアリング済みデバイスがありません"
                            font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurfaceMuted
                        }
                    }

                    // Audio Output & Mic Control Subpage
                    ColumnLayout {
                        visible: root.subPage === "audio"
                        Layout.fillWidth: true
                        Layout.preferredHeight: 200
                        spacing: 8

                        Text {
                            text: "出力デバイス"
                            font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurfaceVariant
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 48
                            radius: Theme.shape.controlRadius
                            color: Theme.color.surfaceActive
                            border.width: 1
                            border.color: "#4460cdff"

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "volume-3"; tint: Theme.color.primary }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 1
                                    Text {
                                        Layout.fillWidth: true
                                        text: (root.shellState && root.shellState.sink) ? (root.shellState.sink.description || root.shellState.sink.name || "既定のオーディオ出力") : "既定のオーディオ出力"
                                        font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface; elide: Text.ElideRight
                                    }
                                    Text {
                                        text: "音量 " + root.volumePercent + "%" + (root.volumeMuted ? " (ミュート)" : "")
                                        font.family: Theme.font.ui; font.pixelSize: 10; color: Theme.color.onSurfaceMuted
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 42
                            radius: Theme.shape.controlRadius
                            color: micRowMouse.containsMouse ? Theme.color.surfaceCardHover : Theme.color.surfaceCard
                            border.width: 1; border.color: Theme.color.outlineVariant

                            RowLayout {
                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                FluentIcon {
                                    implicitWidth: 16; implicitHeight: 16
                                    name: (root.shellState && root.shellState.micMuted) ? "mic-off" : "mic"
                                    tint: (root.shellState && root.shellState.micMuted) ? Theme.color.error : Theme.color.onSurface
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: (root.shellState && root.shellState.micMuted) ? "マイク: ミュート中" : "マイク: オン"
                                    font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface
                                }
                            }
                            MouseArea {
                                id: micRowMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: if (root.shellState) root.shellState.toggleMicMute()
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // Bottom Slab Footer (Authentic Windows 11: Edit pencil + Settings gear only, no Linux CPU/RAM readout)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 48
                    color: Theme.color.surfaceFooter

                    Rectangle {
                        anchors { left: parent.left; right: parent.right; top: parent.top }
                        height: 1
                        color: Theme.color.outlineVariant
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 12
                        spacing: 4

                        Item { Layout.fillWidth: true }

                        // Edit Quick Settings (Pencil) Button
                        Rectangle {
                            width: 34; height: 34
                            radius: Theme.shape.controlRadius
                            color: qsEditMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                            FluentIcon {
                                anchors.centerIn: parent
                                implicitWidth: 15; implicitHeight: 15
                                name: "edit"
                                tint: Theme.color.onSurface
                            }
                            MouseArea {
                                id: qsEditMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.closeFlyout();
                                    if (root.shellState) root.shellState.openSettingsPage(root.screen, 3);
                                }
                            }
                        }

                        // Settings Gear Button
                        Rectangle {
                            width: 34; height: 34
                            radius: Theme.shape.controlRadius
                            color: qsSettingsMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                            FluentIcon {
                                anchors.centerIn: parent
                                implicitWidth: 16; implicitHeight: 16
                                name: "settings"
                                tint: Theme.color.onSurface
                            }
                            MouseArea {
                                id: qsSettingsMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.closeFlyout();
                                    if (root.shellState) root.shellState.openSettingsPage(root.screen, 0);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
