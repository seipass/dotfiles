import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

PanelWindow {
    id: root

    property var shellState
    property var launcherController
    property var taskbarController
    property var overviewController
    property var panelDate: new Date()
    property int volumePercent: 0
    property bool volumeMuted: false
    property bool volumeAvailable: false
    property string networkLabel: "OFF"
    property string weatherTemp: ""
    property string weatherDescription: ""
    property string weatherIcon: "weather-clear-symbolic"

    readonly property var hyprMonitor: Hyprland.monitorFor(root.screen)
    readonly property bool fullscreenActive: !!(hyprMonitor && hyprMonitor.activeWorkspace && hyprMonitor.activeWorkspace.hasFullscreen)
    readonly property int activeWorkspaceId: hyprMonitor?.activeWorkspace?.id ?? 1
    readonly property bool startOpen: !!(launcherController && launcherController.launcherOpen)
    readonly property var taskbarEntries: taskbarController
        ? taskbarController.entriesForMonitor(hyprMonitor, !!(shellState && shellState.taskbarCurrentMonitorOnly))
        : []

    property bool trayExpanded: false
    property var hoveredAppEntry: null
    property real hoveredAppX: 0
    property bool previewHovered: false
    property var contextEntry: null
    property real contextX: 0

    visible: !fullscreenActive
    color: "transparent"
    focusable: false
    implicitHeight: Theme.shape.taskbarHeight
    exclusiveZone: fullscreenActive ? 0 : Theme.shape.taskbarHeight

    anchors {
        left: true
        right: true
        bottom: true
    }

    WlrLayershell.layer: WlrLayer.Top

    onFullscreenActiveChanged: {
        if (fullscreenActive) closeAllFlyouts();
    }

    function closeAllFlyouts() {
        quickSettings.closeFlyout();
        notifCenter.closeFlyout();
        trayMenu.closeMenu();
        tools.closeTools();
        hoveredAppEntry = null;
        contextEntry = null;
    }

    function adjustVolume(delta) {
        const sign = delta > 0 ? "+" : "-";
        const step = Math.max(1, Math.min(10, Math.abs(delta)));
        Quickshell.execDetached(["wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", step + "%" + sign]);
    }

    Timer {
        id: previewHideTimer
        interval: 220
        onTriggered: {
            if (!root.previewHovered) root.hoveredAppEntry = null;
        }
    }

    // Auxiliary flyouts anchored to this monitor
    Win11QuickSettings {
        id: quickSettings
        screen: root.screen
        shellState: root.shellState
        volumePercent: root.volumePercent
        volumeMuted: root.volumeMuted
        volumeAvailable: root.volumeAvailable
        networkLabel: root.networkLabel
    }

    Win11NotificationCenter {
        id: notifCenter
        screen: root.screen
        shellState: root.shellState
        panelDate: root.panelDate
    }

    TrayMenuPopup {
        id: trayMenu
        screen: root.screen
    }

    SidebarTools {
        id: tools
        screen: root.screen
        shellState: root.shellState
        launcher: root.launcherController
    }

    // Windows 11 App Window Hover Preview Flyout
    PanelWindow {
        id: appPreviewWindow
        screen: root.screen
        readonly property var entry: root.hoveredAppEntry
        readonly property var wins: entry && entry.windows ? entry.windows : []
        readonly property bool shown: !root.fullscreenActive && !!entry && wins.length > 0 && !root.contextEntry
        visible: shown
        anchors { left: true; bottom: true }
        margins.bottom: Theme.shape.taskbarHeight + 8
        margins.left: Math.max(12, Math.min((root.screen ? root.screen.width : 1920) - implicitWidth - 12, Math.round(root.hoveredAppX - implicitWidth / 2)))
        implicitWidth: Math.min(320, Math.max(220, previewCol.implicitWidth + 16))
        implicitHeight: previewCol.implicitHeight + 16
        color: "transparent"
        focusable: false
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay

        Rectangle {
            anchors.fill: parent
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onEntered: {
                    root.previewHovered = true;
                    previewHideTimer.stop();
                }
                onExited: {
                    root.previewHovered = false;
                    previewHideTimer.restart();
                }
            }

            ColumnLayout {
                id: previewCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    spacing: 8

                    IconImage {
                        visible: !!appPreviewWindow.entry
                        source: visible ? Quickshell.iconPath(appPreviewWindow.entry.desktop?.icon || appPreviewWindow.entry.appId, "application-x-executable") : ""
                        implicitSize: 16
                    }
                    Text {
                        Layout.fillWidth: true
                        text: appPreviewWindow.entry ? (appPreviewWindow.entry.desktop?.name || appPreviewWindow.entry.appId) : ""
                        font.family: Theme.font.ui
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: Theme.color.onSurface
                        elide: Text.ElideRight
                    }
                }

                Repeater {
                    model: appPreviewWindow.wins
                    delegate: Rectangle {
                        id: winItem
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: Theme.shape.controlRadius
                        color: winMouse.containsMouse ? Theme.color.surfaceHover : (modelData.activated ? "#1460cdff" : "transparent")
                        border.width: modelData.activated ? 1 : 0
                        border.color: "#4460cdff"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 6
                            spacing: 6

                            Rectangle {
                                width: 6; height: 6; radius: 3
                                color: winItem.modelData.activated ? Theme.color.primary : Theme.color.onSurfaceMuted
                            }
                            Text {
                                Layout.fillWidth: true
                                text: winItem.modelData.title || winItem.modelData.lastIpcObject?.title || "Window"
                                font.family: Theme.font.ui
                                font.pixelSize: 12
                                color: Theme.color.onSurface
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                width: 22; height: 22; radius: Theme.shape.controlRadius
                                color: closeWinMouse.containsMouse ? "#c42b1c" : "transparent"
                                SymbolIcon {
                                    anchors.centerIn: parent
                                    implicitWidth: 11; implicitHeight: 11
                                    iconName: "window-close-symbolic"
                                    tint: closeWinMouse.containsMouse ? "#ffffff" : Theme.color.onSurfaceVariant
                                }
                                MouseArea {
                                    id: closeWinMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (root.taskbarController) root.taskbarController.closeWindow(winItem.modelData);
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: winMouse
                            anchors.fill: parent
                            anchors.rightMargin: 28
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: {
                                root.previewHovered = true;
                                previewHideTimer.stop();
                            }
                            onClicked: {
                                if (root.taskbarController) root.taskbarController.focusWindow(winItem.modelData);
                                root.hoveredAppEntry = null;
                            }
                        }
                    }
                }
            }
        }
    }

    // Windows 11 App Right-Click Jump List Menu
    PanelWindow {
        id: contextMenuWindow
        screen: root.screen
        readonly property var entry: root.contextEntry
        readonly property bool isPinned: !!(entry && root.taskbarController && root.taskbarController.isPinned(entry.id))
        readonly property bool hasWindows: !!(entry && entry.windows && entry.windows.length > 0)
        visible: !!entry && !root.fullscreenActive
        anchors { left: true; right: true; top: true; bottom: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.contextEntry = null
        }

        Rectangle {
            x: Math.max(12, Math.min(parent.width - width - 12, Math.round(root.contextX - width / 2)))
            y: parent.height - Theme.shape.taskbarHeight - height - 8
            width: 224
            height: ctxCol.implicitHeight + 12
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: ctxCol
                anchors.fill: parent
                anchors.margins: 6
                spacing: 2

                // App name header
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    Layout.topMargin: 4
                    Layout.bottomMargin: 4
                    spacing: 8

                    IconImage {
                        visible: !!contextMenuWindow.entry
                        source: visible ? Quickshell.iconPath(contextMenuWindow.entry.desktop?.icon || contextMenuWindow.entry.appId, "application-x-executable") : ""
                        implicitSize: 16
                    }
                    Text {
                        Layout.fillWidth: true
                        text: contextMenuWindow.entry ? (contextMenuWindow.entry.desktop?.name || contextMenuWindow.entry.appId) : ""
                        font.family: Theme.font.ui
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: Theme.color.onSurface
                        elide: Text.ElideRight
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.color.outlineVariant }

                // Open new window
                Rectangle {
                    visible: !!(contextMenuWindow.entry && contextMenuWindow.entry.desktop)
                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: Theme.shape.controlRadius
                    color: newWinMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                        SymbolIcon { implicitWidth: 14; implicitHeight: 14; iconName: "window-new-symbolic"; tint: Theme.color.onSurface }
                        Text { text: "新しいウィンドウを開く"; font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface }
                    }
                    MouseArea {
                        id: newWinMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.taskbarController && contextMenuWindow.entry) root.taskbarController.launchNew(contextMenuWindow.entry);
                            root.contextEntry = null;
                        }
                    }
                }

                // Pin / Unpin
                Rectangle {
                    visible: !!(contextMenuWindow.entry && contextMenuWindow.entry.desktop)
                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: Theme.shape.controlRadius
                    color: pinMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                        SymbolIcon { implicitWidth: 14; implicitHeight: 14; iconName: "view-pin-symbolic"; tint: Theme.color.onSurface }
                        Text {
                            text: contextMenuWindow.isPinned ? "タスクバーからピン留めを外す" : "タスクバーにピン留めする"
                            font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface
                        }
                    }
                    MouseArea {
                        id: pinMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.taskbarController && contextMenuWindow.entry) root.taskbarController.togglePin(contextMenuWindow.entry.id);
                            root.contextEntry = null;
                        }
                    }
                }

                // Close window(s)
                Rectangle {
                    visible: contextMenuWindow.hasWindows
                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: Theme.shape.controlRadius
                    color: closeAllMouse.containsMouse ? "#33ff99a4" : "transparent"

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                        SymbolIcon { implicitWidth: 14; implicitHeight: 14; iconName: "window-close-symbolic"; tint: Theme.color.error }
                        Text {
                            text: (contextMenuWindow.entry && contextMenuWindow.entry.windows.length > 1) ? "すべてのウィンドウを閉じる" : "ウィンドウを閉じる"
                            font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface
                        }
                    }
                    MouseArea {
                        id: closeAllMouse
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.taskbarController && contextMenuWindow.entry) {
                                root.taskbarController.closeWindows(contextMenuWindow.entry, root.hyprMonitor, !!(root.shellState && root.shellState.taskbarCurrentMonitorOnly));
                            }
                            root.contextEntry = null;
                        }
                    }
                }
            }
        }
    }

    // Main Taskbar Surface (48px height, Windows 11 Dark Acrylic)
    Rectangle {
        id: barSurface
        anchors.fill: parent
        color: Theme.color.surface

        // Top 1px subtle specular highlight line
        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: 1
            color: Theme.color.outline
        }

        // LEFT: Weather / Widgets Entry
        Rectangle {
            id: widgetBtn
            anchors {
                left: parent.left
                leftMargin: 8
                verticalCenter: parent.verticalCenter
            }
            height: 40
            width: Math.max(96, widgetRow.implicitWidth + 18)
            radius: Theme.shape.controlRadius
            color: tools.opened ? Theme.color.surfaceActive : (widgetMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
            border.width: tools.opened ? 1 : 0
            border.color: Theme.color.outlineVariant
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

            RowLayout {
                id: widgetRow
                anchors.centerIn: parent
                spacing: 8

                SymbolIcon {
                    implicitWidth: 20
                    implicitHeight: 20
                    iconName: root.weatherTemp ? root.weatherIcon : "weather-few-clouds-symbolic"
                    tint: Theme.color.primary
                }

                Column {
                    spacing: 0
                    Text {
                        text: root.weatherTemp || "ウィジェット"
                        font.family: Theme.font.ui
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: Theme.color.onSurface
                    }
                    Text {
                        text: root.weatherDescription || "クイックツール"
                        font.family: Theme.font.ui
                        font.pixelSize: 10
                        color: Theme.color.onSurfaceVariant
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, 92)
                    }
                }
            }

            MouseArea {
                id: widgetMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    quickSettings.closeFlyout();
                    notifCenter.closeFlyout();
                    tools.toggle();
                }
            }
        }

        // CENTER: Start, Search, Task View, Pinned & Running Apps
        Row {
            id: centerCluster
            anchors.centerIn: parent
            spacing: 4

            // 1. Windows 11 Start Button (4-pane Fluent Blue Logo)
            Rectangle {
                id: startBtn
                width: 40
                height: 40
                radius: Theme.shape.controlRadius
                color: root.startOpen ? Theme.color.surfaceActive : (startMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                border.width: root.startOpen ? 1 : 0
                border.color: Theme.color.outlineVariant
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                Item {
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    scale: startMouse.pressed ? 0.84 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }

                    Grid {
                        anchors.fill: parent
                        columns: 2
                        spacing: 2

                        Rectangle {
                            width: 9; height: 9; radius: 1.2
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#5cd1ff" }
                                GradientStop { position: 1.0; color: "#28a8ff" }
                            }
                        }
                        Rectangle {
                            width: 9; height: 9; radius: 1.2
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#36b6ff" }
                                GradientStop { position: 1.0; color: "#1490f0" }
                            }
                        }
                        Rectangle {
                            width: 9; height: 9; radius: 1.2
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#28a6ff" }
                                GradientStop { position: 1.0; color: "#0078d4" }
                            }
                        }
                        Rectangle {
                            width: 9; height: 9; radius: 1.2
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#138ef0" }
                                GradientStop { position: 1.0; color: "#0060b8" }
                            }
                        }
                    }
                }

                MouseArea {
                    id: startMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        quickSettings.closeFlyout();
                        notifCenter.closeFlyout();
                        if (root.launcherController) root.launcherController.toggleLauncher(false);
                    }
                }
            }

            // 2. Windows 11 Search Pill
            Rectangle {
                id: searchPill
                width: 168
                height: 32
                anchors.verticalCenter: parent.verticalCenter
                radius: 16
                color: searchPillMouse.containsMouse ? "#22ffffff" : "#15ffffff"
                border.width: 1
                border.color: searchPillMouse.containsMouse ? "#30ffffff" : "#1effffff"
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 8

                    SymbolIcon {
                        implicitWidth: 14
                        implicitHeight: 14
                        iconName: "system-search-symbolic"
                        tint: Theme.color.onSurface
                    }
                    Text {
                        Layout.fillWidth: true
                        text: "検索"
                        font.family: Theme.font.ui
                        font.pixelSize: 12
                        color: Theme.color.onSurfaceVariant
                    }
                }

                MouseArea {
                    id: searchPillMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        quickSettings.closeFlyout();
                        notifCenter.closeFlyout();
                        if (root.launcherController) root.launcherController.toggleLauncher(false);
                    }
                }
            }

            // 3. Task View / Virtual Desktops Button
            Rectangle {
                id: taskViewBtn
                width: 40
                height: 40
                radius: Theme.shape.controlRadius
                color: (root.overviewController && root.overviewController.opened)
                    ? Theme.color.surfaceActive
                    : (taskViewMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                // Windows 11 overlapping desktops glyph
                Item {
                    anchors.centerIn: parent
                    width: 20
                    height: 16
                    scale: taskViewMouse.pressed ? 0.88 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.motion.fast } }

                    // Back tile
                    Rectangle {
                        x: 0; y: 0; width: 13; height: 11; radius: 2
                        color: "#3b3b3b"
                        border.width: 1.5
                        border.color: "#b0b0b0"
                    }
                    // Front tile
                    Rectangle {
                        x: 6; y: 5; width: 14; height: 11; radius: 2
                        color: Theme.color.surfaceSolid
                        border.width: 1.5
                        border.color: Theme.color.onSurface
                    }
                }

                // Subtle workspace number badge on hover
                Rectangle {
                    visible: taskViewMouse.containsMouse
                    anchors { top: parent.top; right: parent.right; margins: 2 }
                    width: 14; height: 14; radius: 7
                    color: Theme.color.primary
                    Text {
                        anchors.centerIn: parent
                        text: root.activeWorkspaceId
                        font.family: Theme.font.ui
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        color: Theme.color.onPrimary
                    }
                }

                WheelHandler {
                    onWheel: event => {
                        const step = event.angleDelta.y > 0 ? -1 : 1;
                        const nextId = Math.max(1, Math.min(10, root.activeWorkspaceId + step));
                        if (nextId !== root.activeWorkspaceId) {
                            if (Hyprland.usingLua)
                                Hyprland.dispatch("hl.dsp.focus({ workspace = " + nextId + " })");
                            else
                                Hyprland.dispatch("workspace " + nextId);
                        }
                    }
                }

                MouseArea {
                    id: taskViewMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        quickSettings.closeFlyout();
                        notifCenter.closeFlyout();
                        if (root.overviewController) root.overviewController.toggle();
                    }
                }
            }

            // 4. Pinned & Running Applications
            Repeater {
                model: root.taskbarEntries
                delegate: Rectangle {
                    id: appTile
                    required property var modelData
                    required property int index

                    readonly property var wins: modelData.windows || []
                    readonly property bool isRunning: wins.length > 0
                    readonly property bool isActive: wins.some(w => w && w.activated)
                    readonly property bool isMulti: wins.length > 1

                    width: 40
                    height: 40
                    radius: Theme.shape.controlRadius
                    color: isActive
                        ? Theme.color.surfaceActive
                        : (appMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                    border.width: isActive ? 1 : 0
                    border.color: Theme.color.outlineVariant
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                    // Subtle multi-window stacked edge on the right
                    Rectangle {
                        visible: appTile.isMulti
                        anchors { right: parent.right; rightMargin: -2; verticalCenter: parent.verticalCenter }
                        width: 2; height: 22; radius: 1
                        color: "#38ffffff"
                    }

                    IconImage {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: appMouse.pressed ? 1 : -1
                        source: Quickshell.iconPath(appTile.modelData.desktop?.icon || appTile.modelData.appId, "application-x-executable")
                        implicitSize: 24
                        scale: appMouse.pressed ? 0.86 : 1.0
                        Behavior on scale { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
                    }

                    // Windows 11 Running / Active Indicator Pill at bottom edge
                    Rectangle {
                        anchors {
                            horizontalCenter: parent.horizontalCenter
                            bottom: parent.bottom
                            bottomMargin: 2
                        }
                        height: 3
                        width: appTile.isActive ? 16 : (appTile.isRunning ? 6 : 0)
                        radius: 1.5
                        color: appTile.isActive ? Theme.color.primary : "#a0a0a0"
                        visible: appTile.isRunning
                        Behavior on width { NumberAnimation { duration: Theme.motion.standard; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    }

                    MouseArea {
                        id: appMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        cursorShape: Qt.PointingHandCursor

                        onEntered: {
                            if (appTile.isRunning) {
                                previewHideTimer.stop();
                                const pt = appTile.mapToItem(barSurface, appTile.width / 2, 0);
                                root.hoveredAppX = pt.x;
                                root.hoveredAppEntry = appTile.modelData;
                            }
                        }
                        onExited: {
                            if (root.hoveredAppEntry === appTile.modelData) {
                                previewHideTimer.restart();
                            }
                        }
                        onClicked: function(event) {
                            quickSettings.closeFlyout();
                            notifCenter.closeFlyout();
                            if (event.button === Qt.LeftButton) {
                                root.hoveredAppEntry = null;
                                if (root.taskbarController) root.taskbarController.activate(appTile.modelData, root.hyprMonitor);
                            } else if (event.button === Qt.MiddleButton) {
                                if (root.taskbarController) root.taskbarController.launchNew(appTile.modelData);
                            } else if (event.button === Qt.RightButton) {
                                root.hoveredAppEntry = null;
                                const pt = appTile.mapToItem(barSurface, appTile.width / 2, 0);
                                root.contextX = pt.x;
                                root.contextEntry = appTile.modelData;
                            }
                        }
                    }
                }
            }
        }

        // RIGHT: System Tray, Quick Settings Cluster, Clock & Notifications, Show Desktop
        RowLayout {
            id: rightCluster
            anchors {
                right: parent.right
                top: parent.top
                bottom: parent.bottom
            }
            spacing: 2

            // Recording Indicator Pill (only when recording)
            Rectangle {
                visible: !!(root.shellState && root.shellState.recordingActive)
                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: 4
                implicitWidth: recRow.implicitWidth + 14
                implicitHeight: 28
                radius: 14
                color: "#33ff5252"
                border.width: 1
                border.color: "#88ff5252"

                Row {
                    id: recRow
                    anchors.centerIn: parent
                    spacing: 6
                    Rectangle {
                        width: 8; height: 8; radius: 4; color: "#ff5252"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: root.shellState ? root.shellState.formatTimerClock(root.shellState.recordingSeconds) : "00:00"
                        font.family: Theme.font.mono
                        font.pixelSize: 11
                        color: "#ffffff"
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (root.shellState) root.shellState.stopRecording()
                }
            }

            // Focus Timer Pill (only when active)
            Rectangle {
                visible: !!(root.shellState && root.shellState.focusTimerActive)
                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: 4
                implicitWidth: timerRow.implicitWidth + 14
                implicitHeight: 28
                radius: 14
                color: Theme.color.primaryContainer
                border.width: 1
                border.color: "#5560cdff"

                Row {
                    id: timerRow
                    anchors.centerIn: parent
                    spacing: 6
                    SymbolIcon {
                        implicitWidth: 13; implicitHeight: 13
                        anchors.verticalCenter: parent.verticalCenter
                        iconName: root.shellState && root.shellState.focusTimerRunning ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                        tint: Theme.color.primary
                    }
                    Text {
                        text: root.shellState ? root.shellState.formatTimerClock(root.shellState.focusTimerSeconds) : ""
                        font.family: Theme.font.mono
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        color: Theme.color.onSurface
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (root.shellState) root.shellState.toggleFocusTimerPause()
                }
            }

            // System Tray Chevron + Icons
            Row {
                visible: !!(root.shellState && root.shellState.showTray && SystemTray.items.values.length > 0)
                Layout.alignment: Qt.AlignVCenter
                spacing: 2

                // Chevron toggle
                Rectangle {
                    width: 28
                    height: 36
                    radius: Theme.shape.controlRadius
                    color: trayToggleMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                    SymbolIcon {
                        anchors.centerIn: parent
                        implicitWidth: 12; implicitHeight: 12
                        iconName: root.trayExpanded ? "pan-end-symbolic" : "pan-up-symbolic"
                        tint: Theme.color.onSurfaceVariant
                    }
                    MouseArea {
                        id: trayToggleMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.trayExpanded = !root.trayExpanded
                    }
                }

                Repeater {
                    model: root.trayExpanded ? SystemTray.items : []
                    delegate: Rectangle {
                        id: trayBtn
                        required property var modelData
                        width: 28
                        height: 36
                        radius: Theme.shape.controlRadius
                        color: trayItemMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                        IconImage {
                            anchors.centerIn: parent
                            source: trayBtn.modelData.icon
                            implicitSize: 16
                        }
                        MouseArea {
                            id: trayItemMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: function(event) {
                                const item = trayBtn.modelData;
                                if (event.button === Qt.LeftButton && item.onlyMenu && item.hasMenu) {
                                    trayMenu.showMenu(item.menu, root.screen, root.screen ? root.screen.height - 80 : 900);
                                } else if (event.button === Qt.LeftButton) {
                                    item.activate();
                                } else if (event.button === Qt.MiddleButton) {
                                    item.secondaryActivate();
                                } else if (event.button === Qt.RightButton && item.hasMenu) {
                                    trayMenu.showMenu(item.menu, root.screen, root.screen ? root.screen.height - 80 : 900);
                                } else if (event.button === Qt.RightButton) {
                                    item.secondaryActivate();
                                }
                            }
                        }
                    }
                }
            }

            // Quick Settings Cluster (Network + Volume + Mic/NightLight)
            Rectangle {
                id: qsCluster
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: qsRow.implicitWidth + 18
                implicitHeight: 40
                radius: Theme.shape.controlRadius
                color: quickSettings.opened
                    ? Theme.color.surfaceActive
                    : (qsMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                border.width: quickSettings.opened ? 1 : 0
                border.color: Theme.color.outlineVariant
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                Row {
                    id: qsRow
                    anchors.centerIn: parent
                    spacing: 10

                    SymbolIcon {
                        implicitWidth: 16; implicitHeight: 16
                        iconName: root.networkLabel === "WIFI"
                            ? "network-wireless-signal-excellent-symbolic"
                            : root.networkLabel === "ETH"
                                ? "network-wired-symbolic"
                                : "network-wireless-offline-symbolic"
                        tint: root.networkLabel === "OFF" ? Theme.color.onSurfaceMuted : Theme.color.onSurface
                    }

                    SymbolIcon {
                        implicitWidth: 16; implicitHeight: 16
                        iconName: root.volumeMuted || root.volumePercent <= 0
                            ? "audio-volume-muted-symbolic"
                            : root.volumePercent < 35
                                ? "audio-volume-low-symbolic"
                                : root.volumePercent < 70
                                    ? "audio-volume-medium-symbolic"
                                    : "audio-volume-high-symbolic"
                        tint: root.volumeMuted ? Theme.color.onSurfaceMuted : Theme.color.onSurface
                    }

                    SymbolIcon {
                        visible: !!(root.shellState && root.shellState.nightLightActive)
                        implicitWidth: 15; implicitHeight: 15
                        iconName: "night-light-symbolic"
                        tint: Theme.color.primary
                    }
                }

                WheelHandler {
                    onWheel: event => {
                        root.adjustVolume(event.angleDelta.y > 0 ? 5 : -5);
                    }
                }

                MouseArea {
                    id: qsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        notifCenter.closeFlyout();
                        tools.closeTools();
                        quickSettings.toggle();
                    }
                }
            }

            // Clock, Date & Notification Center Trigger
            Rectangle {
                id: clockCluster
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: clockRow.implicitWidth + 16
                implicitHeight: 40
                radius: Theme.shape.controlRadius
                color: notifCenter.opened
                    ? Theme.color.surfaceActive
                    : (clockMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                border.width: notifCenter.opened ? 1 : 0
                border.color: Theme.color.outlineVariant
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                Row {
                    id: clockRow
                    anchors.centerIn: parent
                    spacing: 8

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1
                        Text {
                            anchors.right: parent.right
                            text: Qt.formatDateTime(root.panelDate, "HH:mm")
                            font.family: Theme.font.ui
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: Theme.color.onSurface
                        }
                        Text {
                            anchors.right: parent.right
                            text: Qt.formatDateTime(root.panelDate, "yyyy/MM/dd")
                            font.family: Theme.font.ui
                            font.pixelSize: 11
                            color: Theme.color.onSurface
                        }
                    }

                    // Unread Notification Badge or DND Icon
                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 18
                        height: 18
                        readonly property int unread: root.shellState ? root.shellState.unreadNotifications : 0
                        readonly property bool dnd: !!(root.shellState && root.shellState.doNotDisturb)

                        Rectangle {
                            visible: parent.unread > 0
                            anchors.centerIn: parent
                            width: 18; height: 18; radius: 9
                            color: Theme.color.primary
                            Text {
                                anchors.centerIn: parent
                                text: parent.parent.unread > 9 ? "9+" : parent.parent.unread
                                font.family: Theme.font.ui
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.color.onPrimary
                            }
                        }

                        SymbolIcon {
                            visible: parent.unread === 0 && parent.dnd
                            anchors.centerIn: parent
                            implicitWidth: 14; implicitHeight: 14
                            iconName: "notifications-disabled-symbolic"
                            tint: Theme.color.onSurfaceVariant
                        }
                    }
                }

                MouseArea {
                    id: clockMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        quickSettings.closeFlyout();
                        tools.closeTools();
                        notifCenter.toggle();
                    }
                }
            }

            // Show Desktop Far-Right Slit (Windows 11 classic)
            Item {
                Layout.preferredWidth: 10
                Layout.fillHeight: true

                Rectangle {
                    anchors {
                        left: parent.left
                        verticalCenter: parent.verticalCenter
                    }
                    width: 1
                    height: 18
                    color: showDesktopMouse.containsMouse ? Theme.color.onSurfaceVariant : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                }

                MouseArea {
                    id: showDesktopMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.closeAllFlyouts();
                        if (root.launcherController && root.launcherController.launcherOpen) {
                            root.launcherController.closeLauncher();
                        }
                    }
                }
            }
        }
    }
}
