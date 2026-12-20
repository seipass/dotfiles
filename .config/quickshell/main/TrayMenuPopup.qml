import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

// Windows 11 Acrylic System Tray Context Menu (MenuFlyout)
PanelWindow {
    id: root
    property var menuHandle: null
    property var menuPath: []
    property real targetY: 0
    property bool shown: false
    property bool closing: false
    readonly property bool hovered: hover.hovered

    function showMenu(handle, targetScreen, screenY) {
        if (!handle) return;
        closing = false;
        if (targetScreen && root.screen !== targetScreen) root.screen = targetScreen;
        menuPath = [handle];
        menuHandle = handle;
        shown = true;
        motion.open();
    }
    function closeMenu() {
        if (!shown && !motion.windowVisible) return;
        shown = false;
        closing = true;
        motion.close();
    }
    function openSubmenu(entry) {
        const path = menuPath.slice();
        path.push(entry);
        menuPath = path;
        menuHandle = entry;
    }
    function goBack() {
        const path = menuPath.slice();
        if (path.length < 2) return;
        path.pop();
        menuPath = path;
        menuHandle = path[path.length - 1];
    }

    visible: motion.windowVisible
    anchors { right: true; bottom: true }
    margins { right: 140; bottom: Theme.shape.taskbarHeight + 10 }
    implicitWidth: 264
    implicitHeight: Math.max(46, Math.min(menuLayout.implicitHeight + 12, (root.screen ? root.screen.height : 1080) - 100))
    color: "transparent"
    focusable: false
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "win11-acrylic"

    PanelWindow {
        screen: root.screen
        visible: root.shown
        anchors { left: true; right: true; top: true; bottom: true }
        margins.bottom: Theme.shape.taskbarHeight
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "win11-scrim"
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.closeMenu()
        }
    }

    Win11Motion {
        id: motion
        enterDuration: Theme.motion.menuEnter
        exitDuration: Theme.motion.menuExit
        onExited: {
            root.closing = false;
            if (!root.shown) {
                root.menuHandle = null;
                root.menuPath = [];
            }
        }
    }

    QsMenuOpener { id: opener; menu: root.menuHandle }

    Rectangle {
        id: menuCard
        readonly property real fullH: Math.max(46, Math.min(menuLayout.implicitHeight + 12, (root.screen ? root.screen.height : 1080) - 100))
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Math.max(14, fullH * (0.28 + 0.72 * motion.progress))
        clip: true
        radius: Theme.shape.flyoutRadius
        color: Theme.color.surfaceFlyout
        border.width: 1
        border.color: Theme.color.outline

        HoverHandler { id: hover }
        MouseArea { anchors.fill: parent }

        ColumnLayout {
            id: menuLayout
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 6 }
            spacing: 2
            transform: Translate { y: (1.0 - motion.progress) * 10 }

            // Back button when inside submenu
            Rectangle {
                visible: root.menuPath.length > 1
                Layout.fillWidth: true
                implicitHeight: 32
                radius: Theme.shape.controlRadius
                color: backMouse.containsMouse ? Theme.color.surfaceHover : "transparent"

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                    FluentIcon { implicitWidth: 14; implicitHeight: 14; name: "chevron-left"; tint: Theme.color.onSurface }
                    Text { text: "戻る"; font.family: Theme.font.ui; font.pixelSize: Theme.type.body; color: Theme.color.onSurface }
                }
                MouseArea {
                    id: backMouse
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: root.goBack()
                }
            }

            Rectangle {
                visible: root.menuPath.length > 1
                Layout.fillWidth: true
                height: 1
                color: Theme.color.divider
            }

            Repeater {
                model: opener.children
                delegate: Item {
                    id: rowWrap
                    required property var modelData
                    readonly property bool isSep: !!modelData.isSeparator
                    Layout.fillWidth: true
                    implicitHeight: isSep ? 9 : 34

                    Rectangle {
                        visible: rowWrap.isSep
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                        height: 1
                        color: Theme.color.divider
                    }

                    Rectangle {
                        visible: !rowWrap.isSep
                        anchors.fill: parent
                        radius: Theme.shape.controlRadius
                        color: itemMouse.containsMouse && rowWrap.modelData.enabled ? Theme.color.surfaceHover : "transparent"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10

                            IconImage {
                                visible: !!(rowWrap.modelData.icon && rowWrap.modelData.icon !== "")
                                source: visible ? rowWrap.modelData.icon : ""
                                implicitSize: 15
                            }
                            Text {
                                Layout.fillWidth: true
                                text: rowWrap.modelData.text || ""
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.type.body
                                color: rowWrap.modelData.enabled ? Theme.color.onSurface : Theme.color.onSurfaceMuted
                                elide: Text.ElideRight
                            }
                            FluentIcon {
                                visible: !!rowWrap.modelData.hasChildren
                                implicitWidth: 12; implicitHeight: 12
                                name: "chevron-right"
                                tint: Theme.color.onSurfaceVariant
                            }
                        }

                        MouseArea {
                            id: itemMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: rowWrap.modelData.enabled
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (rowWrap.modelData.hasChildren) root.openSubmenu(rowWrap.modelData);
                                else {
                                    rowWrap.modelData.triggered();
                                    root.closeMenu();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
