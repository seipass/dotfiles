import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

ColumnLayout {
    id: root
    property var shellState
    spacing: 10
    property string copiedKey: ""
    property string filterMode: "all" // "all" | "text" | "image" | "pinned"

    readonly property var rawEntries: root.shellState ? (root.shellState.clipboardHistory || []) : []
    readonly property int textCount: rawEntries.filter(e => e && e.type !== "image").length
    readonly property int imageCount: rawEntries.filter(e => e && e.type === "image").length
    readonly property int pinnedCount: rawEntries.filter(e => e && e.pinned).length
    readonly property int unpinnedCount: rawEntries.length - pinnedCount

    readonly property var filteredEntries: {
        const q = searchField.text.trim().toLowerCase();
        return rawEntries.filter(item => {
            if (!item) return false;
            if (filterMode === "text" && item.type === "image") return false;
            if (filterMode === "image" && item.type !== "image") return false;
            if (filterMode === "pinned" && !item.pinned) return false;
            if (!q) return true;
            if (item.type === "image") {
                const meta = ("image " + (item.mime || "") + " " + (item.width || "") + "x" + (item.height || "")).toLowerCase();
                return meta.includes(q);
            }
            return (item.text || "").toLowerCase().includes(q);
        });
    }

    function entryKey(entry) {
        if (!entry) return "";
        return entry.type === "image"
            ? ("img:" + (entry.id || entry.path || ""))
            : ("txt:" + (entry.text || ""));
    }

    function formatSize(bytes) {
        const b = Number(bytes) || 0;
        if (b >= 1048576) return (b / 1048576).toFixed(1) + " MB";
        if (b >= 1024) return Math.round(b / 1024) + " KB";
        return b + " B";
    }

    function formatMime(mime) {
        const parts = String(mime || "image/png").split("/");
        return (parts.length > 1 ? parts[1] : parts[0]).toUpperCase();
    }

    Timer {
        id: copiedReset
        interval: 1200
        onTriggered: root.copiedKey = ""
    }

    // Header count + Clear unpinned
    RowLayout {
        Layout.fillWidth: true
        Text {
            text: "History (" + root.filteredEntries.length
                + (root.filteredEntries.length !== root.rawEntries.length ? " / " + root.rawEntries.length : "") + ")"
            font.pixelSize: 12
            font.weight: Font.DemiBold
            color: LivePalette.color.onSurfaceVariant
        }
        Item { Layout.fillWidth: true }
        SettingsActionButton {
            visible: root.unpinnedCount > 0
            implicitHeight: 30
            horizontalPadding: 12
            text: root.pinnedCount > 0 ? "Clear unpinned" : "Clear"
            onClicked: if (root.shellState) root.shellState.clearClipboard()
        }
    }

    // Inline Search Bar (borderless M3 tonal pill)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 40
        radius: searchField.activeFocus ? 14 : 20
        color: searchField.activeFocus
            ? LivePalette.color.surfaceContainerHigh
            : LivePalette.color.surfaceContainer
        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 8
            spacing: 8

            SymbolIcon {
                implicitWidth: 15; implicitHeight: 15
                iconName: "edit-find-symbolic"
                tint: searchField.activeFocus ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
            }

            TextField {
                id: searchField
                Layout.fillWidth: true
                placeholderText: "履歴を検索（テキスト・画像形式）…"
                font.pixelSize: 12
                leftPadding: 0; rightPadding: 0
                color: LivePalette.color.onSurface
                placeholderTextColor: LivePalette.color.onSurfaceVariant
                background: Item {}
            }

            Rectangle {
                visible: searchField.text.length > 0
                Layout.preferredWidth: 24; Layout.preferredHeight: 24
                radius: 12
                color: clearSearchMouse.containsMouse ? LivePalette.color.surface : "transparent"
                SymbolIcon {
                    anchors.centerIn: parent
                    implicitWidth: 12; implicitHeight: 12
                    iconName: "window-close-symbolic"
                    tint: LivePalette.color.onSurfaceVariant
                }
                MouseArea {
                    id: clearSearchMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: searchField.text = ""
                }
            }
        }
    }

    // Filter Chips (All / Text / Image / Pinned)
    RowLayout {
        Layout.fillWidth: true
        spacing: 6

        Repeater {
            model: [
                { key: "all",    label: "All",    count: root.rawEntries.length },
                { key: "text",   label: "Text",   count: root.textCount },
                { key: "image",  label: "Image",  count: root.imageCount },
                { key: "pinned", label: "Pinned", count: root.pinnedCount }
            ]
            delegate: Rectangle {
                id: fChip
                required property var modelData
                readonly property bool selected: root.filterMode === modelData.key
                Layout.fillWidth: true
                implicitHeight: 30
                radius: fChipMouse.pressed ? 8 : (selected ? 10 : 15)
                color: selected ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                scale: fChipMouse.pressed ? 0.93 : 1.0
                Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                Rectangle {
                    anchors.fill: parent; radius: parent.radius; color: LivePalette.color.onSurface
                    opacity: fChipMouse.pressed ? 0.12 : (fChipMouse.containsMouse ? 0.07 : 0)
                    Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                }

                Text {
                    anchors.centerIn: parent
                    text: fChip.modelData.count > 0
                        ? (fChip.modelData.label + " " + fChip.modelData.count)
                        : fChip.modelData.label
                    font.pixelSize: 11
                    font.weight: fChip.selected ? Font.DemiBold : Font.Medium
                    color: fChip.selected ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                }
                MouseArea {
                    id: fChipMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.filterMode = fChip.modelData.key
                }
            }
        }
    }

    Text {
        Layout.fillWidth: true
        text: "ピン留めした項目は Clear 後も残ります（Win + V でカーソル付近に表示）"
        font.pixelSize: 10
        color: LivePalette.color.onSurfaceVariant
    }

    ListView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 6
        model: root.filteredEntries
        ScrollBar.vertical: ScrollBar {}
        add: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.motion.fast; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard }
        }
        displaced: Transition {
            NumberAnimation { properties: "y"; duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
        }

        delegate: Rectangle {
            id: entryCard
            required property var modelData
            required property int index
            readonly property bool isImage: modelData.type === "image"
            readonly property bool isPinned: !!modelData.pinned
            readonly property string key: root.entryKey(modelData)
            readonly property bool isCopied: root.copiedKey !== "" && root.copiedKey === key
            readonly property bool hovered: clipMouse.containsMouse || pinActMouse.containsMouse || delActMouse.containsMouse

            width: ListView.view.width - 4
            implicitHeight: isImage ? 80 : 56
            radius: clipMouse.pressed ? 14 : (isCopied ? 24 : 18)
            color: isCopied
                ? LivePalette.color.primaryContainer
                : (isPinned ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer)
            scale: clipMouse.pressed ? 0.97 : 1.0
            Behavior on radius { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: LivePalette.color.onSurface
                opacity: clipMouse.pressed ? 0.12 : clipMouse.containsMouse ? 0.06 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
            }

            MouseArea {
                id: clipMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (root.shellState) root.shellState.copyClipboardEntry(entryCard.modelData);
                    root.copiedKey = entryCard.key;
                    copiedReset.restart();
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: entryCard.isImage ? 8 : 12
                anchors.rightMargin: 8
                anchors.topMargin: entryCard.isImage ? 8 : 0
                anchors.bottomMargin: entryCard.isImage ? 8 : 0
                spacing: 8

                // Image Thumbnail
                Rectangle {
                    visible: entryCard.isImage
                    Layout.preferredWidth: 84
                    Layout.preferredHeight: 64
                    radius: 12
                    color: LivePalette.color.surface
                    clip: true

                    Image {
                        anchors.fill: parent
                        source: entryCard.isImage && entryCard.modelData.path ? ("file://" + entryCard.modelData.path) : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        smooth: true
                    }
                }

                // Content column (text snippet OR image metadata)
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 2

                    Text {
                        visible: !entryCard.isImage
                        Layout.fillWidth: true
                        text: (entryCard.modelData.text || "").replace(/\s+/g, " ")
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        font.weight: entryCard.isPinned ? Font.Medium : Font.Normal
                        color: LivePalette.color.onSurface
                        elide: Text.ElideRight
                    }

                    RowLayout {
                        visible: entryCard.isImage
                        spacing: 6
                        Text {
                            text: root.formatMime(entryCard.modelData.mime)
                            font.family: Theme.font.mono
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: LivePalette.color.primary
                        }
                        Text {
                            text: entryCard.isCopied ? "Copied" : (entryCard.modelData.time || "")
                            font.pixelSize: 10
                            font.weight: entryCard.isCopied ? Font.DemiBold : Font.Normal
                            color: entryCard.isCopied ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: entryCard.isImage
                            ? (((entryCard.modelData.width > 0 && entryCard.modelData.height > 0)
                                ? (entryCard.modelData.width + " × " + entryCard.modelData.height + " · ")
                                : "") + root.formatSize(entryCard.modelData.size))
                            : (entryCard.isCopied ? "Copied" : ((entryCard.isPinned ? "Pinned · " : "") + (entryCard.modelData.time || "")))
                        font.family: entryCard.isImage ? Theme.font.mono : "Google Sans Flex"
                        font.pixelSize: 10
                        font.weight: entryCard.isCopied ? Font.DemiBold : Font.Normal
                        color: entryCard.isCopied
                            ? LivePalette.color.primary
                            : (entryCard.isPinned && !entryCard.isImage ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant)
                        elide: Text.ElideRight
                    }
                }

                // Pin & Delete action pair
                Row {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 2

                    Rectangle {
                        width: 28; height: 28; radius: 14
                        opacity: entryCard.isPinned || entryCard.hovered ? 1.0 : 0.42
                        color: entryCard.isPinned
                            ? LivePalette.color.primaryContainer
                            : (pinActMouse.containsMouse ? LivePalette.color.surface : "transparent")
                        scale: pinActMouse.pressed ? 0.88 : 1.0
                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                        SymbolIcon {
                            anchors.centerIn: parent
                            implicitWidth: 13; implicitHeight: 13
                            iconName: "view-pin-symbolic"
                            rotation: entryCard.isPinned ? 0 : 40
                            tint: entryCard.isPinned ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                            Behavior on rotation { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                        }
                        MouseArea {
                            id: pinActMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.shellState) root.shellState.togglePinClipboardEntry(entryCard.modelData)
                        }
                    }

                    Rectangle {
                        width: 28; height: 28; radius: 14
                        opacity: entryCard.hovered ? 1.0 : 0.32
                        color: delActMouse.containsMouse ? LivePalette.color.errorContainer : "transparent"
                        scale: delActMouse.pressed ? 0.88 : 1.0
                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                        SymbolIcon {
                            anchors.centerIn: parent
                            implicitWidth: 13; implicitHeight: 13
                            iconName: "edit-delete-symbolic"
                            tint: delActMouse.containsMouse ? LivePalette.color.error : LivePalette.color.onSurfaceVariant
                        }
                        MouseArea {
                            id: delActMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.shellState) root.shellState.removeClipboardEntry(entryCard.modelData)
                        }
                    }
                }
            }
        }

        Label {
            anchors.centerIn: parent
            visible: parent.count === 0
            text: root.rawEntries.length === 0
                ? "コピーしたテキスト・画像が自動で記録されます"
                : "条件に一致する履歴がありません"
            color: LivePalette.color.onSurfaceVariant
        }
    }
}
