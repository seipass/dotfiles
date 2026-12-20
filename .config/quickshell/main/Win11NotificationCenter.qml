import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

PanelWindow {
    id: root

    property var shellState
    property var panelDate: new Date()
    property bool opened: false
    property bool closing: false
    property bool calendarCollapsed: false
    property date displayedMonth: new Date(new Date().getFullYear(), new Date().getMonth(), 1)
    property int focusMinutes: 25

    readonly property var notifications: shellState ? (shellState.notificationHistory || []) : []
    readonly property bool dnd: !!(shellState && shellState.doNotDisturb)

    function toggle() {
        if (opened) closeFlyout();
        else openFlyout();
    }
    function openFlyout() {
        closeTimer.stop();
        closing = false;
        displayedMonth = new Date(new Date().getFullYear(), new Date().getMonth(), 1);
        opened = true;
        if (shellState) shellState.unreadNotifications = 0;
    }
    function closeFlyout() {
        if (!opened) return;
        opened = false;
        closing = true;
        closeTimer.restart();
    }
    function changeMonth(offset) {
        displayedMonth = new Date(displayedMonth.getFullYear(), displayedMonth.getMonth() + offset, 1);
    }

    readonly property var calendarCells: {
        const y = displayedMonth.getFullYear();
        const m = displayedMonth.getMonth();
        const firstDay = new Date(y, m, 1).getDay();
        const daysInMonth = new Date(y, m + 1, 0).getDate();
        const prevMonthDays = new Date(y, m, 0).getDate();
        const today = new Date();
        const cells = [];

        for (let i = firstDay - 1; i >= 0; --i) {
            cells.push({ day: prevMonthDays - i, current: false, isToday: false });
        }
        for (let d = 1; d <= daysInMonth; ++d) {
            const isToday = (y === today.getFullYear() && m === today.getMonth() && d === today.getDate());
            cells.push({ day: d, current: true, isToday: isToday });
        }
        let nextDay = 1;
        while (cells.length < 42) {
            cells.push({ day: nextDay++, current: false, isToday: false });
        }
        return cells;
    }

    visible: opened || closing
    anchors { left: true; right: true; top: true; bottom: true }
    color: "transparent"
    focusable: opened
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    mask: opened ? null : emptyRegion
    Region { id: emptyRegion; width: 0; height: 0 }

    Timer { id: closeTimer; interval: Theme.motion.exit + 20; onTriggered: root.closing = false }

    MouseArea {
        anchors.fill: parent
        enabled: root.opened
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: root.closeFlyout()
    }

    ColumnLayout {
        anchors {
            right: parent.right
            bottom: parent.bottom
            rightMargin: 12
            bottomMargin: Theme.shape.taskbarHeight + 12
        }
        width: 344
        spacing: 10

        opacity: root.opened ? 1.0 : 0.0
        transform: Translate {
            x: root.opened ? 0 : 28
            Behavior on x {
                NumberAnimation {
                    duration: root.opened ? Theme.motion.emphasized : Theme.motion.exit
                    easing.type: Easing.OutExpo
                }
            }
        }
        Behavior on opacity {
            NumberAnimation {
                duration: root.opened ? Theme.motion.standard : Theme.motion.exit
                easing.type: Easing.OutCubic
            }
        }

        // TOP CARD: Notifications
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(340, Math.max(150, notifCol.implicitHeight + 32))
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline
            clip: true

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: notifCol
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: "通知"
                        font.family: Theme.font.ui
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: Theme.color.onSurface
                    }

                    Item { Layout.fillWidth: true }

                    // DND Toggle Button
                    Rectangle {
                        width: 28; height: 24
                        radius: Theme.shape.controlRadius
                        color: root.dnd ? Theme.color.primary : (dndBtnMouse.containsMouse ? Theme.color.surfaceHover : "#14ffffff")
                        SymbolIcon {
                            anchors.centerIn: parent
                            implicitWidth: 13; implicitHeight: 13
                            iconName: "notifications-disabled-symbolic"
                            tint: root.dnd ? Theme.color.onPrimary : Theme.color.onSurface
                        }
                        MouseArea {
                            id: dndBtnMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.shellState) root.shellState.doNotDisturb = !root.shellState.doNotDisturb
                        }
                    }

                    // Clear All Button
                    Rectangle {
                        visible: root.notifications.length > 0
                        implicitWidth: clearTxt.implicitWidth + 14
                        implicitHeight: 24
                        radius: Theme.shape.controlRadius
                        color: clearBtnMouse.containsMouse ? Theme.color.surfaceHover : "#14ffffff"
                        border.width: 1
                        border.color: Theme.color.outlineVariant
                        Text {
                            id: clearTxt
                            anchors.centerIn: parent
                            text: "すべてクリア"
                            font.family: Theme.font.ui
                            font.pixelSize: 11
                            color: Theme.color.onSurface
                        }
                        MouseArea {
                            id: clearBtnMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.shellState) {
                                    root.shellState.notificationHistory = [];
                                    root.shellState.unreadNotifications = 0;
                                }
                            }
                        }
                    }
                }

                // Empty State
                Item {
                    visible: root.notifications.length === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 80

                    Text {
                        anchors.centerIn: parent
                        text: root.dnd ? "応答不可がオンです" : "新しい通知はありません"
                        font.family: Theme.font.ui
                        font.pixelSize: 12
                        color: Theme.color.onSurfaceVariant
                    }
                }

                // Notification List
                ListView {
                    visible: root.notifications.length > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.maximumHeight: 260
                    clip: true
                    spacing: 8
                    model: root.notifications

                    delegate: Rectangle {
                        id: nCard
                        required property var modelData
                        width: ListView.view.width
                        height: nCol.implicitHeight + 20
                        radius: Theme.shape.cardRadius
                        color: "#2e2e2e"
                        border.width: 1
                        border.color: Theme.color.outlineVariant

                        ColumnLayout {
                            id: nCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: nCard.modelData.app || "通知"
                                    font.family: Theme.font.ui
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: Theme.color.onSurfaceVariant
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: nCard.modelData.time || ""
                                    font.family: Theme.font.ui
                                    font.pixelSize: 10
                                    color: Theme.color.onSurfaceMuted
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: nCard.modelData.title || ""
                                font.family: Theme.font.ui
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                color: Theme.color.onSurface
                                elide: Text.ElideRight
                            }
                            Text {
                                visible: text.length > 0
                                Layout.fillWidth: true
                                text: nCard.modelData.body || ""
                                font.family: Theme.font.ui
                                font.pixelSize: 11
                                color: Theme.color.onSurfaceVariant
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }

        // BOTTOM CARD: Windows 11 Calendar + Focus Session Footer
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: calMainCol.implicitHeight
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline
            clip: true

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: calMainCol
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 0

                // Date Header Bar
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
                    color: Theme.color.surfaceFooter

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 12

                        Text {
                            text: Qt.formatDateTime(root.panelDate, "yyyy年M月d日 (dddd)")
                            font.family: Theme.font.ui
                            font.pixelSize: 13
                            color: Theme.color.onSurface
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            width: 26; height: 26
                            radius: Theme.shape.controlRadius
                            color: collapseMouse.containsMouse ? Theme.color.surfaceHover : "#12ffffff"
                            border.width: 1
                            border.color: Theme.color.outlineVariant
                            SymbolIcon {
                                anchors.centerIn: parent
                                implicitWidth: 12; implicitHeight: 12
                                iconName: root.calendarCollapsed ? "pan-up-symbolic" : "pan-down-symbolic"
                                tint: Theme.color.onSurface
                            }
                            MouseArea {
                                id: collapseMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.calendarCollapsed = !root.calendarCollapsed
                            }
                        }
                    }

                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: 1
                        color: Theme.color.outlineVariant
                    }
                }

                // Calendar Grid Body
                ColumnLayout {
                    visible: !root.calendarCollapsed
                    Layout.fillWidth: true
                    Layout.margins: 16
                    spacing: 10

                    // Month Header + Up/Down Nav Arrows
                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: root.displayedMonth.getFullYear() + "年" + (root.displayedMonth.getMonth() + 1) + "月"
                            font.family: Theme.font.ui
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: Theme.color.onSurface
                        }
                        Item { Layout.fillWidth: true }

                        Rectangle {
                            width: 28; height: 28; radius: Theme.shape.controlRadius
                            color: prevM.containsMouse ? Theme.color.surfaceHover : "transparent"
                            SymbolIcon { anchors.centerIn: parent; implicitWidth: 12; implicitHeight: 12; iconName: "pan-up-symbolic"; tint: Theme.color.onSurfaceVariant }
                            MouseArea { id: prevM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.changeMonth(-1) }
                        }
                        Rectangle {
                            width: 28; height: 28; radius: Theme.shape.controlRadius
                            color: nextM.containsMouse ? Theme.color.surfaceHover : "transparent"
                            SymbolIcon { anchors.centerIn: parent; implicitWidth: 12; implicitHeight: 12; iconName: "pan-down-symbolic"; tint: Theme.color.onSurfaceVariant }
                            MouseArea { id: nextM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.changeMonth(1) }
                        }
                    }

                    // Weekday Labels
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 7
                        columnSpacing: 2
                        Repeater {
                            model: ["日", "月", "火", "水", "木", "金", "土"]
                            delegate: Text {
                                required property string modelData
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: modelData
                                font.family: Theme.font.ui
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: Theme.color.onSurfaceVariant
                            }
                        }
                    }

                    // 6x7 Day Cells
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 7
                        columnSpacing: 2
                        rowSpacing: 4

                        Repeater {
                            model: root.calendarCells
                            delegate: Item {
                                id: dayCell
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: 34

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 32; height: 32; radius: 16
                                    color: dayCell.modelData.isToday
                                        ? Theme.color.primary
                                        : (dayMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: dayCell.modelData.day
                                    font.family: Theme.font.ui
                                    font.pixelSize: 12
                                    font.weight: dayCell.modelData.isToday ? Font.DemiBold : Font.Normal
                                    color: dayCell.modelData.isToday
                                        ? Theme.color.onPrimary
                                        : (dayCell.modelData.current ? Theme.color.onSurface : Theme.color.onSurfaceMuted)
                                }

                                MouseArea {
                                    id: dayMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                }
                            }
                        }
                    }
                }

                // Windows 11 Focus Session Footer Bar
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
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 8

                        // - / + minutes stepper
                        Rectangle {
                            width: 26; height: 26; radius: Theme.shape.controlRadius
                            color: minusMouse.containsMouse ? Theme.color.surfaceHover : "#12ffffff"
                            Text { anchors.centerIn: parent; text: "−"; font.pixelSize: 14; color: Theme.color.onSurface }
                            MouseArea {
                                id: minusMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.focusMinutes = Math.max(5, root.focusMinutes - 5)
                            }
                        }
                        Text {
                            text: root.focusMinutes + " 分"
                            font.family: Theme.font.ui
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: Theme.color.onSurface
                        }
                        Rectangle {
                            width: 26; height: 26; radius: Theme.shape.controlRadius
                            color: plusMouse.containsMouse ? Theme.color.surfaceHover : "#12ffffff"
                            Text { anchors.centerIn: parent; text: "+"; font.pixelSize: 14; color: Theme.color.onSurface }
                            MouseArea {
                                id: plusMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.focusMinutes = Math.min(120, root.focusMinutes + 5)
                            }
                        }

                        Item { Layout.fillWidth: true }

                        // Focus Start / Stop Button
                        Rectangle {
                            readonly property bool active: !!(root.shellState && root.shellState.focusTimerActive)
                            implicitWidth: focusBtnRow.implicitWidth + 18
                            implicitHeight: 30
                            radius: Theme.shape.controlRadius
                            color: active ? Theme.color.primary : (focusBtnMouse.containsMouse ? Theme.color.surfaceHover : "#16ffffff")
                            border.width: 1
                            border.color: active ? "transparent" : Theme.color.outlineVariant

                            Row {
                                id: focusBtnRow
                                anchors.centerIn: parent
                                spacing: 6
                                SymbolIcon {
                                    implicitWidth: 12; implicitHeight: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    iconName: parent.parent.active ? "media-playback-stop-symbolic" : "media-playback-start-symbolic"
                                    tint: parent.parent.active ? Theme.color.onPrimary : Theme.color.onSurface
                                }
                                Text {
                                    text: parent.parent.active ? "終了" : "フォーカス"
                                    font.family: Theme.font.ui
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                    color: parent.parent.active ? Theme.color.onPrimary : Theme.color.onSurface
                                }
                            }

                            MouseArea {
                                id: focusBtnMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!root.shellState) return;
                                    if (root.shellState.focusTimerActive) root.shellState.stopFocusTimer();
                                    else root.shellState.startFocusTimer(root.focusMinutes, "Focus", "focus");
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
