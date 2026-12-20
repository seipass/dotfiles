import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "Theme.js" as Theme

ColumnLayout {
    id: root
    spacing: 10
    property string selected: ""
    property bool muted: true
    property int targetFps: 30
    signal chosen(string path)
    signal muteToggled(bool muted)
    signal fpsChosen(int fps)

    property int tabIndex: 0 // 0 = Media (Pictures/Videos), 1 = Wallpaper Engine
    property var localMedia: []
    property var workshopItems: []
    property bool loading: false

    readonly property var activeItems: tabIndex === 0 ? localMedia : workshopItems

    function refresh() {
        if (scanner.running) return;
        loading = true;
        scanner.command = ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/we-helper.py", "list"];
        scanner.running = true;
    }

    Process {
        id: scanner
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text.trim());
                    root.localMedia = Array.isArray(data.localMedia) ? data.localMedia : [];
                    root.workshopItems = Array.isArray(data.workshop) ? data.workshop : [];
                } catch (e) {
                    console.warn("[WallpaperBrowser] parse error:", e);
                }
                root.loading = false;
            }
        }
        onExited: root.loading = false
    }

    Component.onCompleted: refresh()

    // --- Tab Selector + Refresh ---
    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        Repeater {
            model: [
                { label: "Media (" + root.localMedia.length + ")", idx: 0 },
                { label: "Wallpaper Engine (" + root.workshopItems.length + ")", idx: 1 }
            ]
            delegate: Rectangle {
                required property var modelData
                readonly property bool isActive: root.tabIndex === modelData.idx
                Layout.fillWidth: true
                height: 30
                radius: 15
                color: isActive ? LivePalette.color.primaryContainer
                                : tabMouse.containsMouse ? LivePalette.color.surfaceContainerHigh
                                : LivePalette.color.surfaceContainer
                border.width: 1
                border.color: isActive ? LivePalette.color.primary : Qt.alpha(LivePalette.color.onSurface, 0.08)
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                Text {
                    anchors.centerIn: parent
                    text: modelData.label
                    font.pixelSize: 11
                    font.weight: isActive ? Font.DemiBold : Font.Medium
                    color: isActive ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                }
                MouseArea {
                    id: tabMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.tabIndex = modelData.idx
                }
            }
        }

        Rectangle {
            width: 30; height: 30
            radius: 15
            color: refreshMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer
            border.width: 1
            border.color: Qt.alpha(LivePalette.color.onSurface, 0.08)

            SymbolIcon {
                anchors.centerIn: parent
                iconName: "view-refresh-symbolic"
                width: 14; height: 14
                tint: LivePalette.color.onSurfaceVariant
                RotationAnimator on rotation {
                    from: 0; to: 360; duration: 750
                    loops: Animation.Infinite
                    running: root.loading
                }
            }
            MouseArea {
                id: refreshMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.refresh()
            }
        }
    }

    // --- Live Wallpaper Controls (Audio Mute + FPS cap) ---
    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        Rectangle {
            height: 26
            Layout.preferredWidth: muteRow.implicitWidth + 16
            radius: 13
            color: root.muted ? LivePalette.color.surfaceContainer : LivePalette.color.primaryContainer
            border.width: 1
            border.color: root.muted ? Qt.alpha(LivePalette.color.onSurface, 0.08) : LivePalette.color.primary

            Row {
                id: muteRow
                anchors.centerIn: parent
                spacing: 5
                SymbolIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: root.muted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
                    width: 13; height: 13
                    tint: root.muted ? LivePalette.color.onSurfaceVariant : LivePalette.color.primary
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.muted ? "Muted" : "Audio On"
                    font.pixelSize: 11
                    color: root.muted ? LivePalette.color.onSurfaceVariant : LivePalette.color.primary
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.muteToggled(!root.muted)
            }
        }

        Item { Layout.fillWidth: true }

        Text {
            text: "FPS"
            font.pixelSize: 11
            color: LivePalette.color.onSurfaceVariant
        }

        Repeater {
            model: [24, 30, 60]
            delegate: Rectangle {
                required property int modelData
                readonly property bool isSel: root.targetFps === modelData
                width: 34; height: 24
                radius: 12
                color: isSel ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                border.width: 1
                border.color: isSel ? LivePalette.color.primary : Qt.alpha(LivePalette.color.onSurface, 0.08)
                Text {
                    anchors.centerIn: parent
                    text: String(modelData)
                    font.pixelSize: 10
                    font.weight: isSel ? Font.DemiBold : Font.Normal
                    color: isSel ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.fpsChosen(modelData)
                }
            }
        }
    }

    Label {
        visible: !root.loading && root.activeItems.length === 0
        text: root.tabIndex === 0
            ? "No images or videos in ~/Pictures or ~/Videos"
            : "No Wallpaper Engine items found in Steam Workshop or ~/Pictures/WallpaperEngine"
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
        color: LivePalette.color.onSurfaceVariant
    }

    GridView {
        id: grid
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        cellWidth: Math.max(120, width / 2)
        cellHeight: 116
        model: root.activeItems

        delegate: Item {
            id: tile
            required property var modelData
            readonly property string itemPath: modelData.path || ""
            readonly property string itemTitle: modelData.title || modelData.name || ""
            readonly property string itemPreview: modelData.preview || ""
            readonly property string itemBadge: {
                const t = (modelData.type || modelData.kind || "").toLowerCase();
                if (t === "scene") return "SCENE";
                if (t === "web") return "WEB";
                if (t === "video") return "VIDEO";
                return "";
            }
            readonly property bool isSelected: root.selected === itemPath
            width: grid.cellWidth
            height: grid.cellHeight

            Rectangle {
                anchors.fill: parent
                anchors.margins: 4
                radius: wpMouse.pressed ? 10 : (tile.isSelected ? 20 : 14)
                color: LivePalette.color.surfaceContainer
                border.width: tile.isSelected ? 2 : 1
                border.color: tile.isSelected ? LivePalette.color.primary
                            : wpMouse.containsMouse ? Qt.alpha(LivePalette.color.primary, 0.5)
                            : Qt.alpha(LivePalette.color.onSurface, 0.08)
                clip: true
                scale: wpMouse.pressed ? 0.95 : 1.0
                Behavior on radius { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                Behavior on border.color { ColorAnimation { duration: Theme.motion.fast } }
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                Image {
                    anchors.fill: parent
                    anchors.margins: tile.isSelected ? 2 : 1
                    source: tile.itemPreview
                    sourceSize.width: 320
                    sourceSize.height: 180
                    asynchronous: true
                    fillMode: Image.PreserveAspectCrop
                    clip: true
                }

                // Type badge (SCENE / VIDEO / WEB)
                Rectangle {
                    visible: tile.itemBadge.length > 0
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 6
                    height: 18
                    width: badgeTxt.implicitWidth + 10
                    radius: 9
                    color: Qt.alpha(LivePalette.color.surface, 0.82)
                    border.width: 1
                    border.color: Qt.alpha(LivePalette.color.primary, 0.45)

                    Text {
                        id: badgeTxt
                        anchors.centerIn: parent
                        text: tile.itemBadge
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        color: LivePalette.color.primary
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 24
                    color: Qt.alpha(LivePalette.color.surface, 0.78)

                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: Text.AlignVCenter
                        text: tile.itemTitle
                        font.pixelSize: 11
                        color: tile.isSelected ? LivePalette.color.primary : LivePalette.color.onSurface
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: wpMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    Accessible.name: tile.itemTitle
                    onClicked: root.chosen(tile.itemPath)
                }
            }
        }
        ScrollBar.vertical: ScrollBar {}
    }
}
