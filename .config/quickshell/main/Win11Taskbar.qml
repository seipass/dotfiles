import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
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
    property string imeLabel: "A"

    readonly property var hyprMonitor: Hyprland.monitorFor(root.screen)
    readonly property bool fullscreenActive: !!(hyprMonitor && hyprMonitor.activeWorkspace && hyprMonitor.activeWorkspace.hasFullscreen)
    readonly property int activeWorkspaceId: hyprMonitor?.activeWorkspace?.id ?? 1
    readonly property bool startOpen: !!(launcherController && launcherController.launcherOpen)
    readonly property bool isPrimaryMonitor: !!(hyprMonitor && hyprMonitor.focused) || (Quickshell.screens.length > 0 && root.screen === Quickshell.screens[0])
    readonly property var taskbarEntries: taskbarController
        ? taskbarController.entriesForMonitor(hyprMonitor, !!(shellState && shellState.taskbarCurrentMonitorOnly))
        : []

    property bool trayOverflowOpen: false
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
    WlrLayershell.namespace: "win11-acrylic"

    onFullscreenActiveChanged: {
        if (fullscreenActive) closeAllFlyouts();
    }

    function closeAllFlyouts() {
        quickSettings.closeFlyout();
        notifCenter.closeFlyout();
        widgetsBoard.closeBoard();
        trayMenu.closeMenu();
        tools.closeTools();
        trayOverflowOpen = false;
        hoveredAppEntry = null;
        contextEntry = null;
    }

    function adjustVolume(delta) {
        const sign = delta > 0 ? "+" : "-";
        const step = Math.max(1, Math.min(10, Math.abs(delta)));
        Quickshell.execDetached(["wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", step + "%" + sign]);
    }

    Connections {
        target: root.shellState
        function onWin11Command(monitorName, cmd) {
            if (cmd === "closeAll") { root.closeAllFlyouts(); return; }
            if (!root.screen || root.screen.name !== monitorName) return;
            if (cmd === "quickSettings") {
                notifCenter.closeFlyout(); widgetsBoard.closeBoard(); root.trayOverflowOpen = false;
                quickSettings.toggle();
            } else if (cmd === "notifications") {
                quickSettings.closeFlyout(); widgetsBoard.closeBoard(); root.trayOverflowOpen = false;
                notifCenter.toggle();
            } else if (cmd === "widgets") {
                quickSettings.closeFlyout(); notifCenter.closeFlyout(); root.trayOverflowOpen = false;
                widgetsBoard.toggle();
            } else if (cmd === "trayOverflow") {
                quickSettings.closeFlyout(); notifCenter.closeFlyout(); widgetsBoard.closeBoard();
                root.trayOverflowOpen = !root.trayOverflowOpen;
            }
        }
    }

    // IPC hooks per screen for keyboard shortcuts and visual auditing
    IpcHandler {
        target: "win11_" + (root.screen?.name ?? "main")
        function quickSettings(): void {
            notifCenter.closeFlyout();
            widgetsBoard.closeBoard();
            root.trayOverflowOpen = false;
            quickSettings.toggle();
        }
        function notifications(): void {
            quickSettings.closeFlyout();
            widgetsBoard.closeBoard();
            root.trayOverflowOpen = false;
            notifCenter.toggle();
        }
        function widgets(): void {
            quickSettings.closeFlyout();
            notifCenter.closeFlyout();
            root.trayOverflowOpen = false;
            widgetsBoard.toggle();
        }
        function trayOverflow(): void {
            quickSettings.closeFlyout();
            notifCenter.closeFlyout();
            root.trayOverflowOpen = !root.trayOverflowOpen;
        }
        function closeAll(): void { root.closeAllFlyouts(); }
    }

    // Poll fcitx5 IME state for authentic Japanese Windows 11 taskbar ("あ" / "A")
    Process {
        id: imeProbe
        command: ["fcitx5-remote"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const state = this.text.trim();
                root.imeLabel = (state === "2") ? "あ" : "A";
            }
        }
    }
    Timer {
        interval: 1500
        repeat: true
        running: !root.fullscreenActive
        onTriggered: if (!imeProbe.running) imeProbe.running = true
    }

    Timer {
        id: previewHideTimer
        interval: 240
        onTriggered: {
            if (!root.previewHovered) root.hoveredAppEntry = null;
        }
    }

    // Floating Windows 11 Flyouts anchored to this screen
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

    Win11WidgetsBoard {
        id: widgetsBoard
        screen: root.screen
        shellState: root.shellState
        panelDate: root.panelDate
        weatherTemp: root.weatherTemp
        weatherDescription: root.weatherDescription
        onOpenLegacyTools: {
            widgetsBoard.closeBoard();
            tools.toggle();
        }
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

    // Windows 11 System Tray Overflow Flyout (floating grid above ^ chevron)
    PanelWindow {
        id: trayOverflowWin
        screen: root.screen
        readonly property var trayItems: SystemTray.items.values || []
        visible: root.trayOverflowOpen && !root.fullscreenActive && trayItems.length > 0
        anchors { left: true; right: true; top: true; bottom: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "win11-acrylic"

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.trayOverflowOpen = false
        }

        Rectangle {
            id: trayFlyoutCard
            readonly property int cols: Math.min(4, Math.max(1, trayOverflowWin.trayItems.length))
            readonly property int rows: Math.max(1, Math.ceil(trayOverflowWin.trayItems.length / cols))
            anchors {
                right: parent.right
                bottom: parent.bottom
                rightMargin: 196
                bottomMargin: Theme.shape.taskbarHeight + 10
            }
            width: cols * 40 + 16
            height: rows * 40 + 16
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline

            MouseArea { anchors.fill: parent }

            Grid {
                anchors.centerIn: parent
                columns: trayFlyoutCard.cols
                spacing: 0

                Repeater {
                    model: SystemTray.items
                    delegate: Rectangle {
                        id: overflowItem
                        required property var modelData
                        width: 40
                        height: 40
                        radius: Theme.shape.controlRadius
                        color: ovMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                        IconImage {
                            anchors.centerIn: parent
                            source: overflowItem.modelData.icon
                            implicitSize: 18
                        }
                        MouseArea {
                            id: ovMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: function(event) {
                                const item = overflowItem.modelData;
                                if (event.button === Qt.LeftButton && item.onlyMenu && item.hasMenu) {
                                    root.trayOverflowOpen = false;
                                    trayMenu.showMenu(item.menu, root.screen, 0);
                                } else if (event.button === Qt.LeftButton) {
                                    root.trayOverflowOpen = false;
                                    item.activate();
                                } else if (event.button === Qt.MiddleButton) {
                                    item.secondaryActivate();
                                } else if (event.button === Qt.RightButton && item.hasMenu) {
                                    root.trayOverflowOpen = false;
                                    trayMenu.showMenu(item.menu, root.screen, 0);
                                } else if (event.button === Qt.RightButton) {
                                    item.secondaryActivate();
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Windows 11 App Window Hover Preview Cards
    PanelWindow {
        id: appPreviewWindow
        screen: root.screen
        readonly property var entry: root.hoveredAppEntry
        readonly property var wins: entry && entry.windows ? entry.windows : []
        readonly property bool shown: !root.fullscreenActive && !!entry && wins.length > 0 && !root.contextEntry
        visible: shown
        anchors { left: true; bottom: true }
        margins.bottom: Theme.shape.taskbarHeight + 10
        margins.left: Math.max(12, Math.min((root.screen ? root.screen.width : 1920) - implicitWidth - 12, Math.round(root.hoveredAppX - implicitWidth / 2)))
        implicitWidth: Math.min(820, Math.max(216, previewRow.implicitWidth + 16))
        implicitHeight: 152
        color: "transparent"
        focusable: false
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "win11-acrylic"

        Rectangle {
            anchors.fill: parent
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onEntered: { root.previewHovered = true; previewHideTimer.stop(); }
                onExited: { root.previewHovered = false; previewHideTimer.restart(); }
            }

            Row {
                id: previewRow
                anchors.centerIn: parent
                spacing: 8

                Repeater {
                    model: appPreviewWindow.wins.slice(0, 4)
                    delegate: Rectangle {
                        id: winCard
                        required property var modelData
                        width: 200
                        height: 136
                        radius: Theme.shape.cardRadius
                        color: winMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                        border.width: modelData.activated ? 1 : 0
                        border.color: "#4460cdff"

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6

                            // Card Header: App icon + Window Title + Red Hover Close
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                IconImage {
                                    visible: !!appPreviewWindow.entry
                                    source: visible ? Quickshell.iconPath(appPreviewWindow.entry.desktop?.icon || appPreviewWindow.entry.appId, "application-x-executable") : ""
                                    implicitSize: 15
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: winCard.modelData.title || winCard.modelData.lastIpcObject?.title || "Window"
                                    font.family: Theme.font.ui
                                    font.pixelSize: 11
                                    color: Theme.color.onSurface
                                    elide: Text.ElideRight
                                }
                                Rectangle {
                                    width: 22; height: 22; radius: Theme.shape.controlRadius
                                    color: closeWinMouse.containsMouse ? Theme.color.errorFill : "transparent"
                                    FluentIcon {
                                        anchors.centerIn: parent
                                        implicitWidth: 11; implicitHeight: 11
                                        name: "close"
                                        tint: closeWinMouse.containsMouse ? "#ffffff" : Theme.color.onSurfaceVariant
                                    }
                                    MouseArea {
                                        id: closeWinMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (root.taskbarController) root.taskbarController.closeWindow(winCard.modelData);
                                        }
                                    }
                                }
                            }

                            // Stylized Mini Window Preview Frame
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: Theme.shape.controlRadius
                                color: "#191919"
                                border.width: 1
                                border.color: winCard.modelData.activated ? "#5560cdff" : Theme.color.outlineVariant
                                clip: true

                                // Mini titlebar strip
                                Rectangle {
                                    anchors { left: parent.left; right: parent.right; top: parent.top }
                                    height: 16
                                    color: "#252525"
                                    Row {
                                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                        spacing: 5
                                        Rectangle { width: 5; height: 1; color: "#77ffffff" }
                                        Rectangle { width: 5; height: 5; color: "transparent"; border.width: 1; border.color: "#77ffffff" }
                                        Rectangle { width: 5; height: 5; color: "transparent"; border.width: 1; border.color: "#77ffffff" }
                                    }
                                }

                                IconImage {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: 6
                                    visible: !!appPreviewWindow.entry
                                    source: visible ? Quickshell.iconPath(appPreviewWindow.entry.desktop?.icon || appPreviewWindow.entry.appId, "application-x-executable") : ""
                                    implicitSize: 34
                                    opacity: 0.9
                                }

                                Rectangle {
                                    visible: winCard.modelData.activated
                                    anchors { left: parent.left; bottom: parent.bottom; margins: 6 }
                                    width: activeLbl.implicitWidth + 10; height: 16; radius: 3
                                    color: Theme.color.primaryContainer
                                    Text {
                                        id: activeLbl
                                        anchors.centerIn: parent
                                        text: "アクティブ"
                                        font.family: Theme.font.ui
                                        font.pixelSize: 9
                                        color: Theme.color.primary
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: winMouse
                            anchors.fill: parent
                            anchors.topMargin: 28
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: { root.previewHovered = true; previewHideTimer.stop(); }
                            onClicked: {
                                if (root.taskbarController) root.taskbarController.focusWindow(winCard.modelData);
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
        WlrLayershell.namespace: "win11-acrylic"

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.contextEntry = null
        }

        Rectangle {
            x: Math.max(12, Math.min(parent.width - width - 12, Math.round(root.contextX - width / 2)))
            y: parent.height - Theme.shape.taskbarHeight - height - 10
            width: 236
            height: ctxCol.implicitHeight + 10
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: ctxCol
                anchors.fill: parent
                anchors.margins: 5
                spacing: 2

                // Open new instance / App entry
                Rectangle {
                    visible: !!(contextMenuWindow.entry && contextMenuWindow.entry.desktop)
                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: Theme.shape.controlRadius
                    color: newWinMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                        IconImage {
                            visible: !!contextMenuWindow.entry
                            source: visible ? Quickshell.iconPath(contextMenuWindow.entry.desktop?.icon || contextMenuWindow.entry.appId, "application-x-executable") : ""
                            implicitSize: 15
                        }
                        Text {
                            Layout.fillWidth: true
                            text: contextMenuWindow.entry ? (contextMenuWindow.entry.desktop?.name || contextMenuWindow.entry.appId) : ""
                            font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface
                            elide: Text.ElideRight
                        }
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

                // Pin / Unpin from Taskbar
                Rectangle {
                    visible: !!(contextMenuWindow.entry && contextMenuWindow.entry.desktop)
                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: Theme.shape.controlRadius
                    color: pinMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                        FluentIcon { implicitWidth: 15; implicitHeight: 15; name: "pin"; tint: Theme.color.onSurface }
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

                // Close Window(s)
                Rectangle {
                    visible: contextMenuWindow.hasWindows
                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: Theme.shape.controlRadius
                    color: closeAllMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                        FluentIcon { implicitWidth: 14; implicitHeight: 14; name: "close"; tint: Theme.color.onSurface }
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
        color: Theme.color.taskbarBg

        // Crisp 1px top specular border
        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: 1
            color: Theme.color.outline
        }

        // LEFT: Windows 11 Weather & Widgets Entry
        Rectangle {
            id: widgetBtn
            anchors {
                left: parent.left
                leftMargin: 12
                verticalCenter: parent.verticalCenter
            }
            height: 40
            width: Math.max(108, widgetRow.implicitWidth + 18)
            radius: Theme.shape.controlRadius
            color: widgetsBoard.opened ? Theme.color.surfaceActive : (widgetMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
            border.width: widgetsBoard.opened ? 1 : 0
            border.color: Theme.color.outlineVariant
            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

            RowLayout {
                id: widgetRow
                anchors.centerIn: parent
                spacing: 8

                FluentWeatherIcon {
                    implicitWidth: 26
                    implicitHeight: 26
                    condition: root.weatherDescription
                }

                Column {
                    spacing: 0
                    Text {
                        text: Theme.cleanTemp(root.weatherTemp) || "ウィジェット"
                        font.family: Theme.font.ui
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: Theme.color.onSurface
                    }
                    Text {
                        text: Theme.translateWeather(root.weatherDescription) || "最新情報を確認"
                        font.family: Theme.font.ui
                        font.pixelSize: 11
                        color: Theme.color.onSurfaceVariant
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, 108)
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
                    root.trayOverflowOpen = false;
                    widgetsBoard.toggle();
                }
            }
        }

        // CENTER: Start, Search Pill, Task View, Pinned & Running Apps
        Row {
            id: centerCluster
            anchors.centerIn: parent
            spacing: 4

            // 1. Windows 11 Start Button (Authentic 4-pane Fluent Blue Logo)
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
                    width: 21
                    height: 21
                    scale: startMouse.pressed ? 0.84 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }

                    Grid {
                        anchors.fill: parent
                        columns: 2
                        spacing: 1.5

                        Rectangle {
                            width: 9.75; height: 9.75; radius: 1.2
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#6ad9ff" }
                                GradientStop { position: 1.0; color: "#32b3ff" }
                            }
                        }
                        Rectangle {
                            width: 9.75; height: 9.75; radius: 1.2
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#45c2ff" }
                                GradientStop { position: 1.0; color: "#1997f5" }
                            }
                        }
                        Rectangle {
                            width: 9.75; height: 9.75; radius: 1.2
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#30b0ff" }
                                GradientStop { position: 1.0; color: "#0078d4" }
                            }
                        }
                        Rectangle {
                            width: 9.75; height: 9.75; radius: 1.2
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: "#1692f2" }
                                GradientStop { position: 1.0; color: "#005fb8" }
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
                        root.closeAllFlyouts();
                        if (root.launcherController) root.launcherController.toggleLauncher(false);
                    }
                }
            }

            // 2. Windows 11 24H2 Clean Search Pill (216x32)
            Rectangle {
                id: searchPill
                width: 216
                height: 32
                anchors.verticalCenter: parent.verticalCenter
                radius: 16
                color: searchPillMouse.containsMouse ? "#20ffffff" : "#14ffffff"
                border.width: 1
                border.color: searchPillMouse.containsMouse ? "#2cffffff" : "#1affffff"
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 13
                    anchors.rightMargin: 12
                    spacing: 9

                    FluentIcon {
                        implicitWidth: 15
                        implicitHeight: 15
                        name: "search"
                        tint: Theme.color.onSurface
                    }
                    Text {
                        Layout.fillWidth: true
                        text: "検索"
                        font.family: Theme.font.ui
                        font.pixelSize: 13
                        color: Theme.color.onSurfaceVariant
                    }
                }

                MouseArea {
                    id: searchPillMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.closeAllFlyouts();
                        if (root.launcherController) root.launcherController.toggleLauncher(false);
                    }
                }
            }

            // 3. Windows 11 Layered Task View Button
            Rectangle {
                id: taskViewBtn
                width: 40
                height: 40
                radius: Theme.shape.controlRadius
                color: (root.overviewController && root.overviewController.opened)
                    ? Theme.color.surfaceActive
                    : (taskViewMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                // Authentic Win11 overlapping solid-gradient dual panes
                Item {
                    anchors.centerIn: parent
                    width: 21
                    height: 17
                    scale: taskViewMouse.pressed ? 0.86 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.motion.fast } }

                    // Rear dark-slate pane
                    Rectangle {
                        x: 0; y: 0; width: 14; height: 11; radius: 2.5
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#767676" }
                            GradientStop { position: 1.0; color: "#525252" }
                        }
                    }
                    // Front bright silver-white pane
                    Rectangle {
                        x: 6; y: 5; width: 15; height: 12; radius: 2.5
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#ffffff" }
                            GradientStop { position: 1.0; color: "#c8d0d8" }
                        }
                    }
                }

                // Workspace indicator dot on hover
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
                        root.closeAllFlyouts();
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

                    // Subtle top specular highlight on active tile
                    Rectangle {
                        visible: appTile.isActive
                        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 3; rightMargin: 3 }
                        height: 1
                        color: "#1effffff"
                    }

                    // Multi-window subtle stacked backing edge (authentic Win11)
                    Rectangle {
                        visible: appTile.isMulti
                        anchors { right: parent.right; rightMargin: -2.5; verticalCenter: parent.verticalCenter }
                        width: 2; height: 26; radius: 1
                        color: "#32ffffff"
                    }

                    IconImage {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: appMouse.pressed ? 1 : -1
                        source: Quickshell.iconPath(appTile.modelData.desktop?.icon || appTile.modelData.appId, "application-x-executable")
                        implicitSize: 24
                        scale: appMouse.pressed ? 0.85 : 1.0
                        Behavior on scale { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
                    }

                    // Windows 11 Running / Active Pill Indicator at bottom edge
                    Rectangle {
                        anchors {
                            horizontalCenter: parent.horizontalCenter
                            bottom: parent.bottom
                            bottomMargin: 1.5
                        }
                        height: 3
                        width: appTile.isActive ? 16 : (appTile.isRunning ? 6 : 0)
                        radius: 1.5
                        color: appTile.isActive ? Theme.color.primary : "#9e9e9e"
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
                            widgetsBoard.closeBoard();
                            root.trayOverflowOpen = false;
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

        // RIGHT: Tray Chevron (^), IME (あ/A), Quick Settings Cluster, Clock + Bell, Show Desktop
        RowLayout {
            id: rightCluster
            anchors {
                right: parent.right
                top: parent.top
                bottom: parent.bottom
            }
            spacing: 2

            // Recording Indicator Pill (only when active)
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
                    Rectangle { width: 8; height: 8; radius: 4; color: "#ff5252"; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        text: root.shellState ? root.shellState.formatTimerClock(root.shellState.recordingSeconds) : "00:00"
                        font.family: Theme.font.mono; font.pixelSize: 11; color: "#ffffff"
                    }
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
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
                    spacing: 5
                    FluentIcon {
                        implicitWidth: 13; implicitHeight: 13
                        anchors.verticalCenter: parent.verticalCenter
                        name: root.shellState && root.shellState.focusTimerRunning ? "pause" : "play"
                        tint: Theme.color.primary
                    }
                    Text {
                        text: root.shellState ? root.shellState.formatTimerClock(root.shellState.focusTimerSeconds) : ""
                        font.family: Theme.font.mono; font.pixelSize: 11; font.weight: Font.Medium; color: Theme.color.onSurface
                    }
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: if (root.shellState) root.shellState.toggleFocusTimerPause()
                }
            }

            // System Tray Overflow Chevron (^)
            Rectangle {
                visible: !!(root.shellState && root.shellState.showTray && SystemTray.items.values.length > 0)
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 32
                implicitHeight: 40
                radius: Theme.shape.controlRadius
                color: root.trayOverflowOpen ? Theme.color.surfaceActive : (trayChevronMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                FluentIcon {
                    anchors.centerIn: parent
                    implicitWidth: 14; implicitHeight: 14
                    name: root.trayOverflowOpen ? "chevron-down" : "chevron-up"
                    tint: Theme.color.onSurface
                }

                MouseArea {
                    id: trayChevronMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        quickSettings.closeFlyout();
                        notifCenter.closeFlyout();
                        widgetsBoard.closeBoard();
                        root.trayOverflowOpen = !root.trayOverflowOpen;
                    }
                }
            }

            // Japanese Windows 11 IME Indicator ("あ" / "A")
            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 32
                implicitHeight: 40
                radius: Theme.shape.controlRadius
                color: imeMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                Text {
                    anchors.centerIn: parent
                    text: root.imeLabel
                    font.family: Theme.font.ui
                    font.pixelSize: 13
                    font.weight: Font.Normal
                    color: Theme.color.onSurface
                }

                MouseArea {
                    id: imeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Quickshell.execDetached(["fcitx5-remote", "-t"]);
                        root.imeLabel = (root.imeLabel === "あ") ? "A" : "あ";
                    }
                }
            }

            // Quick Settings Cluster (Network + Volume) — Crisp Fluent Line Icons
            Rectangle {
                id: qsCluster
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: qsRow.implicitWidth + 16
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
                    spacing: 9

                    FluentIcon {
                        implicitWidth: 17; implicitHeight: 17
                        name: root.networkLabel === "WIFI"
                            ? "wifi-4"
                            : root.networkLabel === "ETH"
                                ? "ethernet"
                                : "globe-off"
                        tint: Theme.color.onSurface
                    }

                    FluentIcon {
                        implicitWidth: 17; implicitHeight: 17
                        name: root.volumeMuted || root.volumePercent <= 0
                            ? "volume-mute"
                            : root.volumePercent < 34
                                ? "volume-1"
                                : root.volumePercent < 67
                                    ? "volume-2"
                                    : "volume-3"
                        tint: Theme.color.onSurface
                    }
                }

                WheelHandler {
                    onWheel: event => root.adjustVolume(event.angleDelta.y > 0 ? 4 : -4)
                }

                MouseArea {
                    id: qsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        notifCenter.closeFlyout();
                        widgetsBoard.closeBoard();
                        root.trayOverflowOpen = false;
                        quickSettings.toggle();
                    }
                }
            }

            // Clock, Date & Persistent Notification Bell (Authentic Japanese Win11)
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
                            text: Qt.formatDateTime(root.panelDate, "H:mm")
                            font.family: Theme.font.ui
                            font.pixelSize: 12
                            font.weight: Font.Normal
                            color: Theme.color.onSurface
                        }
                        Text {
                            anchors.right: parent.right
                            text: Qt.formatDateTime(root.panelDate, "yyyy/MM/dd")
                            font.family: Theme.font.ui
                            font.pixelSize: 11
                            font.weight: Font.Normal
                            color: Theme.color.onSurface
                        }
                    }

                    // Persistent Win11 Notification Bell / Unread Pill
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

                        FluentIcon {
                            visible: parent.unread === 0
                            anchors.centerIn: parent
                            implicitWidth: 16; implicitHeight: 16
                            name: parent.dnd ? "bell-off" : "bell"
                            tint: parent.dnd ? Theme.color.onSurfaceMuted : Theme.color.onSurface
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
                        widgetsBoard.closeBoard();
                        root.trayOverflowOpen = false;
                        notifCenter.toggle();
                    }
                }
            }

            // Show Desktop Far-Right Slit
            Item {
                Layout.preferredWidth: 10
                Layout.fillHeight: true

                Rectangle {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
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
