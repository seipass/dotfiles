import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "Theme.js" as Theme

// Authentic WinUI 3 Personalization Wallpaper & Wallpaper Engine Browser
ColumnLayout {
    id: root
    spacing: 10
    property string selected: ""
    property bool muted: true
    property int targetFps: 30
    signal chosen(string path)
    signal muteToggled(bool muted)
    signal fpsChosen(int fps)

    property int tabIndex: 0 // 0 = Local Media, 1 = Wallpaper Engine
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

    // WinUI 3 Segmented Tab Selector + Refresh
    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        Repeater {
            model: [
                { label: "ローカル画像・動画 (" + root.localMedia.length + ")", idx: 0 },
                { label: "Wallpaper Engine (" + root.workshopItems.length + ")", idx: 1 }
            ]
            delegate: Rectangle {
                id: tabTile
                required property var modelData
                readonly property bool isActive: root.tabIndex === modelData.idx
                Layout.fillWidth: true
                height: 32
                radius: Theme.shape.controlRadius
                color: isActive ? Theme.color.surfaceActive
                                : tabMouse.containsMouse ? Theme.color.surfaceHover
                                : Theme.color.surfaceControl
                border.width: 1
                border.color: isActive ? "#38ffffff" : Theme.color.outlineVariant
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                Text {
                    anchors.centerIn: parent
                    text: tabTile.modelData.label
                    font.family: Theme.font.ui
                    font.pixelSize: 13
                    font.weight: tabTile.isActive ? Font.DemiBold : Font.Normal
                    color: Theme.color.onSurface
                }

                Rectangle {
                    visible: tabTile.isActive
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 1 }
                    width: 24; height: 2.5; radius: 1.25
                    color: Theme.color.primary
                }

                MouseArea {
                    id: tabMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.tabIndex = tabTile.modelData.idx
                }
            }
        }

        Rectangle {
            width: 32; height: 32
            radius: Theme.shape.controlRadius
            color: refreshMouse.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
            border.width: 1
            border.color: Theme.color.outlineVariant

            FluentIcon {
                anchors.centerIn: parent
                name: "refresh"
                implicitWidth: 15; implicitHeight: 15
                tint: Theme.color.onSurface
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

    // Live Wallpaper Audio & FPS Controls (WinUI 3 4px controls)
    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        Rectangle {
            height: 28
            Layout.preferredWidth: muteRow.implicitWidth + 16
            radius: Theme.shape.controlRadius
            color: root.muted ? Theme.color.surfaceControl : Theme.color.primaryContainer
            border.width: 1
            border.color: root.muted ? Theme.color.outlineVariant : "#5560cdff"

            Row {
                id: muteRow
                anchors.centerIn: parent
                spacing: 6
                FluentIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: root.muted ? "volume-mute" : "volume-3"
                    implicitWidth: 14; implicitHeight: 14
                    tint: root.muted ? Theme.color.onSurfaceVariant : Theme.color.primary
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.muted ? "壁紙音声: ミュート" : "壁紙音声: オン"
                    font.family: Theme.font.ui
                    font.pixelSize: 12
                    color: root.muted ? Theme.color.onSurface : Theme.color.primary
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
            text: "フレームレート"
            font.family: Theme.font.ui
            font.pixelSize: 12
            color: Theme.color.onSurfaceMuted
        }

        Repeater {
            model: [24, 30, 60]
            delegate: Rectangle {
                id: fpsBtn
                required property int modelData
                readonly property bool isSel: root.targetFps === modelData
                width: 40; height: 26
                radius: Theme.shape.controlRadius
                color: isSel ? Theme.color.primary : Theme.color.surfaceControl
                border.width: isSel ? 0 : 1
                border.color: Theme.color.outlineVariant
                Text {
                    anchors.centerIn: parent
                    text: String(fpsBtn.modelData)
                    font.family: Theme.font.ui
                    font.pixelSize: 12
                    font.weight: fpsBtn.isSel ? Font.DemiBold : Font.Normal
                    color: fpsBtn.isSel ? Theme.color.onPrimary : Theme.color.onSurface
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.fpsChosen(fpsBtn.modelData)
                }
            }
        }
    }

    Text {
        visible: !root.loading && root.activeItems.length === 0
        text: root.tabIndex === 0
            ? "~/Pictures または ~/Videos に壁紙ファイルが見つかりません。"
            : "Steam Workshop または ~/Pictures/WallpaperEngine にアイテムが見つかりません。"
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
        font.family: Theme.font.ui
        font.pixelSize: 13
        color: Theme.color.onSurfaceMuted
    }

    GridView {
        id: grid
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(340, Math.max(126, Math.ceil(root.activeItems.length / Math.max(1, Math.floor(width / 170))) * 116))
        clip: true
        readonly property int cols: Math.max(2, Math.floor(width / 170))
        cellWidth: Math.floor(width / cols)
        cellHeight: 112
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
                radius: Theme.shape.controlRadius
                color: "#1b1b1b"
                border.width: tile.isSelected ? 2 : 1
                border.color: tile.isSelected ? Theme.color.primary
                            : wpMouse.containsMouse ? "#55ffffff"
                            : Theme.color.outlineVariant
                clip: true
                Behavior on border.color { ColorAnimation { duration: Theme.motion.fast } }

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

                Rectangle {
                    visible: tile.itemBadge.length > 0
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 6
                    height: 18
                    width: badgeTxt.implicitWidth + 10
                    radius: 3
                    color: "#cc1a1a1a"
                    border.width: 1
                    border.color: "#44ffffff"

                    Text {
                        id: badgeTxt
                        anchors.centerIn: parent
                        text: tile.itemBadge
                        font.family: Theme.font.ui
                        font.pixelSize: 9
                        font.weight: Font.DemiBold
                        color: Theme.color.primary
                    }
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 24
                    color: "#bd141414"

                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        verticalAlignment: Text.AlignVCenter
                        text: tile.itemTitle
                        font.family: Theme.font.ui
                        font.pixelSize: 11
                        color: tile.isSelected ? Theme.color.primary : Theme.color.onSurface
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
