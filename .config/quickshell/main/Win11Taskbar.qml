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
    property bool imeReady: false
    property bool imeOsdVisible: false
    property bool imeMenuOpen: false

    readonly property var hyprMonitor: Hyprland.monitorFor(root.screen)
    readonly property bool fullscreenActive: !!(hyprMonitor && hyprMonitor.activeWorkspace && hyprMonitor.activeWorkspace.hasFullscreen)
    readonly property int activeWorkspaceId: hyprMonitor?.activeWorkspace?.id ?? 1
    readonly property bool startOpen: !!(launcherController && launcherController.launcherOpen && !launcherController.searchMode)
    readonly property bool searchOpen: !!(launcherController && launcherController.launcherOpen && launcherController.searchMode)
    readonly property bool isPrimaryMonitor: !!(hyprMonitor && hyprMonitor.focused) || (Quickshell.screens.length > 0 && root.screen === Quickshell.screens[0])
    readonly property var taskbarEntries: taskbarController
        ? taskbarController.entriesForMonitor(hyprMonitor, !!(shellState && shellState.taskbarCurrentMonitorOnly))
        : []

    property bool trayOverflowOpen: false
    property var hoveredAppEntry: null
    property real hoveredAppX: 0
    property bool previewHovered: false
    property bool anyAppHovered: false
    property var contextEntry: null
    property real contextX: 0
    property bool barMenuOpen: false
    property real barMenuX: 0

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
        imeMenuOpen = false;
        barMenuOpen = false;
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
        function previewFirst(): void {
            if (root.taskbarEntries.length > 0) {
                const running = root.taskbarEntries.find(e => e.windows && e.windows.length > 0);
                if (running) {
                    root.hoveredAppX = (root.screen ? root.screen.width : 1920) / 2;
                    root.hoveredAppEntry = running;
                }
            }
        }
        function imeMenu(): void {
            quickSettings.closeFlyout();
            notifCenter.closeFlyout();
            root.imeMenuOpen = !root.imeMenuOpen;
        }
        function barMenu(): void {
            quickSettings.closeFlyout();
            notifCenter.closeFlyout();
            root.barMenuX = (root.screen ? root.screen.width : 1920) * 0.72;
            root.barMenuOpen = !root.barMenuOpen;
        }
        function imeOsd(): void { root.flashImeOsd(true); }
        function closeAll(): void { root.closeAllFlyouts(); }
    }

    // Poll fcitx5 IME state; real Windows 11 24H2 does NOT show center OSD by default unless enabled in Settings
    function flashImeOsd(forceShow) {
        if (!forceShow && !(root.shellState && root.shellState.imeCenterOsd)) return;
        if (!root.hyprMonitor || !root.hyprMonitor.focused || root.fullscreenActive) return;
        root.imeOsdVisible = true;
        imeOsdTimer.restart();
    }
    Timer {
        id: imeOsdTimer
        interval: 750
        onTriggered: root.imeOsdVisible = false
    }
    Process {
        id: imeProbe
        command: ["fcitx5-remote"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const state = this.text.trim();
                const nextLabel = (state === "2") ? "あ" : "A";
                if (root.imeReady && nextLabel !== root.imeLabel) {
                    root.imeLabel = nextLabel;
                    root.flashImeOsd();
                } else {
                    root.imeLabel = nextLabel;
                    root.imeReady = true;
                }
            }
        }
    }
    Timer {
        interval: 450
        repeat: true
        running: !root.fullscreenActive
        onTriggered: if (!imeProbe.running) imeProbe.running = true
    }

    // Authentic Windows 11 Center-Screen IME Switch Indicator ("あ" / "A" 68x68 dark Acrylic box)
    PanelWindow {
        id: imeOsdWin
        screen: root.screen
        visible: root.imeOsdVisible || imeOsdCard.opacity > 0.01
        anchors { left: true; right: true; top: true; bottom: true }
        color: "transparent"
        focusable: false
        exclusionMode: ExclusionMode.Ignore
        mask: Region { width: 0; height: 0 }
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "win11-acrylic"

        Rectangle {
            id: imeOsdCard
            anchors.centerIn: parent
            width: 88
            height: 88
            radius: 8
            color: "#e6222222"
            border.width: 1
            border.color: "#2cffffff"
            opacity: root.imeOsdVisible ? 1.0 : 0.0
            scale: root.imeOsdVisible ? 1.0 : 0.94
            Behavior on opacity { NumberAnimation { duration: root.imeOsdVisible ? 120 : 180; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.enterCurve } }

            Text {
                anchors.centerIn: parent
                text: root.imeLabel
                font.family: Theme.font.ui
                font.pixelSize: 40
                font.weight: Font.Light
                color: "#ffffff"
            }
        }
    }

    // Authentic Windows 11 Japanese IME Right-Click Context Menu above Taskbar (WinUI 3 MenuFlyout unfurl)
    PanelWindow {
        id: imeMenuWin
        screen: root.screen
        readonly property bool active: root.imeMenuOpen && !root.fullscreenActive
        onActiveChanged: if (active) imeMenuMotion.open(); else imeMenuMotion.close();
        visible: imeMenuMotion.windowVisible
        anchors { right: true; bottom: true }
        margins { right: 128; bottom: Theme.shape.taskbarHeight + 8 }
        implicitWidth: 214
        implicitHeight: Math.max(48, imeMenuCol.implicitHeight + 10)
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "win11-acrylic"

        PanelWindow {
            screen: root.screen
            visible: imeMenuWin.active
            anchors { left: true; right: true; top: true; bottom: true }
            margins.bottom: Theme.shape.taskbarHeight
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "win11-scrim"
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: root.imeMenuOpen = false
            }
        }

        Win11Motion {
            id: imeMenuMotion
            enterDuration: Theme.motion.menuEnter
            exitDuration: Theme.motion.menuExit
        }

        Rectangle {
            readonly property real fullH: imeMenuCol.implicitHeight + 10
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: Math.max(12, fullH * (0.28 + 0.72 * imeMenuMotion.progress))
            clip: true
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceFlyout
            border.width: 1
            border.color: Theme.color.outline

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: imeMenuCol
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 5 }
                spacing: 2
                transform: Translate { y: (1.0 - imeMenuMotion.progress) * 10 }

                Repeater {
                    model: [
                        { id: "hiragana", label: "ひらがな", key: "あ", active: root.imeLabel === "あ" },
                        { id: "direct",   label: "半角英数", key: "A",  active: root.imeLabel === "A" }
                    ]
                    delegate: Rectangle {
                        id: imOpt
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 34
                        radius: Theme.shape.controlRadius
                        color: imM.containsMouse ? Theme.color.surfaceHover : "transparent"

                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                            Item {
                                Layout.preferredWidth: 16
                                Layout.preferredHeight: 16
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 6; height: 6; radius: 3
                                    color: imOpt.modelData.active ? Theme.color.primary : "transparent"
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: imOpt.modelData.label
                                font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface
                            }
                            Text {
                                text: imOpt.modelData.key
                                font.family: Theme.font.ui; font.pixelSize: Theme.type.caption; color: Theme.color.onSurfaceMuted
                            }
                        }
                        MouseArea {
                            id: imM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.imeMenuOpen = false;
                                if (imOpt.modelData.id === "hiragana") {
                                    Quickshell.execDetached(["fcitx5-remote", "-o"]);
                                    root.imeLabel = "あ";
                                } else {
                                    Quickshell.execDetached(["fcitx5-remote", "-c"]);
                                    root.imeLabel = "A";
                                }
                                root.flashImeOsd(false);
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.color.divider }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 34
                    radius: Theme.shape.controlRadius
                    color: imCfgM.containsMouse ? Theme.color.surfaceHover : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                        FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "settings"; tint: Theme.color.onSurface }
                        Text { text: "IME 設定"; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                    }
                    MouseArea {
                        id: imCfgM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.imeMenuOpen = false;
                            if (root.shellState) root.shellState.openSettingsPage(root.screen, 4);
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: previewHideTimer
        interval: 130
        onTriggered: {
            if (!root.previewHovered && !root.anyAppHovered) root.hoveredAppEntry = null;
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
        onBackToWidgets: {
            tools.closeTools();
            widgetsBoard.openBoard();
        }
    }

    // Windows 11 System Tray Overflow Flyout (WinUI 3 upward unfurl above ^ chevron)
    PanelWindow {
        id: trayOverflowWin
        screen: root.screen
        readonly property var trayItems: SystemTray.items.values || []
        readonly property int cols: Math.min(4, Math.max(1, trayItems.length))
        readonly property int rows: Math.max(1, Math.ceil(trayItems.length / cols))
        readonly property bool active: root.trayOverflowOpen && !root.fullscreenActive && trayItems.length > 0
        onActiveChanged: if (active) trayOvMotion.open(); else trayOvMotion.close();
        visible: trayOvMotion.windowVisible
        anchors { right: true; bottom: true }
        margins { right: 196; bottom: Theme.shape.taskbarHeight + 10 }
        implicitWidth: cols * 40 + 16
        implicitHeight: rows * 40 + 16
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "win11-acrylic"

        PanelWindow {
            screen: root.screen
            visible: trayOverflowWin.active
            anchors { left: true; right: true; top: true; bottom: true }
            margins.bottom: Theme.shape.taskbarHeight
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "win11-scrim"
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: root.trayOverflowOpen = false
            }
        }

        Win11Motion {
            id: trayOvMotion
            enterDuration: Theme.motion.menuEnter
            exitDuration: Theme.motion.menuExit
        }

        Rectangle {
            id: trayFlyoutCard
            readonly property int cols: trayOverflowWin.cols
            readonly property int rows: trayOverflowWin.rows
            readonly property real fullH: rows * 40 + 16
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: Math.max(14, fullH * (0.28 + 0.72 * trayOvMotion.progress))
            clip: true
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceContainer
            border.width: 1
            border.color: Theme.color.outline

            MouseArea { anchors.fill: parent }

            Grid {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 8
                transform: Translate { y: (1.0 - trayOvMotion.progress) * 10 }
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

    // Authentic Windows 11 App Window Hover Preview Cards (VSync edge-clipped rise + smooth DWM X-glide & width morph!)
    PanelWindow {
        id: appPreviewWindow
        screen: root.screen
        property var cachedEntry: null
        property bool closing: false
        property bool liveReady: false
        readonly property bool shown: !root.fullscreenActive && !!root.hoveredAppEntry && (root.hoveredAppEntry.windows ? root.hoveredAppEntry.windows.length > 0 : false) && !root.contextEntry
        readonly property var entry: shown ? root.hoveredAppEntry : cachedEntry
        readonly property var wins: entry && entry.windows ? entry.windows : []
        onShownChanged: {
            if (shown) {
                closing = false;
                cachedEntry = root.hoveredAppEntry;
                liveReady = false;
                previewMotion.open();
            } else if (cachedEntry) {
                closing = true;
                previewMotion.close();
            }
        }
        visible: previewMotion.windowVisible
        anchors { left: true; right: true; bottom: true }
        margins.bottom: Theme.shape.taskbarHeight
        implicitHeight: 184
        color: "transparent"
        focusable: false
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "win11-acrylic"
        mask: Region { item: previewHoverZone }

        Win11Motion {
            id: previewMotion
            enterDuration: 195
            exitDuration: 135
            onEntered: appPreviewWindow.liveReady = true
            onExited: {
                appPreviewWindow.closing = false;
                appPreviewWindow.liveReady = false;
                root.previewHovered = false;
                if (!appPreviewWindow.shown) appPreviewWindow.cachedEntry = null;
            }
        }

        // Invisible bottom hover bridge extending right down to the taskbar edge so cursor NEVER loses hover!
        Item {
            id: previewHoverZone
            readonly property real targetW: Math.min(1156, Math.max(236, previewRow.implicitWidth + 16))
            readonly property real targetX: Math.max(12, Math.min(parent.width - targetW - 12, Math.round(root.hoveredAppX - targetW / 2)))
            x: targetX
            y: parent.height - height
            width: targetW
            height: 182
            clip: true

            Behavior on x {
                enabled: appPreviewWindow.shown && previewMotion.progress > 0.25
                NumberAnimation {
                    duration: 210
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.motion.standardCurve
                }
            }
            Behavior on width {
                enabled: appPreviewWindow.shown && previewMotion.progress > 0.25
                NumberAnimation {
                    duration: 195
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.motion.standardCurve
                }
            }

            HoverHandler {
                id: previewZoneHover
                onHoveredChanged: {
                    root.previewHovered = hovered;
                    if (hovered) previewHideTimer.stop();
                    else if (!root.anyAppHovered) previewHideTimer.restart();
                }
            }

            Rectangle {
                id: previewFrame
                anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom; bottomMargin: 8 }
                radius: Theme.shape.flyoutRadius
                color: Theme.color.surfaceContainer
                border.width: 1
                border.color: Theme.color.outline
                // Slides cleanly up from behind Taskbar seam at full Acrylic alpha (ZERO blur pop!)
                transform: Translate {
                    y: (1.0 - previewMotion.progress) * (previewFrame.height + 16)
                }

                // Subtle top glass specular highlight
                Rectangle {
                    anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 4; rightMargin: 4 }
                    height: 1; color: "#1cffffff"
                }

                Row {
                    id: previewRow
                    anchors.centerIn: parent
                    spacing: 8

                    Repeater {
                        model: appPreviewWindow.wins.slice(0, 5)
                        delegate: Rectangle {
                            id: winCard
                            required property var modelData
                            readonly property bool hovered: winHover.hovered || closeWinMouse.containsMouse
                            width: 220
                            height: 154
                            radius: Theme.shape.controlRadius
                            color: hovered ? "#16ffffff" : "transparent"
                            Behavior on color { ColorAnimation { duration: 85 } }

                            HoverHandler { id: winHover }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 6
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 22
                                    spacing: 7

                                    IconImage {
                                        visible: !!appPreviewWindow.entry
                                        source: visible ? Quickshell.iconPath(appPreviewWindow.entry.desktop?.icon || appPreviewWindow.entry.appId, "application-x-executable") : ""
                                        implicitSize: 16
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: winCard.modelData.title || winCard.modelData.lastIpcObject?.title || "Window"
                                        font.family: Theme.font.ui
                                        font.pixelSize: Theme.type.caption
                                        color: Theme.color.onSurface
                                        elide: Text.ElideRight
                                    }
                                    Rectangle {
                                        visible: winCard.hovered
                                        width: 24; height: 22; radius: Theme.shape.controlRadius
                                        color: closeWinMouse.containsMouse ? Theme.color.errorFill : "transparent"
                                        FluentIcon {
                                            anchors.centerIn: parent
                                            implicitWidth: 10; implicitHeight: 10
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

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 4
                                    color: "#44000000"
                                    border.width: 1
                                    border.color: winCard.hovered ? "#44ffffff" : "#1cffffff"
                                    clip: true

                                    ScreencopyView {
                                        anchors.fill: parent
                                        captureSource: (appPreviewWindow.shown || appPreviewWindow.closing) ? winCard.modelData.wayland : null
                                        live: appPreviewWindow.shown && appPreviewWindow.liveReady
                                        paintCursor: false
                                    }
                                }
                            }

                            MouseArea {
                                id: winMouse
                                anchors.fill: parent
                                anchors.topMargin: 28
                                cursorShape: Qt.PointingHandCursor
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
    }

    // Windows 11 App Right-Click Jump List Menu (Authentic Win11 Acrylic Jump List)
    PanelWindow {
        id: contextMenuWindow
        screen: root.screen
        property var cachedEntry: null
        readonly property bool active: !!root.contextEntry && !root.fullscreenActive
        readonly property var entry: active ? root.contextEntry : cachedEntry
        readonly property bool isPinned: !!(entry && root.taskbarController && root.taskbarController.isPinned(entry.id))
        readonly property bool hasWindows: !!(entry && entry.windows && entry.windows.length > 0)
        readonly property var desktopActions: (entry && entry.desktop && entry.desktop.actions) ? entry.desktop.actions : []
        readonly property real screenW: root.screen ? root.screen.width : 1920
        readonly property int menuW: 256
        readonly property int padV: 6
        readonly property int padH: 4
        onEntryChanged: {
            if (active && root.contextEntry) cachedEntry = root.contextEntry;
        }
        onActiveChanged: {
            if (active) {
                cachedEntry = root.contextEntry;
                ctxMenuMotion.open();
            } else {
                ctxMenuMotion.close();
            }
        }
        visible: ctxMenuMotion.windowVisible
        anchors { left: true; bottom: true }
        margins {
            left: Math.max(12, Math.min(screenW - menuW - 12, Math.round(root.contextX - menuW / 2)))
            bottom: Theme.shape.taskbarHeight + 12
        }
        implicitWidth: menuW
        implicitHeight: Math.max(44, ctxCol.height + padV * 2)
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "win11-acrylic"

        PanelWindow {
            screen: root.screen
            visible: contextMenuWindow.active
            anchors { left: true; right: true; top: true; bottom: true }
            margins.bottom: Theme.shape.taskbarHeight
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "win11-scrim"
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: root.contextEntry = null
            }
        }

        Win11Motion {
            id: ctxMenuMotion
            enterDuration: Theme.motion.menuEnter
            exitDuration: Theme.motion.menuExit
            onExited: if (!contextMenuWindow.active) contextMenuWindow.cachedEntry = null
        }

        Rectangle {
            readonly property real fullH: ctxCol.height + contextMenuWindow.padV * 2
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: Math.max(12, fullH * (0.28 + 0.72 * ctxMenuMotion.progress))
            clip: true
            radius: 8
            color: "#80181b20"
            border.width: 1
            border.color: "#52000000"

            // Subtle inner glass highlight matching Win11 Jump List border
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: 7
                color: "transparent"
                border.width: 1
                border.color: "#16ffffff"
            }

            MouseArea { anchors.fill: parent }

            Column {
                id: ctxCol
                anchors {
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                    leftMargin: contextMenuWindow.padH
                    rightMargin: contextMenuWindow.padH
                    bottomMargin: contextMenuWindow.padV
                }
                spacing: 2
                transform: Translate { y: (1.0 - ctxMenuMotion.progress) * 8 }

                // "タスク" Section (Desktop Actions from .desktop file, matching Win11 Jump List)
                Item {
                    visible: contextMenuWindow.desktopActions.length > 0
                    width: ctxCol.width
                    height: 26

                    Text {
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                        text: "タスク"
                        font.family: Theme.font.ui
                        font.pixelSize: 12
                        color: "#a8ffffff"
                        elide: Text.ElideRight
                    }
                }

                Repeater {
                    model: contextMenuWindow.desktopActions
                    delegate: Rectangle {
                        id: actionRow
                        required property var modelData
                        width: ctxCol.width
                        height: 32
                        radius: 4
                        color: actionMouse.containsMouse ? "#16ffffff" : "transparent"
                        border.width: actionMouse.containsMouse ? 1 : 0
                        border.color: "#0effffff"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 12

                            Item {
                                implicitWidth: 16
                                implicitHeight: 16
                                IconImage {
                                    anchors.centerIn: parent
                                    visible: !!(actionRow.modelData && actionRow.modelData.icon)
                                    source: visible ? Quickshell.iconPath(actionRow.modelData.icon, "") : ""
                                    implicitSize: 16
                                }
                                FluentIcon {
                                    anchors.centerIn: parent
                                    visible: !(actionRow.modelData && actionRow.modelData.icon)
                                    implicitWidth: 14
                                    implicitHeight: 14
                                    name: "snip-window"
                                    tint: "#e6ffffff"
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: actionRow.modelData ? (actionRow.modelData.name || "") : ""
                                font.family: Theme.font.ui
                                font.pixelSize: 13
                                color: "#f5ffffff"
                                elide: Text.ElideRight
                            }
                        }
                        MouseArea {
                            id: actionMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (actionRow.modelData) actionRow.modelData.execute();
                                root.contextEntry = null;
                            }
                        }
                    }
                }

                // Full-width subtle Win11 Jump List separator
                Item {
                    visible: contextMenuWindow.desktopActions.length > 0
                    width: ctxCol.width
                    height: 9

                    Rectangle {
                        x: -contextMenuWindow.padH + 1
                        width: ctxCol.width + contextMenuWindow.padH * 2 - 2
                        anchors.verticalCenter: parent.verticalCenter
                        height: 1
                        color: "#16ffffff"
                    }
                }

                // Open new instance / App entry
                Rectangle {
                    visible: !!(contextMenuWindow.entry && contextMenuWindow.entry.desktop)
                    width: ctxCol.width
                    height: 32
                    radius: 4
                    color: newWinMouse.containsMouse ? "#16ffffff" : "transparent"
                    border.width: newWinMouse.containsMouse ? 1 : 0
                    border.color: "#0effffff"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12

                        Item {
                            implicitWidth: 16
                            implicitHeight: 16
                            IconImage {
                                anchors.centerIn: parent
                                visible: !!contextMenuWindow.entry
                                source: visible ? Quickshell.iconPath(contextMenuWindow.entry.desktop?.icon || contextMenuWindow.entry.appId, "application-x-executable") : ""
                                implicitSize: 16
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: contextMenuWindow.entry ? (contextMenuWindow.entry.desktop?.name || contextMenuWindow.entry.appId) : ""
                            font.family: Theme.font.ui
                            font.pixelSize: 13
                            color: "#f5ffffff"
                            elide: Text.ElideRight
                        }
                    }
                    MouseArea {
                        id: newWinMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.taskbarController && contextMenuWindow.entry) root.taskbarController.launchNew(contextMenuWindow.entry);
                            root.contextEntry = null;
                        }
                    }
                }

                // Pin / Unpin from Taskbar
                Rectangle {
                    visible: !!(contextMenuWindow.entry && contextMenuWindow.entry.desktop)
                    width: ctxCol.width
                    height: 32
                    radius: 4
                    color: pinMouse.containsMouse ? "#16ffffff" : "transparent"
                    border.width: pinMouse.containsMouse ? 1 : 0
                    border.color: "#0effffff"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12

                        Item {
                            implicitWidth: 16
                            implicitHeight: 16
                            FluentIcon {
                                anchors.centerIn: parent
                                implicitWidth: 14
                                implicitHeight: 14
                                name: contextMenuWindow.isPinned ? "unpin" : "pin"
                                tint: "#e6ffffff"
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: contextMenuWindow.isPinned ? "タスクバーからピン留めを外す" : "タスクバーにピン留めする"
                            font.family: Theme.font.ui
                            font.pixelSize: 13
                            color: "#f5ffffff"
                            elide: Text.ElideRight
                        }
                    }
                    MouseArea {
                        id: pinMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.taskbarController && contextMenuWindow.entry) root.taskbarController.togglePin(contextMenuWindow.entry.id);
                            root.contextEntry = null;
                        }
                    }
                }

                // End Task (Windows 11 Developer Mode style)
                Rectangle {
                    visible: contextMenuWindow.hasWindows
                    width: ctxCol.width
                    height: 32
                    radius: 4
                    color: endTaskMouse.containsMouse ? "#16ffffff" : "transparent"
                    border.width: endTaskMouse.containsMouse ? 1 : 0
                    border.color: "#0effffff"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12

                        Item {
                            implicitWidth: 16
                            implicitHeight: 16
                            FluentIcon {
                                anchors.centerIn: parent
                                implicitWidth: 14
                                implicitHeight: 14
                                name: "end-task"
                                tint: "#e6ffffff"
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: "タスクを終了する"
                            font.family: Theme.font.ui
                            font.pixelSize: 13
                            color: "#f5ffffff"
                            elide: Text.ElideRight
                        }
                    }
                    MouseArea {
                        id: endTaskMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.taskbarController && contextMenuWindow.entry) {
                                root.taskbarController.killWindows(contextMenuWindow.entry, root.hyprMonitor, !!(root.shellState && root.shellState.taskbarCurrentMonitorOnly));
                            }
                            root.contextEntry = null;
                        }
                    }
                }

                // Close Window(s)
                Rectangle {
                    visible: contextMenuWindow.hasWindows
                    width: ctxCol.width
                    height: 32
                    radius: 4
                    color: closeAllMouse.containsMouse ? "#16ffffff" : "transparent"
                    border.width: closeAllMouse.containsMouse ? 1 : 0
                    border.color: "#0effffff"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12

                        Item {
                            implicitWidth: 16
                            implicitHeight: 16
                            FluentIcon {
                                anchors.centerIn: parent
                                implicitWidth: 12
                                implicitHeight: 12
                                name: "close"
                                tint: "#e6ffffff"
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: (contextMenuWindow.entry && contextMenuWindow.entry.windows.length > 1) ? "すべてのウィンドウを閉じる" : "ウィンドウを閉じる"
                            font.family: Theme.font.ui
                            font.pixelSize: 13
                            color: "#f5ffffff"
                            elide: Text.ElideRight
                        }
                    }
                    MouseArea {
                        id: closeAllMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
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

    // Authentic Windows 11 Empty Taskbar Right-Click Menu (Tight-fitted WinUI 3 upward MenuFlyout unfurl)
    PanelWindow {
        id: barMenuWin
        screen: root.screen
        readonly property bool active: root.barMenuOpen && !root.fullscreenActive
        readonly property real screenW: root.screen ? root.screen.width : 1920
        onActiveChanged: if (active) barMenuMotion.open(); else barMenuMotion.close();
        visible: barMenuMotion.windowVisible
        anchors { left: true; bottom: true }
        margins {
            left: Math.max(12, Math.min(screenW - 224 - 12, Math.round(root.barMenuX - 112)))
            bottom: Theme.shape.taskbarHeight + 8
        }
        implicitWidth: 224
        implicitHeight: Math.max(46, barMenuCol.implicitHeight + 10)
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "win11-acrylic"

        PanelWindow {
            screen: root.screen
            visible: barMenuWin.active
            anchors { left: true; right: true; top: true; bottom: true }
            margins.bottom: Theme.shape.taskbarHeight
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "win11-scrim"
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: root.barMenuOpen = false
            }
        }

        Win11Motion {
            id: barMenuMotion
            enterDuration: Theme.motion.menuEnter
            exitDuration: Theme.motion.menuExit
        }

        Rectangle {
            readonly property real fullH: barMenuCol.implicitHeight + 10
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: Math.max(12, fullH * (0.28 + 0.72 * barMenuMotion.progress))
            clip: true
            radius: Theme.shape.flyoutRadius
            color: Theme.color.surfaceFlyout
            border.width: 1
            border.color: Theme.color.outline

            MouseArea { anchors.fill: parent }

            ColumnLayout {
                id: barMenuCol
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 5 }
                spacing: 2
                transform: Translate { y: (1.0 - barMenuMotion.progress) * 10 }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 34
                    radius: Theme.shape.controlRadius
                    color: tmM.containsMouse ? Theme.color.surfaceHover : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                        FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "display"; tint: Theme.color.onSurface }
                        Text { text: "タスク マネージャー"; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                    }
                    MouseArea {
                        id: tmM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.barMenuOpen = false;
                            Quickshell.execDetached(["/home/hasilan/Projects/win11-taskmgr/launch.sh"]);
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 34
                    radius: Theme.shape.controlRadius
                    color: tbSetM.containsMouse ? Theme.color.surfaceHover : "transparent"
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 10
                        FluentIcon { implicitWidth: 16; implicitHeight: 16; name: "settings"; tint: Theme.color.onSurface }
                        Text { text: "タスクバーの設定"; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                    }
                    MouseArea {
                        id: tbSetM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.barMenuOpen = false;
                            if (root.shellState) root.shellState.openSettingsPage(root.screen, 3);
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

        // Empty-space left click dismisses flyouts/Start; right click -> Task Manager & Taskbar Settings
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: function(event) {
                root.closeAllFlyouts();
                if (root.launcherController && root.launcherController.launcherOpen) root.launcherController.closeLauncher();
                if (event.button === Qt.RightButton) {
                    root.barMenuX = event.x;
                    root.barMenuOpen = true;
                }
            }
        }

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

        // CENTER: Start, Search Pill, Task View, Pinned & Running Apps (smooth Win11 drag-to-reorder without breaking grab!)
        Row {
            id: centerCluster
            anchors.centerIn: parent
            spacing: 4
            property string dragId: ""
            property int dragFromIdx: -1
            property int dragTargetIdx: -1
            property real dragOffsetX: 0
            property bool dragActive: false

            // 1. Windows 11 Start Button (Single Diagonal Gradient 4-Pane Official SVG)
            Rectangle {
                id: startBtn
                width: 40
                height: 40
                radius: Theme.shape.controlRadius
                color: root.startOpen ? "#10ffffff" : (startMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                border.width: root.startOpen ? 1 : 0
                border.color: "#14ffffff"
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                Image {
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    source: Qt.resolvedUrl("icons/win11-start.svg")
                    sourceSize.width: 48
                    sourceSize.height: 48
                    smooth: true
                    mipmap: true
                    scale: startMouse.pressed ? 0.84 : 1.0
                    Behavior on scale {
                        NumberAnimation {
                            duration: startMouse.pressed ? 80 : 180
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.motion.enterCurve
                        }
                    }
                }

                MouseArea {
                    id: startMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: {
                        if (root.hoveredAppEntry && !root.previewHovered) previewHideTimer.restart();
                    }
                    onClicked: {
                        root.closeAllFlyouts();
                        if (root.launcherController) root.launcherController.toggleLauncher(false);
                    }
                }
            }

            // 2. Windows 11 24H2 Authentic Interactive Search Pill (opens live Search view immediately focused!)
            Rectangle {
                id: searchPill
                width: 224
                height: 32
                anchors.verticalCenter: parent.verticalCenter
                radius: 16
                color: root.searchOpen
                    ? "#24ffffff"
                    : (searchPillMouse.containsMouse ? "#1cffffff" : "#14ffffff")
                border.width: 1
                border.color: root.searchOpen
                    ? "#44ffffff"
                    : (searchPillMouse.containsMouse ? "#2cffffff" : "#1effffff")
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 9

                    FluentIcon {
                        implicitWidth: 15
                        implicitHeight: 15
                        name: "search"
                        flipX: true
                        tint: Theme.color.onSurface
                    }
                    Text {
                        Layout.fillWidth: true
                        text: "検索"
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.type.body
                        color: "#dadada"
                    }
                }

                MouseArea {
                    id: searchPillMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.closeAllFlyouts();
                        if (root.launcherController) root.launcherController.toggleSearch();
                    }
                }
            }

            // 3. Windows 11 Layered Task View Button (Official High-Contrast SVG)
            Rectangle {
                id: taskViewBtn
                width: 40
                height: 40
                radius: Theme.shape.controlRadius
                color: (root.overviewController && root.overviewController.opened)
                    ? "#14ffffff"
                    : (taskViewMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                Image {
                    anchors.centerIn: parent
                    width: 22
                    height: 22
                    source: Qt.resolvedUrl("icons/win11-taskview.svg")
                    sourceSize.width: 44
                    sourceSize.height: 44
                    smooth: true
                    mipmap: true
                    scale: taskViewMouse.pressed ? 0.86 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.motion.fast } }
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

            // 4. Pinned & Running Applications (Drag horizontally to reorder like real Windows 11!)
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
                    readonly property bool isBeingDragged: centerCluster.dragActive && centerCluster.dragId === modelData.id
                    readonly property real siblingShiftX: {
                        if (!centerCluster.dragActive || isBeingDragged) return 0;
                        const from = centerCluster.dragFromIdx;
                        const to = centerCluster.dragTargetIdx;
                        if (from < 0 || to < 0 || from === to) return 0;
                        if (from < to && index > from && index <= to) return -44;
                        if (from > to && index >= to && index < from) return 44;
                        return 0;
                    }

                    width: 40
                    height: 40
                    z: isBeingDragged ? 30 : 1
                    radius: Theme.shape.controlRadius
                    color: isBeingDragged
                        ? "#22ffffff"
                        : (isActive ? "#12ffffff" : (appMouse.containsMouse ? Theme.color.surfaceHover : "transparent"))
                    border.width: (isActive || isBeingDragged) ? 1 : 0
                    border.color: isBeingDragged ? "#38ffffff" : "#18ffffff"
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                    transform: Translate {
                        x: appTile.isBeingDragged ? centerCluster.dragOffsetX : appTile.siblingShiftX
                        Behavior on x {
                            enabled: !appTile.isBeingDragged
                            NumberAnimation {
                                duration: 165
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Theme.motion.enterCurve
                            }
                        }
                    }

                    // Subtle top specular highlight on active tile
                    Rectangle {
                        visible: appTile.isActive
                        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 3; rightMargin: 3 }
                        height: 1
                        color: "#1cffffff"
                    }

                    // Multi-window subtle stacked backing edge (authentic Win11)
                    Rectangle {
                        visible: appTile.isMulti
                        anchors { right: parent.right; rightMargin: -2.5; verticalCenter: parent.verticalCenter }
                        width: 2; height: 26; radius: 1
                        color: "#36ffffff"
                    }

                    IconImage {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: appTile.isBeingDragged ? -2 : (appMouse.pressed ? 1.5 : -1)
                        source: Quickshell.iconPath(appTile.modelData.desktop?.icon || appTile.modelData.appId, "application-x-executable")
                        implicitSize: 24
                        scale: appTile.isBeingDragged ? 1.06 : (appMouse.pressed ? 0.85 : 1.0)
                        Behavior on anchors.verticalCenterOffset {
                            NumberAnimation { duration: 140; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.enterCurve }
                        }
                        Behavior on scale {
                            NumberAnimation {
                                duration: appMouse.pressed ? 80 : 180
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Theme.motion.enterCurve
                            }
                        }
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
                        color: appTile.isActive ? Theme.color.primary : "#a0a0a0"
                        visible: appTile.isRunning
                        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.motion.enterCurve } }
                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    }

                    MouseArea {
                        id: appMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        cursorShape: appTile.isBeingDragged ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                        property real pressBarX: 0
                        property bool dragged: false

                        onEntered: {
                            if (appTile.isRunning && !centerCluster.dragActive) {
                                root.anyAppHovered = true;
                                previewHideTimer.stop();
                                const pt = appTile.mapToItem(barSurface, appTile.width / 2, 0);
                                root.hoveredAppX = pt.x;
                                root.hoveredAppEntry = appTile.modelData;
                            } else {
                                root.anyAppHovered = false;
                                if (root.hoveredAppEntry) previewHideTimer.restart();
                            }
                        }
                        onExited: {
                            root.anyAppHovered = false;
                            if (root.hoveredAppEntry) {
                                previewHideTimer.restart();
                            }
                        }
                        onPressed: function(event) {
                            dragged = false;
                            if (event.button === Qt.LeftButton) {
                                pressBarX = appTile.mapToItem(barSurface, event.x, 0).x;
                            }
                        }
                        onPositionChanged: function(event) {
                            if (!(event.buttons & Qt.LeftButton)) return;
                            const curBarX = appTile.mapToItem(barSurface, event.x, 0).x;
                            const dx = curBarX - pressBarX;
                            if (!dragged && Math.abs(dx) > 6) {
                                dragged = true;
                                root.hoveredAppEntry = null;
                                centerCluster.dragId = appTile.modelData.id;
                                centerCluster.dragFromIdx = appTile.index;
                                centerCluster.dragTargetIdx = appTile.index;
                                centerCluster.dragActive = true;
                            }
                            if (dragged) {
                                const minDx = -centerCluster.dragFromIdx * 44;
                                const maxDx = (root.taskbarEntries.length - 1 - centerCluster.dragFromIdx) * 44;
                                centerCluster.dragOffsetX = Math.max(minDx - 12, Math.min(maxDx + 12, dx));
                                const step = Math.round(centerCluster.dragOffsetX / 44);
                                centerCluster.dragTargetIdx = Math.max(0, Math.min(root.taskbarEntries.length - 1, centerCluster.dragFromIdx + step));
                            }
                        }
                        onReleased: function(event) {
                            if (dragged) {
                                const fromIdx = centerCluster.dragFromIdx;
                                const toIdx = centerCluster.dragTargetIdx;
                                const visIds = root.taskbarEntries.map(e => e.id);
                                dragged = false;
                                centerCluster.dragActive = false;
                                centerCluster.dragId = "";
                                centerCluster.dragFromIdx = -1;
                                centerCluster.dragTargetIdx = -1;
                                centerCluster.dragOffsetX = 0;
                                if (root.taskbarController && fromIdx >= 0 && toIdx >= 0 && fromIdx !== toIdx) {
                                    root.taskbarController.move(fromIdx, toIdx, visIds);
                                }
                                return;
                            }
                            quickSettings.closeFlyout();
                            notifCenter.closeFlyout();
                            widgetsBoard.closeBoard();
                            root.trayOverflowOpen = false;
                            root.barMenuOpen = false;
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
                        onCanceled: {
                            if (dragged) {
                                dragged = false;
                                centerCluster.dragActive = false;
                                centerCluster.dragId = "";
                                centerCluster.dragFromIdx = -1;
                                centerCluster.dragTargetIdx = -1;
                                centerCluster.dragOffsetX = 0;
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

            // Japanese Windows 11 IME Indicator ("あ" / "A") — LMB toggles + center OSD, RMB opens Win11 IME menu
            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 30
                implicitHeight: 40
                radius: Theme.shape.controlRadius
                color: root.imeMenuOpen ? Theme.color.surfaceActive : (imeMouse.containsMouse ? Theme.color.surfaceHover : "transparent")
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                Text {
                    anchors.centerIn: parent
                    text: root.imeLabel
                    font.family: Theme.font.ui
                    font.pixelSize: 14
                    font.weight: Font.Normal
                    color: Theme.color.onSurface
                }

                MouseArea {
                    id: imeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: function(event) {
                        quickSettings.closeFlyout();
                        notifCenter.closeFlyout();
                        widgetsBoard.closeBoard();
                        root.trayOverflowOpen = false;
                        if (event.button === Qt.RightButton) {
                            root.imeMenuOpen = !root.imeMenuOpen;
                        } else {
                            root.imeMenuOpen = false;
                            Quickshell.execDetached(["fcitx5-remote", "-t"]);
                            root.imeLabel = (root.imeLabel === "あ") ? "A" : "あ";
                            root.flashImeOsd(false);
                        }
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
                            font.pixelSize: 12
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
