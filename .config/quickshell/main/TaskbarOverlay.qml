import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

PanelWindow {
    id: root

    property var controller: null
    property var monitor: null
    property bool currentMonitorOnly: false

    property string activeId: ""
    property real anchorY: 0
    property bool tipVisible: false
    property bool menuOpen: false
    property bool closing: false
    property bool allowMoveAnim: false
    property int menuSeq: 0

    readonly property bool shown: tipVisible || menuOpen
    readonly property var entry: root.controller && root.activeId
        ? root.controller.findEntry(root.activeId, root.monitor, root.currentMonitorOnly)
        : null
    readonly property string appTitle: {
        if (!entry) return "";
        if (entry.desktop && entry.desktop.name) return entry.desktop.name;
        return entry.appId || entry.id || "";
    }
    readonly property var entryWindows: entry ? (entry.windows || []) : []
    readonly property bool isPinned: !!(root.controller && entry && root.controller.isPinned(entry.id))
    readonly property bool canPin: !!(entry && entry.desktop)
    readonly property bool canLaunchNew: !!(entry && entry.desktop)
    readonly property string uiFontFamily: uiFont.status === FontLoader.Ready ? uiFont.name : Theme.font.ui

    FontLoader { id: uiFont; source: "fonts/GoogleSansFlex.ttf" }

    function showTooltip(id, centerY) {
        if (menuOpen || !id) return;
        closeTimer.stop();
        closing = false;
        const switching = shown;
        allowMoveAnim = switching;
        activeId = id;
        anchorY = centerY;
        tipVisible = true;
        if (!switching) Qt.callLater(() => { allowMoveAnim = true; });
    }

    function hideTooltip() {
        if (menuOpen || !tipVisible) return;
        tipVisible = false;
        allowMoveAnim = false;
        closing = true;
        closeTimer.restart();
    }

    function openMenu(id, centerY) {
        if (!id) return;
        closeTimer.stop();
        closing = false;
        allowMoveAnim = shown;
        activeId = id;
        anchorY = centerY;
        tipVisible = false;
        menuOpen = true;
        menuSeq++;
        Qt.callLater(() => {
            allowMoveAnim = true;
            card.forceActiveFocus();
        });
    }

    function closeMenu() {
        if (!menuOpen && !tipVisible) return;
        menuOpen = false;
        tipVisible = false;
        allowMoveAnim = false;
        closing = true;
        closeTimer.restart();
    }

    visible: shown || closing
    color: "transparent"
    focusable: menuOpen
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: menuOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    mask: menuOpen ? null : emptyMask
    Region { id: emptyMask; width: 0; height: 0 }

    anchors { left: true; top: true }
    margins.left: Theme.shape.railReservation + 8
    margins.top: {
        const sh = root.screen ? root.screen.height : 1080;
        return Math.max(8, Math.min(sh - implicitHeight - 8, root.anchorY - (root.menuOpen ? 28 : implicitHeight / 2)));
    }
    Behavior on margins.top {
        enabled: root.allowMoveAnim
        NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
    }

    implicitWidth: root.menuOpen ? 288 : Math.min(264, Math.max(140, cardLayout.implicitWidth + 24))
    implicitHeight: cardLayout.implicitHeight + (root.menuOpen ? 24 : 18)
    Behavior on implicitWidth {
        enabled: root.allowMoveAnim
        NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
    }
    Behavior on implicitHeight {
        enabled: root.allowMoveAnim
        NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
    }

    Timer {
        id: closeTimer
        interval: Theme.motion.exit + 20
        onTriggered: {
            root.closing = false;
            if (!root.shown) root.activeId = "";
        }
    }

    HyprlandFocusGrab {
        id: focusGrab
        active: root.menuOpen
        windows: [root]
        onCleared: root.closeMenu()
    }

    onEntryChanged: if (shown && !entry) closeMenu()

    Rectangle {
        id: card
        anchors.fill: parent
        clip: true
        radius: root.menuOpen ? 24 : 16
        color: LivePalette.color.surfaceContainer
        focus: root.menuOpen
        opacity: root.shown ? 1 : 0
        scale: root.shown ? 1.0 : 0.88
        transformOrigin: Item.Left
        transform: Translate {
            x: root.shown ? 0 : -14
            Behavior on x {
                NumberAnimation {
                    duration: root.shown ? Theme.motion.spatial : Theme.motion.exit
                    easing.type: root.shown ? Easing.OutBack : Easing.OutCubic
                    easing.overshoot: root.shown ? Theme.motion.overshootStandard : 0
                }
            }
        }

        Keys.onEscapePressed: root.closeMenu()

        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
        Behavior on opacity { NumberAnimation { duration: root.shown ? Theme.motion.fast : Theme.motion.exit; easing.type: Easing.OutCubic } }
        Behavior on scale {
            NumberAnimation {
                duration: root.shown ? Theme.motion.spatial : Theme.motion.exit
                easing.type: root.shown ? Easing.OutBack : Easing.OutCubic
                easing.overshoot: root.shown ? Theme.motion.overshootStandard : 0
            }
        }

        ColumnLayout {
            id: cardLayout
            anchors {
                left: parent.left; right: parent.right; top: parent.top
                leftMargin: root.menuOpen ? 12 : 12
                rightMargin: root.menuOpen ? 12 : 12
                topMargin: root.menuOpen ? 12 : 9
            }
            spacing: root.menuOpen ? 8 : 4

            // Header: app icon badge + app title & running status
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: root.menuOpen ? 2 : 0
                Layout.rightMargin: root.menuOpen ? 2 : 0
                spacing: 10

                Rectangle {
                    visible: root.menuOpen && !!root.entry
                    Layout.preferredWidth: 38
                    Layout.preferredHeight: 38
                    radius: 12
                    color: LivePalette.color.surfaceContainerHigh

                    IconImage {
                        anchors.centerIn: parent
                        implicitSize: 22
                        source: root.entry
                            ? Quickshell.iconPath(root.entry.desktop ? root.entry.desktop.icon : root.entry.appId, "application-x-executable")
                            : ""
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        text: root.appTitle
                        textFormat: Text.PlainText
                        color: LivePalette.color.onSurface
                        font.family: root.uiFontFamily
                        font.pixelSize: root.menuOpen ? 14 : 13
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5

                        Rectangle {
                            visible: root.entryWindows.length > 0
                            width: 6; height: 6; radius: 3
                            color: LivePalette.color.primary
                        }

                        Text {
                            Layout.fillWidth: true
                            text: {
                                const count = root.entryWindows.length;
                                if (count === 0) return root.isPinned ? "ピン留め済み · 未起動" : "未起動";
                                const onHere = root.monitor
                                    ? root.entryWindows.filter(w => w.monitor?.name === root.monitor.name).length
                                    : count;
                                if (!root.currentMonitorOnly && root.monitor && onHere === 0) {
                                    const mons = [...new Set(root.entryWindows.map(w => w.monitor?.name).filter(Boolean))];
                                    return count + " ウィンドウ · " + (mons.join(", ") || "別モニター");
                                }
                                return count === 1 ? "実行中 · 1 ウィンドウ" : "実行中 · " + count + " ウィンドウ";
                            }
                            textFormat: Text.PlainText
                            color: LivePalette.color.onSurfaceVariant
                            font.family: root.uiFontFamily
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            // Tooltip-only compact window title list
            ColumnLayout {
                Layout.fillWidth: true
                visible: !root.menuOpen && root.entryWindows.length > 0
                spacing: 3

                Repeater {
                    model: !root.menuOpen ? root.entryWindows.slice(0, 3) : []
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            width: 5; height: 5; radius: 3
                            color: modelData.activated ? LivePalette.color.primary : LivePalette.color.outlineVariant
                        }
                        Text {
                            Layout.fillWidth: true
                            text: modelData.title || root.appTitle
                            textFormat: Text.PlainText
                            color: modelData.activated ? LivePalette.color.onSurface : LivePalette.color.onSurfaceVariant
                            font.family: root.uiFontFamily
                            font.pixelSize: 11
                            font.weight: modelData.activated ? Font.Medium : Font.Normal
                            elide: Text.ElideRight
                        }
                        Text {
                            readonly property string monName: modelData.monitor?.name ?? ""
                            visible: !root.currentMonitorOnly && !!root.monitor && !!monName && monName !== root.monitor.name
                            text: monName
                            textFormat: Text.PlainText
                            color: LivePalette.color.primary
                            font.family: root.uiFontFamily
                            font.pixelSize: 10
                            font.weight: Font.Medium
                        }
                    }
                }
                Text {
                    visible: root.entryWindows.length > 3
                    text: "他 +" + (root.entryWindows.length - 3) + " ウィンドウ"
                    color: LivePalette.color.onSurfaceVariant
                    font.family: root.uiFontFamily
                    font.pixelSize: 10
                }
            }

            // Menu mode: grouped active window cards
            Rectangle {
                Layout.fillWidth: true
                visible: root.menuOpen && root.entryWindows.length > 0
                implicitHeight: winListCol.implicitHeight + 8
                radius: 16
                color: LivePalette.color.surfaceContainerHigh

                ColumnLayout {
                    id: winListCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 }
                    spacing: 2

                    Repeater {
                        model: root.menuOpen ? root.entryWindows.slice(0, 6) : []
                        delegate: Rectangle {
                            id: winRow
                            required property var modelData
                            required property int index
                            property bool revealed: false
                            Layout.fillWidth: true
                            Layout.preferredHeight: 36
                            radius: winMouse.pressed ? 9 : 12
                            color: modelData.activated
                                ? Qt.alpha(LivePalette.color.primaryContainer, winMouse.containsMouse ? 0.95 : 0.72)
                                : "transparent"
                            opacity: revealed ? 1 : 0
                            scale: winMouse.pressed ? 0.97 : 1.0
                            transform: Translate {
                                y: winRow.revealed ? 0 : 8
                                Behavior on y { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
                            }

                            Timer {
                                id: winRevealTimer
                                interval: Math.min(winRow.index, 5) * 24
                                onTriggered: winRow.revealed = true
                            }
                            Connections {
                                target: root
                                function onMenuSeqChanged() {
                                    winRow.revealed = false;
                                    if (root.menuOpen) winRevealTimer.restart();
                                }
                            }
                            Component.onCompleted: if (root.menuOpen) winRevealTimer.restart()

                            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
                            Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                            Rectangle {
                                anchors.fill: parent
                                radius: parent.radius
                                visible: !winRow.modelData.activated
                                color: LivePalette.color.onSurface
                                opacity: winMouse.pressed ? 0.12 : (winMouse.containsMouse ? 0.08 : 0)
                                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 5
                                spacing: 8

                                Rectangle {
                                    width: 3
                                    height: winRow.modelData.activated ? 16 : 6
                                    radius: 1.5
                                    color: winRow.modelData.activated ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                    Behavior on height { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack } }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: winRow.modelData.title || root.appTitle
                                    textFormat: Text.PlainText
                                    color: LivePalette.color.onSurface
                                    font.family: root.uiFontFamily
                                    font.pixelSize: 12
                                    font.weight: winRow.modelData.activated ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                }

                                Rectangle {
                                    readonly property string monName: winRow.modelData.monitor?.name ?? ""
                                    visible: !root.currentMonitorOnly && !!root.monitor && !!monName && monName !== root.monitor.name
                                    implicitWidth: monLabel.implicitWidth + 10
                                    implicitHeight: 18
                                    radius: 9
                                    color: Qt.alpha(LivePalette.color.surface, 0.65)

                                    Text {
                                        id: monLabel
                                        anchors.centerIn: parent
                                        text: parent.monName
                                        textFormat: Text.PlainText
                                        color: LivePalette.color.onSurfaceVariant
                                        font.family: root.uiFontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Medium
                                    }
                                }

                                Rectangle {
                                    Layout.preferredWidth: 26
                                    Layout.preferredHeight: 26
                                    radius: closeWinMouse.pressed ? 8 : 13
                                    color: closeWinMouse.containsMouse ? LivePalette.color.errorContainer : "transparent"
                                    scale: closeWinMouse.pressed ? 0.88 : 1.0
                                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack } }
                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack } }
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                    SymbolIcon {
                                        anchors.centerIn: parent
                                        implicitWidth: 14
                                        implicitHeight: 14
                                        iconName: "window-close-symbolic"
                                        tint: closeWinMouse.containsMouse ? LivePalette.color.error : LivePalette.color.onSurfaceVariant
                                    }
                                    MouseArea {
                                        id: closeWinMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: function(ev) {
                                            ev.accepted = true;
                                            if (root.controller) root.controller.closeWindow(winRow.modelData);
                                            if (root.entryWindows.length <= 1) root.closeMenu();
                                        }
                                    }
                                }
                            }

                            MouseArea {
                                id: winMouse
                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: parent.right; rightMargin: 34 }
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.controller) root.controller.focusWindow(winRow.modelData);
                                    root.closeMenu();
                                }
                            }
                        }
                    }
                }
            }

            // Menu mode: expressive action pills
            ColumnLayout {
                Layout.fillWidth: true
                visible: root.menuOpen
                spacing: 6

                Repeater {
                    model: root.menuOpen ? [
                        ...(root.canLaunchNew ? [{ id: "new", icon: "window-new-symbolic", label: "新しいウィンドウを開く", destructive: false, enabled: true }] : []),
                        {
                            id: "pin",
                            icon: root.isPinned ? "list-remove-symbolic" : "view-pin-symbolic",
                            label: !root.canPin ? "固定不可 (.desktop 未検出)" : (root.isPinned ? "固定を解除" : "タスクバーに固定"),
                            destructive: false,
                            enabled: root.canPin
                        },
                        ...(root.entryWindows.length > 0 ? [{
                            id: "close",
                            icon: "window-close-symbolic",
                            label: root.entryWindows.length > 1 ? "すべて終了 (" + root.entryWindows.length + ")" : "終了",
                            destructive: true,
                            enabled: true
                        }] : [])
                    ] : []

                    delegate: Rectangle {
                        id: actionBtn
                        required property var modelData
                        required property int index
                        readonly property bool enabledState: !!modelData.enabled
                        readonly property bool destructive: !!modelData.destructive
                        property bool revealed: false

                        Layout.fillWidth: true
                        Layout.preferredHeight: 42
                        radius: enabledState && actionMouse.pressed ? 11 : 16
                        color: destructive
                            ? Qt.alpha(LivePalette.color.errorContainer, actionMouse.containsMouse ? 0.85 : 0.42)
                            : LivePalette.color.surfaceContainerHigh
                        opacity: revealed ? (enabledState ? 1.0 : 0.55) : 0
                        scale: enabledState && actionMouse.pressed ? 0.965 : 1.0
                        transform: Translate {
                            y: actionBtn.revealed ? 0 : 10
                            Behavior on y { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle } }
                        }

                        Timer {
                            id: actRevealTimer
                            interval: Math.min(root.entryWindows.length, 5) * 18 + Math.min(actionBtn.index, 4) * 28
                            onTriggered: actionBtn.revealed = true
                        }
                        Connections {
                            target: root
                            function onMenuSeqChanged() {
                                actionBtn.revealed = false;
                                if (root.menuOpen) actRevealTimer.restart();
                            }
                        }
                        Component.onCompleted: if (root.menuOpen) actRevealTimer.restart()

                        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                        Behavior on color { ColorAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }

                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            visible: !actionBtn.destructive && actionBtn.enabledState
                            color: LivePalette.color.onSurface
                            opacity: actionMouse.pressed ? 0.14 : (actionMouse.containsMouse ? 0.08 : 0)
                            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 12
                            spacing: 10

                            Rectangle {
                                Layout.preferredWidth: 28
                                Layout.preferredHeight: 28
                                radius: 9
                                scale: actionBtn.enabledState && actionMouse.containsMouse ? 1.08 : 1.0
                                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                color: actionBtn.destructive
                                    ? Qt.alpha(LivePalette.color.error, 0.16)
                                    : (actionBtn.enabledState ? Qt.alpha(LivePalette.color.primaryContainer, 0.78) : "transparent")

                                SymbolIcon {
                                    anchors.centerIn: parent
                                    implicitWidth: 16
                                    implicitHeight: 16
                                    iconName: actionBtn.modelData.icon
                                    tint: actionBtn.destructive
                                        ? LivePalette.color.error
                                        : (actionBtn.enabledState ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant)
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: actionBtn.modelData.label
                                textFormat: Text.PlainText
                                color: actionBtn.destructive
                                    ? LivePalette.color.error
                                    : (actionBtn.enabledState ? LivePalette.color.onSurface : LivePalette.color.onSurfaceVariant)
                                font.family: root.uiFontFamily
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: actionMouse
                            anchors.fill: parent
                            hoverEnabled: actionBtn.enabledState
                            enabled: actionBtn.enabledState
                            cursorShape: actionBtn.enabledState ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                const act = actionBtn.modelData.id;
                                if (act === "new" && root.controller && root.entry) {
                                    root.controller.launchNew(root.entry);
                                } else if (act === "pin" && root.controller && root.entry) {
                                    root.controller.togglePin(root.entry.id);
                                } else if (act === "close" && root.controller && root.entry) {
                                    root.controller.closeWindows(root.entry, root.monitor, root.currentMonitorOnly);
                                }
                                root.closeMenu();
                            }
                        }
                    }
                }
            }
        }
    }
}
