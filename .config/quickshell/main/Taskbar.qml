import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import QtQuick
import QtQuick.Controls
import "Theme.js" as Theme

Item {
    id: root
    property var screen: null
    property var monitor: null
    property var controller: null
    property bool currentMonitorOnly: false
    property real centerY: height / 2

    readonly property int slotHeight: 40
    readonly property int slotSpacing: 4
    readonly property int slotStep: slotHeight + slotSpacing

    readonly property var entryList: root.controller
        ? root.controller.entriesForMonitor(root.monitor, root.currentMonitorOnly)
        : []
    readonly property var entryIds: entryList.map(e => e.id)
    readonly property int activeIndex: {
        for (let i = 0; i < entryList.length; ++i) {
            const ws = entryList[i] && entryList[i].windows;
            if (ws && ws.some(w => w.activated)) return i;
        }
        return -1;
    }
    readonly property int activeWinCount: activeIndex >= 0 && entryList[activeIndex]?.windows
        ? entryList[activeIndex].windows.length : 0

    property int draggingIndex: -1
    property int dropIndex: -1
    property real dragDeltaY: 0
    property int autoScrollDir: 0
    property string hoveredId: ""
    property int hoveredIndex: -1
    property real hoveredY: 0

    readonly property color activeContainerColor: Qt.color(LivePalette.color.surface).hslLightness < 0.5
        ? Qt.tint(LivePalette.color.primaryContainer, Qt.alpha(LivePalette.color.primary, 0.58))
        : LivePalette.color.primaryContainer

    function itemCenterInScreen(item) {
        return item.mapToItem(null, 0, item.height / 2).y;
    }

    function clearDragState() {
        draggingIndex = -1;
        dropIndex = -1;
        dragDeltaY = 0;
        autoScrollDir = 0;
    }

    TaskbarOverlay {
        id: overlay
        screen: root.screen
        controller: root.controller
        monitor: root.monitor
        currentMonitorOnly: root.currentMonitorOnly
    }

    Timer {
        id: tooltipDelay
        interval: overlay.shown ? 0 : 165
        onTriggered: {
            if (root.draggingIndex < 0 && root.hoveredId && !overlay.menuOpen) {
                overlay.showTooltip(root.hoveredId, root.hoveredY);
            }
        }
    }

    // Grace period so moving straight from one icon to another swaps the
    // tooltip in place instead of hiding and re-showing it (which flashed).
    Timer {
        id: tooltipHideDelay
        interval: 100
        onTriggered: {
            if (!root.hoveredId && root.draggingIndex < 0 && !overlay.menuOpen) {
                overlay.hideTooltip();
            }
        }
    }

    Timer {
        id: autoScrollTimer
        interval: 16
        repeat: true
        running: root.draggingIndex >= 0 && root.autoScrollDir !== 0
        onTriggered: {
            const maxY = Math.max(0, viewport.contentHeight - viewport.height);
            const prevY = viewport.contentY;
            const nextY = Math.max(0, Math.min(maxY, prevY + root.autoScrollDir * 5));
            const applied = nextY - prevY;
            if (Math.abs(applied) > 0.01) {
                viewport.contentY = nextY;
                root.dragDeltaY += applied;
                const rawTarget = root.draggingIndex + Math.round(root.dragDeltaY / root.slotStep);
                root.dropIndex = Math.max(0, Math.min(root.entryIds.length - 1, rawTarget));
            }
        }
    }

    Flickable {
        id: viewport
        width: parent.width
        height: Math.min(parent.height, items.implicitHeight)
        y: Math.max(0, Math.min(parent.height - height, root.centerY - height / 2))
        contentHeight: items.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        interactive: root.draggingIndex < 0
        clip: true

        Behavior on height {
            NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutCubic }
        }
        Behavior on y {
            NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutCubic }
        }

        // Track 2-spring stretch backdrop cleanly inside contentItem (scrolls with icons!)
        Item {
            id: stretchLayer
            parent: viewport.contentItem
            width: viewport.width
            height: items.implicitHeight
            z: 0

            property bool hasHadActive: false
            property real targetTop: root.activeIndex >= 0 ? root.activeIndex * root.slotStep : 0
            property real headY: 0
            property real tailY: 0
            property bool animateSprings: false

            function syncActive(idx) {
                if (idx < 0) return;
                const dest = idx * root.slotStep;
                if (!hasHadActive) {
                    animateSprings = false;
                    headY = dest;
                    tailY = dest;
                    hasHadActive = true;
                    Qt.callLater(() => { animateSprings = true; });
                } else {
                    animateSprings = true;
                    headY = dest;
                    tailY = dest;
                }
            }

            Connections {
                target: root
                function onActiveIndexChanged() {
                    if (root.activeIndex < 0) {
                        stretchLayer.hasHadActive = false;
                    } else {
                        stretchLayer.syncActive(root.activeIndex);
                    }
                }
            }
            Component.onCompleted: if (root.activeIndex >= 0) syncActive(root.activeIndex)

            Behavior on headY {
                enabled: stretchLayer.animateSprings
                SpringAnimation {
                    spring: Theme.motion.springLead
                    damping: Theme.motion.dampingLead
                    epsilon: 0.25
                }
            }
            Behavior on tailY {
                enabled: stretchLayer.animateSprings
                SpringAnimation {
                    spring: Theme.motion.springTrail
                    damping: Theme.motion.dampingTrail
                    epsilon: 0.25
                }
            }

            readonly property real stretchSpan: Math.abs(headY - tailY)
            readonly property real stretchTop: Math.min(headY, tailY)
            readonly property bool showStretch: root.activeIndex >= 0 && root.draggingIndex < 0

            // Subtle ghost drop slot during drag-to-reorder
            Rectangle {
                id: dropGhost
                visible: opacity > 0.01
                opacity: root.draggingIndex >= 0 && root.dropIndex >= 0 ? 1.0 : 0.0
                anchors.horizontalCenter: parent.horizontalCenter
                width: 40
                height: 40
                y: Math.max(0, root.dropIndex) * root.slotStep
                radius: 14
                color: Qt.alpha(LivePalette.color.primary, 0.16)
                scale: root.draggingIndex >= 0 ? 0.94 : 0.78
                Behavior on y {
                    SpringAnimation { spring: 6.2; damping: 0.56; epsilon: 0.25 }
                }
                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
            }

            // M3 Expressive 2-spring liquid stretching active icon backdrop (borderless tonal fill)
            Rectangle {
                id: activeBackdrop
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(32, 40 - Math.min(6, stretchLayer.stretchSpan * 0.08))
                height: 40 + stretchLayer.stretchSpan
                y: stretchLayer.stretchTop
                radius: stretchLayer.stretchSpan > 8 ? Math.min(18, 13 + stretchLayer.stretchSpan * 0.06) : 13
                color: root.activeContainerColor
                opacity: stretchLayer.showStretch ? 1.0 : 0.0
                scale: stretchLayer.showStretch ? 1.0 : 0.72
                visible: opacity > 0.01

                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
            }

            // M3 Expressive 2-spring stretching left-edge primary indicator pill
            Rectangle {
                id: activeEdgeBar
                property real restHeight: root.activeWinCount > 1 ? 14 : 18
                readonly property real restOffset: root.activeWinCount > 1
                    ? ((root.slotHeight - 20) / 2)
                    : ((root.slotHeight - 18) / 2)
                x: 2
                width: 4
                height: restHeight + stretchLayer.stretchSpan
                y: stretchLayer.stretchTop + restOffset
                radius: 2
                color: LivePalette.color.primary
                opacity: stretchLayer.showStretch ? 1.0 : 0.0
                scale: stretchLayer.showStretch ? 1.0 : 0.3
                visible: opacity > 0.01

                Behavior on restHeight { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
            }
        }

        Column {
            id: items
            width: viewport.width
            spacing: root.slotSpacing
            z: 2

            move: Transition {
                NumberAnimation { properties: "y"; duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
            }

            Repeater {
                model: ScriptModel { values: root.entryIds }

                delegate: Item {
                    id: entry
                    required property string modelData
                    required property int index

                    readonly property var appItem: root.controller
                        ? root.controller.findEntry(modelData, root.monitor, root.currentMonitorOnly)
                        : null
                    readonly property var windows: appItem ? appItem.windows : []
                    readonly property int winCount: windows.length
                    readonly property bool active: windows.some(w => w.activated)
                    readonly property bool onCurrentMonitor: !!(root.monitor && windows.some(w => w.monitor?.name === root.monitor.name))
                    readonly property bool isDragging: root.draggingIndex === index
                    readonly property bool isHovered: mouse.containsMouse && root.draggingIndex < 0
                    readonly property int hoverDist: (root.hoveredIndex >= 0 && root.draggingIndex < 0)
                        ? (index - root.hoveredIndex) : 99
                    readonly property bool isNeighbor: Math.abs(hoverDist) === 1
                    readonly property real magneticShiftY: isNeighbor ? (hoverDist > 0 ? 1.5 : -1.5) : 0
                    readonly property real siblingShift: {
                        if (root.draggingIndex < 0 || root.dropIndex < 0 || isDragging) return 0;
                        if (root.draggingIndex < root.dropIndex && index > root.draggingIndex && index <= root.dropIndex)
                            return -root.slotStep;
                        if (root.draggingIndex > root.dropIndex && index >= root.dropIndex && index < root.draggingIndex)
                            return root.slotStep;
                        return 0;
                    }

                    property int prevWinCount: -1
                    onWinCountChanged: {
                        if (prevWinCount >= 0 && winCount > prevWinCount) {
                            winOpenPulse.restart();
                        }
                        prevWinCount = winCount;
                    }
                    property real enterX: -10
                    opacity: 0
                    scale: 0.58

                    ParallelAnimation {
                        id: enterAnim
                        NumberAnimation { target: entry; property: "opacity"; from: 0; to: 1; duration: Theme.motion.fast + 40; easing.type: Easing.OutCubic }
                        NumberAnimation { target: entry; property: "scale"; from: 0.58; to: 1.0; duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard }
                        NumberAnimation { target: entry; property: "enterX"; from: -10; to: 0; duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
                    }

                    Component.onCompleted: {
                        prevWinCount = winCount;
                        enterAnim.start();
                    }

                    onActiveChanged: {
                        if (active && !isDragging) focusPopAnim.restart();
                    }

                    width: items.width
                    height: root.slotHeight
                    z: isDragging ? 20 : (isHovered ? 5 : 1)

                    transform: [
                        Translate { x: entry.enterX },
                        Translate {
                            x: entry.isDragging ? 3 : 0
                            y: entry.isDragging ? root.dragDeltaY : (entry.siblingShift + entry.magneticShiftY)
                            Behavior on x {
                                NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast }
                            }
                            Behavior on y {
                                enabled: !entry.isDragging
                                SpringAnimation { spring: 5.8; damping: 0.56; epsilon: 0.2 }
                            }
                        }
                    ]

                    // M3 Left-edge running & multi-window indicators (active main bar handled by 2-spring activeEdgeBar!)
                    Column {
                        id: indicatorStack
                        anchors.verticalCenter: parent.verticalCenter
                        x: 2
                        spacing: 2
                        visible: entry.winCount > 0 && (!entry.active || entry.winCount > 1 || entry.isDragging)
                        opacity: (entry.isDragging ? 0.55 : 1.0)
                        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }

                        Repeater {
                            model: entry.winCount === 0 ? 0
                                : (entry.active ? (entry.isDragging ? Math.min(2, entry.winCount) : 2) : Math.min(3, entry.winCount))
                            delegate: Rectangle {
                                id: indDot
                                required property int index
                                readonly property bool isMain: index === 0
                                readonly property bool hiddenForStretch: entry.active && isMain && !entry.isDragging
                                width: entry.active && isMain ? 4 : (entry.isHovered ? 4 : 3.5)
                                height: entry.active
                                    ? (isMain ? (entry.winCount > 1 ? 14 : 18) : 4)
                                    : (entry.isHovered ? (entry.winCount > 1 ? 6 : 11) : (entry.winCount > 1 ? 5 : 8))
                                radius: width / 2
                                opacity: hiddenForStretch ? 0 : 1
                                color: entry.active
                                    ? (isMain ? LivePalette.color.primary : Qt.alpha(LivePalette.color.primary, 0.78))
                                    : (entry.onCurrentMonitor
                                        ? LivePalette.color.primary
                                        : Qt.alpha(LivePalette.color.primary, 0.65))

                                Component.onCompleted: {
                                    scale = 0.2;
                                    dotPopIn.start();
                                }
                                NumberAnimation {
                                    id: dotPopIn
                                    target: indDot
                                    property: "scale"
                                    to: 1.0
                                    duration: Theme.motion.spatialFast
                                    easing.type: Easing.OutBack
                                    easing.overshoot: Theme.motion.overshootStandard
                                }
                                Behavior on width { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                Behavior on height { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                            }
                        }
                    }

                    // M3 Expressive Morphing Icon Container (active backdrop driven by 2-spring stretchLayer unless dragging)
                    Rectangle {
                        id: bgPill
                        anchors.centerIn: parent
                        width: 40
                        height: 40
                        radius: mouse.pressed ? 10
                            : (entry.isDragging ? 12
                                : (entry.active ? 13
                                    : (entry.isHovered ? 15 : 20)))
                        color: (entry.active && entry.isDragging)
                            ? root.activeContainerColor
                            : ((entry.isHovered && !entry.active) || entry.isDragging
                                ? LivePalette.color.surfaceContainerHigh
                                : "transparent")
                        scale: entry.isDragging ? 1.11
                            : (mouse.pressed ? 0.85
                                : (entry.isHovered ? 1.07
                                    : (entry.isNeighbor ? 1.028 : 1.0)))

                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                        Behavior on color { ColorAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                        // M3 State Layer (pressed / hover feedback on top of stretch backdrop too)
                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: entry.active ? LivePalette.color.onSurface : LivePalette.color.onSurface
                            opacity: mouse.pressed ? 0.16 : (entry.isHovered ? 0.09 : 0)
                            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                        }

                        // Subtle ripple burst on launch / click
                        Rectangle {
                            id: clickBurst
                            anchors.centerIn: parent
                            width: 40; height: 40
                            radius: bgPill.radius
                            color: LivePalette.color.primary
                            opacity: 0
                            scale: 0.45
                        }
                        ParallelAnimation {
                            id: burstAnim
                            NumberAnimation { target: clickBurst; property: "scale"; from: 0.55; to: 1.18; duration: 280; easing.type: Easing.OutCubic }
                            SequentialAnimation {
                                NumberAnimation { target: clickBurst; property: "opacity"; from: 0.0; to: 0.24; duration: 60; easing.type: Easing.OutCubic }
                                NumberAnimation { target: clickBurst; property: "opacity"; from: 0.24; to: 0.0; duration: 220; easing.type: Easing.OutCubic }
                            }
                        }

                        IconImage {
                            id: iconImg
                            property real impulseScale: 1.0
                            property real hopX: 0
                            property real hopTilt: 0
                            anchors.centerIn: parent
                            implicitSize: 24
                            source: entry.appItem
                                ? Quickshell.iconPath(entry.appItem.desktop ? entry.appItem.desktop.icon : entry.appItem.appId, "application-x-executable")
                                : ""
                            scale: (mouse.pressed ? 0.90 : (entry.isHovered ? 1.09 : (entry.isDragging ? 1.06 : 1.0))) * impulseScale
                            rotation: (entry.isDragging ? -4 : 0) + hopTilt
                            transform: Translate {
                                x: (entry.isHovered && !mouse.pressed ? 1.5 : 0) + iconImg.hopX
                                Behavior on x { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                            }
                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                            Behavior on rotation { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                        }
                    }

                    // Snappy launch hop (unlaunched app or middle-click new window)
                    SequentialAnimation {
                        id: launchHopAnim
                        ParallelAnimation {
                            NumberAnimation { target: iconImg; property: "impulseScale"; to: 0.84; duration: 75; easing.type: Easing.OutCubic }
                            NumberAnimation { target: iconImg; property: "hopX"; to: -2.0; duration: 75; easing.type: Easing.OutCubic }
                        }
                        ParallelAnimation {
                            NumberAnimation { target: iconImg; property: "impulseScale"; to: 1.20; duration: 150; easing.type: Easing.OutBack; easing.overshoot: 1.5 }
                            NumberAnimation { target: iconImg; property: "hopX"; to: 4.5; duration: 140; easing.type: Easing.OutCubic }
                            NumberAnimation { target: iconImg; property: "hopTilt"; to: 6; duration: 140; easing.type: Easing.OutCubic }
                        }
                        ParallelAnimation {
                            NumberAnimation { target: iconImg; property: "impulseScale"; to: 1.0; duration: 240; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
                            NumberAnimation { target: iconImg; property: "hopX"; to: 0; duration: 240; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
                            NumberAnimation { target: iconImg; property: "hopTilt"; to: 0; duration: 220; easing.type: Easing.OutBack; easing.overshoot: 0.9 }
                        }
                    }

                    // Micro-pop when app becomes focused
                    SequentialAnimation {
                        id: focusPopAnim
                        NumberAnimation { target: iconImg; property: "impulseScale"; to: 1.13; duration: 105; easing.type: Easing.OutCubic }
                        NumberAnimation { target: iconImg; property: "impulseScale"; to: 1.0; duration: 210; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast }
                    }

                    // Pulse when a new window spawns for this app
                    SequentialAnimation {
                        id: winOpenPulse
                        ParallelAnimation {
                            NumberAnimation { target: iconImg; property: "impulseScale"; to: 1.16; duration: 120; easing.type: Easing.OutCubic }
                            NumberAnimation { target: iconImg; property: "hopX"; to: 2.5; duration: 120; easing.type: Easing.OutCubic }
                        }
                        ParallelAnimation {
                            NumberAnimation { target: iconImg; property: "impulseScale"; to: 1.0; duration: 230; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard }
                            NumberAnimation { target: iconImg; property: "hopX"; to: 0; duration: 230; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
                        }
                    }

                    MouseArea {
                        id: mouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        preventStealing: true
                        cursorShape: entry.isDragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

                        property real pressItemY: 0
                        property bool dragged: false

                        onEntered: {
                            if (root.draggingIndex >= 0) return;
                            root.hoveredIndex = entry.index;
                            if (overlay.menuOpen) return;
                            root.hoveredId = entry.modelData;
                            root.hoveredY = root.itemCenterInScreen(entry);
                            tooltipHideDelay.stop();
                            tooltipDelay.restart();
                        }
                        onExited: {
                            if (root.hoveredIndex === entry.index) root.hoveredIndex = -1;
                            if (root.hoveredId === entry.modelData) {
                                root.hoveredId = "";
                                tooltipDelay.stop();
                                tooltipHideDelay.restart();
                            }
                        }
                        onPressed: function(event) {
                            if (event.button === Qt.LeftButton) {
                                pressItemY = mapToItem(items, event.x, event.y).y;
                                dragged = false;
                            }
                        }
                        onPositionChanged: function(event) {
                            if (pressed && (pressedButtons & Qt.LeftButton)) {
                                const curItemY = mapToItem(items, event.x, event.y).y;
                                const distance = curItemY - pressItemY;
                                if (!dragged && Math.abs(distance) > 8) {
                                    dragged = true;
                                    root.hoveredIndex = -1;
                                    tooltipDelay.stop();
                                    tooltipHideDelay.stop();
                                    overlay.hideTooltip();
                                    root.draggingIndex = entry.index;
                                    root.dropIndex = entry.index;
                                }
                                if (dragged) {
                                    root.dragDeltaY = distance;
                                    const rawTarget = root.draggingIndex + Math.round(distance / root.slotStep);
                                    root.dropIndex = Math.max(0, Math.min(root.entryIds.length - 1, rawTarget));

                                    const viewY = mapToItem(viewport, event.x, event.y).y;
                                    if (viewport.contentHeight > viewport.height) {
                                        root.autoScrollDir = viewY < 24 ? -1 : (viewY > viewport.height - 24 ? 1 : 0);
                                    } else {
                                        root.autoScrollDir = 0;
                                    }
                                }
                            }
                        }
                        onReleased: function(event) {
                            if (event.button === Qt.LeftButton && dragged) {
                                const fromIdx = root.draggingIndex;
                                const toIdx = root.dropIndex;
                                const visibleIds = root.entryIds.slice();
                                root.clearDragState();
                                dragged = false;
                                if (fromIdx >= 0 && toIdx >= 0 && fromIdx !== toIdx && root.controller) {
                                    root.controller.move(fromIdx, toIdx, visibleIds);
                                }
                            }
                        }
                        onCanceled: {
                            root.clearDragState();
                            dragged = false;
                        }
                        onClicked: function(event) {
                            if (!entry.appItem || !root.controller) return;
                            if (event.button === Qt.RightButton) {
                                tooltipDelay.stop();
                                tooltipHideDelay.stop();
                                overlay.openMenu(entry.modelData, root.itemCenterInScreen(entry));
                            } else if (event.button === Qt.MiddleButton) {
                                burstAnim.restart();
                                launchHopAnim.restart();
                                root.controller.launchNew(entry.appItem);
                            } else if (!dragged) {
                                burstAnim.restart();
                                if (entry.winCount === 0) launchHopAnim.restart();
                                else focusPopAnim.restart();
                                root.controller.activate(entry.appItem, root.monitor);
                            }
                        }
                    }
                }
            }
        }
    }

    // Overflow scroll edge fades (only when scrollable)
    Rectangle {
        anchors { left: viewport.left; right: viewport.right; top: viewport.top }
        height: 14
        visible: viewport.contentHeight > viewport.height && !viewport.atYBeginning
        opacity: visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
        gradient: Gradient {
            GradientStop { position: 0.0; color: LivePalette.color.surface }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }
    Rectangle {
        anchors { left: viewport.left; right: viewport.right; bottom: viewport.bottom }
        height: 14
        visible: viewport.contentHeight > viewport.height && !viewport.atYEnd
        opacity: visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: LivePalette.color.surface }
        }
    }
    Rectangle {
        readonly property bool overflow: viewport.contentHeight > viewport.height + 1
        visible: overflow
        anchors.right: viewport.right
        anchors.rightMargin: 2
        width: 2
        radius: 1
        y: viewport.y + (viewport.height - height) * (viewport.contentY / Math.max(1, viewport.contentHeight - viewport.height))
        height: Math.max(16, viewport.height * (viewport.height / Math.max(1, viewport.contentHeight)))
        color: Qt.alpha(LivePalette.color.onSurfaceVariant, 0.45)
    }
}
