import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

// Authentic Windows 11 (24H2) Alt + Tab Window Switcher
// Live ScreencopyView thumbnails, crisp 2px white selection frame, release Alt to commit
PanelWindow {
    id: root
    property var shellState

    property bool opened: false
    property bool closing: false
    property int selectedIndex: 0
    property var windowList: []
    property var mruOrder: [] // Tracks recent focused window addresses for authentic Alt+Tab ordering

    function normalizeAddr(raw) {
        if (!raw) return "";
        return raw.startsWith("0x") ? raw : ("0x" + raw);
    }

    function desktopForWin(win) {
        if (!win) return null;
        const ipc = win.lastIpcObject;
        const candidates = [win.wayland?.appId, ipc?.class, ipc?.initialClass].filter(Boolean);
        for (let i = 0; i < candidates.length; ++i) {
            const d = DesktopEntries.heuristicLookup(candidates[i])
                || DesktopEntries.heuristicLookup(candidates[i].toLowerCase());
            if (d) return d;
        }
        return null;
    }

    function iconForWin(win) {
        const d = desktopForWin(win);
        return Quickshell.iconPath(d ? d.icon : "application-x-executable", "application-x-executable");
    }

    function appNameForWin(win) {
        if (!win) return "Window";
        const d = desktopForWin(win);
        if (d && d.name) return d.name;
        const ipc = win.lastIpcObject;
        return (win.wayland && win.wayland.appId) || (ipc && ipc.class) || "Window";
    }

    function recordActiveMru() {
        for (const w of Hyprland.toplevels.values) {
            if (w && w.address && w.activated) {
                const a = normalizeAddr(w.address);
                if (mruOrder.length === 0 || mruOrder[0] !== a) {
                    mruOrder = [a, ...mruOrder.filter(x => x !== a)].slice(0, 40);
                }
                break;
            }
        }
    }

    Timer {
        interval: 600
        repeat: true
        running: !root.opened
        onTriggered: root.recordActiveMru()
    }

    function rebuildWindowList() {
        Hyprland.refreshToplevels();
        const wins = [];
        for (const w of Hyprland.toplevels.values) {
            if (w && w.address) wins.push(w);
        }
        wins.sort((a, b) => {
            if (a.activated !== b.activated) return a.activated ? -1 : 1;
            const ai = mruOrder.indexOf(normalizeAddr(a.address));
            const bi = mruOrder.indexOf(normalizeAddr(b.address));
            if (ai >= 0 && bi >= 0) return ai - bi;
            if (ai >= 0) return -1;
            if (bi >= 0) return 1;
            return 0;
        });
        windowList = wins;
    }

    function focusMonitor() {
        for (let i = 0; i < Quickshell.screens.length; ++i) {
            const candidate = Quickshell.screens[i];
            const mon = Hyprland.monitorFor(candidate);
            if (mon && mon.focused) { screen = candidate; return; }
        }
        if (Quickshell.screens.length > 0) screen = Quickshell.screens[0];
    }

    function step(delta) {
        if (!opened) {
            focusMonitor();
            rebuildWindowList();
            if (windowList.length === 0) return;
            selectedIndex = windowList.length > 1 ? (delta > 0 ? 1 : windowList.length - 1) : 0;
            closeTimer.stop();
            closing = false;
            opened = true;
            Qt.callLater(() => switcherCard.forceActiveFocus());
        } else {
            if (windowList.length === 0) { cancelSwitcher(); return; }
            selectedIndex = (selectedIndex + delta + windowList.length) % windowList.length;
        }
    }

    function openPreviewOnly() {
        focusMonitor();
        rebuildWindowList();
        if (windowList.length === 0) return;
        selectedIndex = windowList.length > 1 ? 1 : 0;
        closeTimer.stop();
        closing = false;
        opened = true;
        Qt.callLater(() => switcherCard.forceActiveFocus());
    }

    function commitSelection() {
        if (!opened) return;
        const win = (selectedIndex >= 0 && selectedIndex < windowList.length) ? windowList[selectedIndex] : null;
        cancelSwitcher();
        if (win && win.address) {
            const addr = normalizeAddr(win.address);
            mruOrder = [addr, ...mruOrder.filter(x => x !== addr)].slice(0, 40);
            Hyprland.dispatch(Hyprland.usingLua
                ? "hl.dsp.focus({ window = 'address:" + addr + "' })"
                : "focuswindow address:" + addr);
        }
    }

    function closeWin(win) {
        if (!win || !win.address) return;
        const addr = normalizeAddr(win.address);
        Hyprland.dispatch(Hyprland.usingLua
            ? "hl.dsp.window.close({ window = 'address:" + addr + "' })"
            : "closewindow address:" + addr);
        windowList = windowList.filter(w => normalizeAddr(w.address) !== addr);
        if (windowList.length === 0) cancelSwitcher();
        else selectedIndex = Math.min(selectedIndex, windowList.length - 1);
    }

    function cancelSwitcher() {
        if (!opened) return;
        opened = false;
        closing = true;
        closeTimer.restart();
    }

    IpcHandler {
        target: "alttab"
        function next(): void { root.step(1); }
        function prev(): void { root.step(-1); }
        function commit(): void { root.commitSelection(); }
        function open(): void { root.openPreviewOnly(); }
        function close(): void { root.cancelSwitcher(); }
    }

    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    visible: opened || closing
    focusable: opened
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "win11-acrylic"
    WlrLayershell.keyboardFocus: opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: opened ? null : emptyRegion
    Region { id: emptyRegion; width: 0; height: 0 }
    anchors { left: true; right: true; top: true; bottom: true }

    Timer { id: closeTimer; interval: Theme.motion.flyoutExit + 20; onTriggered: root.closing = false }

    // Outside click commits or dismisses
    MouseArea {
        anchors.fill: parent
        enabled: root.opened
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: root.cancelSwitcher()
    }

    readonly property int cols: Math.min(5, Math.max(1, windowList.length))
    readonly property int rows: Math.max(1, Math.ceil(windowList.length / cols))

    // Authentic Windows 11 Alt + Tab Floating Acrylic Container
    Rectangle {
        id: switcherCard
        anchors.centerIn: parent
        width: Math.min((root.screen ? root.screen.width : 1920) - 80, root.cols * 244 + (root.cols - 1) * 12 + 36)
        height: Math.min((root.screen ? root.screen.height : 1080) - 140, root.rows * 174 + (root.rows - 1) * 12 + 36)
        radius: 10
        color: Theme.color.surfaceContainer
        border.width: 1
        border.color: Theme.color.outline
        focus: root.opened
        opacity: root.opened ? 1.0 : 0.0
        scale: root.opened ? 1.0 : 0.96

        Behavior on opacity {
            NumberAnimation {
                duration: root.opened ? 140 : 95
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.opened ? Theme.motion.enterCurve : Theme.motion.exitCurve
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: root.opened ? 160 : 95
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.opened ? Theme.motion.enterCurve : Theme.motion.exitCurve
            }
        }

        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                root.cancelSwitcher();
                event.accepted = true;
            } else if (event.key === Qt.Key_Tab) {
                root.step((event.modifiers & Qt.ShiftModifier) ? -1 : 1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Backtab) {
                root.step(-1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Right) {
                root.step(1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Left) {
                root.step(-1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Down && root.windowList.length > root.cols) {
                root.selectedIndex = Math.min(root.windowList.length - 1, root.selectedIndex + root.cols);
                event.accepted = true;
            } else if (event.key === Qt.Key_Up && root.windowList.length > root.cols) {
                root.selectedIndex = Math.max(0, root.selectedIndex - root.cols);
                event.accepted = true;
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                root.commitSelection();
                event.accepted = true;
            }
        }

        Keys.onReleased: function(event) {
            if (event.key === Qt.Key_Alt || event.key === Qt.Key_AltGr) {
                root.commitSelection();
                event.accepted = true;
            }
        }

        MouseArea { anchors.fill: parent }

        Grid {
            anchors.centerIn: parent
            columns: root.cols
            columnSpacing: 12
            rowSpacing: 12

            Repeater {
                model: root.windowList
                delegate: Rectangle {
                    id: altTile
                    required property var modelData
                    required property int index
                    readonly property bool selected: root.selectedIndex === index
                    readonly property bool hovered: tileHover.hovered || closeM.containsMouse

                    width: 244
                    height: 174
                    radius: 6
                    color: selected ? "#1cffffff" : (hovered ? "#10ffffff" : "transparent")
                    border.width: selected ? 2 : (hovered ? 1 : 0)
                    border.color: selected ? "#ffffff" : "#44ffffff"
                    Behavior on color { ColorAnimation { duration: 80 } }

                    HoverHandler { id: tileHover }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 8
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 22
                            spacing: 7

                            IconImage {
                                source: root.iconForWin(altTile.modelData)
                                implicitSize: 16
                            }
                            Text {
                                Layout.fillWidth: true
                                text: altTile.modelData.title || altTile.modelData.lastIpcObject?.title || root.appNameForWin(altTile.modelData)
                                font.family: Theme.font.ui
                                font.pixelSize: 12
                                color: "#ffffff"
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                visible: altTile.hovered || altTile.selected
                                width: 22; height: 22; radius: 4
                                color: closeM.containsMouse ? Theme.color.errorFill : "transparent"
                                FluentIcon {
                                    anchors.centerIn: parent
                                    implicitWidth: 10; implicitHeight: 10
                                    name: "close"
                                    tint: closeM.containsMouse ? "#ffffff" : Theme.color.onSurfaceVariant
                                }
                                MouseArea {
                                    id: closeM
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.closeWin(altTile.modelData)
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 4
                            color: "#161616"
                            border.width: 1
                            border.color: "#1effffff"
                            clip: true

                            ScreencopyView {
                                anchors.fill: parent
                                captureSource: root.opened ? altTile.modelData.wayland : null
                                live: root.opened && root.windowList.length <= 6
                                paintCursor: false
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        anchors.topMargin: 28
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.selectedIndex = altTile.index
                        onClicked: {
                            root.selectedIndex = altTile.index;
                            root.commitSelection();
                        }
                    }
                }
            }
        }
    }
}
