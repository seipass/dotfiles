import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "Theme.js" as Theme

Item {
    id: root
    property var paletteColors: LivePalette.color

    Item { id: uiFont; visible: false; readonly property int status: 0; readonly property string name: "Noto Sans CJK JP" }
    readonly property string uiFontFamily: uiFont.status === FontLoader.Ready ? uiFont.name : Theme.font.ui

    implicitWidth: rowLay.implicitWidth
    implicitHeight: 26

    property int officialPercent: -1
    property int rawPercent: -1
    property int voltageRaw: -1
    property bool charging: false
    property string processOutput: ""
    property string processError: ""
    property string errorMessage: ""

    function refreshBattery() {
        if (batteryProcess.running)
            return;
        errorMessage = "";
        processError = "";
        batteryProcess.running = true;
    }

    function applyReport(jsonText) {
        try {
            const report = JSON.parse(jsonText);
            const official = Number(report.voltage_based_estimate_percent);
            const raw = Number(report.battery_raw_percent);
            const voltage = Number(report.battery_voltage_raw);
            if (!isFinite(official) || !isFinite(raw) || !isFinite(voltage))
                throw new Error("battery fields are missing");

            officialPercent = official;
            rawPercent = raw;
            voltageRaw = voltage;
            charging = Boolean(report.charging);
            errorMessage = "";
        } catch (error) {
            errorMessage = "Invalid battery response: " + error;
            console.warn(errorMessage);
        }
    }

    Process {
        id: batteryProcess
        command: ["python3", Quickshell.env("HOME") + "/vm600pe-battery.py", "--json"]

        stdout: StdioCollector {
            onStreamFinished: root.processOutput = this.text.trim()
        }
        stderr: StdioCollector {
            onStreamFinished: root.processError = this.text.trim()
        }

        onExited: function(exitCode, exitStatus) {
            if (exitCode === 0)
                root.applyReport(root.processOutput);
            else {
                root.errorMessage = root.processError || "Battery query exited with code " + exitCode;
                console.warn(root.errorMessage);
            }
            root.processOutput = "";
            root.processError = "";
        }
    }

    Timer {
        interval: 60000
        repeat: true
        running: true
        onTriggered: root.refreshBattery()
    }

    Component.onCompleted: refreshBattery()

    RowLayout {
        id: rowLay
        anchors.fill: parent
        spacing: 5

        SymbolIcon {
            implicitWidth: 14
            implicitHeight: 14
            iconName: root.errorMessage ? "battery-missing-symbolic"
                : root.charging ? "battery-full-charging-symbolic"
                : root.officialPercent <= 20 ? "battery-caution-symbolic"
                : "battery-good-symbolic"
            tint: root.errorMessage ? root.paletteColors.onSurfaceVariant
                : root.charging ? root.paletteColors.primary
                : root.officialPercent <= 20 ? root.paletteColors.error
                : root.paletteColors.primary
        }

        Text {
            Layout.fillWidth: true
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            font.family: root.uiFontFamily
            font.pixelSize: 11
            font.weight: Font.Medium
            color: root.errorMessage ? root.paletteColors.onSurfaceVariant : root.paletteColors.onSurface
            text: root.errorMessage
                ? "Battery offline"
                : root.charging
                    ? "Charging"
                    : root.officialPercent < 0 || root.rawPercent < 0
                        ? "Battery —"
                        : root.officialPercent + "% · Raw " + root.rawPercent + "%"
        }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.refreshBattery()
    }
}
