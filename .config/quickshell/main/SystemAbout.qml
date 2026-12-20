import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "Theme.js" as Theme

// Authentic Windows 11 Settings > System > About ("バージョン情報")
ColumnLayout {
    id: root
    property string fontFamily: Theme.font.ui
    property var info: ({ summary: {}, monitors: [], sections: [] })
    property bool failed: false
    property string copiedBadge: ""

    spacing: 16

    function copyToClipboard(text, label) {
        if (!text) return;
        Quickshell.clipboardText = text;
        root.copiedBadge = label || "コピーしました";
        copiedTimer.restart();
    }

    Timer { id: copiedTimer; interval: 1600; onTriggered: root.copiedBadge = "" }

    onVisibleChanged: if (visible) collector.running = true
    Component.onCompleted: if (visible) collector.running = true

    Process {
        id: collector
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/system-info.py"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.info = JSON.parse(text); root.failed = false; }
                catch (_) { root.failed = true; }
            }
        }
        onExited: code => { if (code !== 0) root.failed = true; }
    }

    // Authentic Windows 11 PC Header Banner (Desktop wallpaper thumbnail monitor + Hostname)
    RowLayout {
        Layout.fillWidth: true
        spacing: 18

        // Stylized Windows 11 Bloom Monitor Preview
        Rectangle {
            Layout.preferredWidth: 112
            Layout.preferredHeight: 68
            radius: 4
            color: "#0b1a36"
            border.width: 2
            border.color: "#3c3c3c"
            clip: true

            Rectangle {
                anchors.centerIn: parent
                width: 72; height: 48; radius: 24
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#55c7ff" }
                    GradientStop { position: 0.55; color: "#1976d2" }
                    GradientStop { position: 1.0; color: "#0b2e66" }
                }
            }
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 6
                color: "#aa181818"
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            Text {
                text: (root.info.summary && root.info.summary.hostname) || "DESKTOP-PC"
                font.family: Theme.font.ui
                font.pixelSize: 20
                font.weight: Font.DemiBold
                color: Theme.color.onSurface
            }
            Text {
                text: (root.info.summary && root.info.summary.cpuShort) ? root.info.summary.cpuShort : "PC 仕様を取得中..."
                font.family: Theme.font.ui
                font.pixelSize: 13
                color: Theme.color.onSurfaceMuted
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }

        Text {
            visible: root.copiedBadge !== ""
            text: root.copiedBadge
            font.family: Theme.font.ui
            font.pixelSize: 12
            color: Theme.color.primary
        }
    }

    // "デバイスの仕様" Card (Authentic Windows 11 Settings Expander Card)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: specCol.implicitHeight + 32
        radius: Theme.shape.controlRadius
        color: Theme.color.surfaceCard
        border.width: 1
        border.color: Theme.color.outlineVariant

        ColumnLayout {
            id: specCol
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                FluentIcon { implicitWidth: 18; implicitHeight: 18; name: "display"; tint: Theme.color.onSurface }
                Text {
                    text: "デバイスの仕様"
                    font.family: Theme.font.ui; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.color.onSurface
                    Layout.fillWidth: true
                }
                SettingsActionButton {
                    text: "コピー"
                    onClicked: {
                        const txt = root.info.summary && root.info.summary.fetchText;
                        if (txt) root.copyToClipboard(txt, "コピーしました");
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: Theme.color.divider }

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 24
                rowSpacing: 8

                Repeater {
                    model: {
                        const s = root.info.summary || {};
                        return [
                            { k: "デバイス名", v: s.hostname || "—" },
                            { k: "プロセッサ", v: s.cpuShort || "—" },
                            { k: "実装 RAM", v: s.memory || "—" },
                            { k: "ストレージ", v: s.storage || "—" },
                            { k: "システムの種類", v: (s.arch || "x86_64") + " ベース プロセッサ" },
                            { k: "OS / 環境", v: [s.osPretty, s.hyprland].filter(Boolean).join(" · ") || "Linux" }
                        ];
                    }
                    delegate: RowLayout {
                        required property var modelData
                        Layout.columnSpan: 2
                        Layout.fillWidth: true
                        spacing: 16

                        Text {
                            Layout.preferredWidth: 140
                            text: modelData.k
                            font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurfaceVariant
                        }
                        Text {
                            Layout.fillWidth: true
                            text: modelData.v
                            font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurface
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }

    // Connected Displays Section
    Rectangle {
        visible: (root.info.monitors || []).length > 0
        Layout.fillWidth: true
        implicitHeight: monCol.implicitHeight + 32
        radius: Theme.shape.controlRadius
        color: Theme.color.surfaceCard
        border.width: 1
        border.color: Theme.color.outlineVariant

        ColumnLayout {
            id: monCol
            anchors.fill: parent
            anchors.margins: 16
            spacing: 10

            Text {
                text: "接続中のディスプレイ"
                font.family: Theme.font.ui; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.color.onSurface
            }

            Repeater {
                model: root.info.monitors || []
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 12
                    Text {
                        Layout.preferredWidth: 140
                        text: modelData.name || "Display"
                        font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurfaceVariant
                    }
                    Text {
                        Layout.fillWidth: true
                        text: (modelData.mode || "") + (modelData.description ? (" · " + modelData.description) : "")
                        font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurface
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
