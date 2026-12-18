import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtCore
import Quickshell
import "Theme.js" as Theme

Item {
    id: root
    property var shellState

    // Sub-section inside Daily Tools: 0 = Notes (Obsidian Vault), 1 = Tasks (Pro To-Do), 2 = Timer (Pomodoro & Stopwatch)
    property int activeTab: 0
    property int prevTab: 0

    // To-Do state (persisted in daily-tools.ini, backward-compatible with {id, text, done})
    property var todos: []
    property string newPriority: "normal" // "low" | "normal" | "high"
    property string taskFilter: "all" // "all" | "active" | "done" | "high"
    property string taskTagFilter: ""
    property string editingTodoId: ""
    property string expandedTodoId: ""
    property var lastDeletedTodo: null
    property int lastDeletedIndex: -1

    // Timer UI state
    property bool customTimerOpen: false
    property bool lapsCopied: false

    readonly property bool timerRunning: !!(shellState && shellState.focusTimerRunning)
    readonly property bool timerActive: !!(shellState && shellState.focusTimerActive)
    readonly property int timerSeconds: shellState ? (shellState.focusTimerSeconds || 0) : 0
    readonly property real timerProgress: shellState ? (shellState.focusTimerProgress || 0) : 0
    readonly property string timerLabel: shellState ? (shellState.focusTimerLabel || "Focus") : "Focus"
    readonly property string timerMode: shellState ? (shellState.focusTimerMode || "focus") : "focus"
    readonly property string timerTask: shellState ? (shellState.focusTimerTask || "") : ""
    readonly property int pomoRound: shellState ? (shellState.pomodoroRound || 0) : 0
    readonly property int pomoToday: shellState ? (shellState.pomodoroCompletedToday || 0) : 0
    readonly property bool pomoAuto: !!(shellState && shellState.pomodoroAutoCycle)
    readonly property bool timerSound: shellState ? !!shellState.timerSoundEnabled : true

    readonly property bool swRunning: !!(shellState && shellState.stopwatchRunning)
    readonly property double swMs: shellState ? (shellState.stopwatchMs || 0) : 0
    readonly property var swLaps: shellState ? (shellState.stopwatchLaps || []) : []
    readonly property double bestLapMs: {
        if (swLaps.length < 2) return -1;
        let m = swLaps[0].splitMs;
        for (let i = 1; i < swLaps.length; ++i) if (swLaps[i].splitMs < m) m = swLaps[i].splitMs;
        return m;
    }
    readonly property double worstLapMs: {
        if (swLaps.length < 2) return -1;
        let m = swLaps[0].splitMs;
        for (let i = 1; i < swLaps.length; ++i) if (swLaps[i].splitMs > m) m = swLaps[i].splitMs;
        return m;
    }

    readonly property int doneTodoCount: todos.filter(t => t && t.done).length
    readonly property int activeTodoCount: todos.length - doneTodoCount
    readonly property real todoProgress: todos.length > 0 ? doneTodoCount / todos.length : 0
    readonly property var taskTags: {
        const map = {};
        for (const t of todos) {
            for (const tag of extractTags(t.text || "")) {
                map[tag] = (map[tag] || 0) + 1;
            }
        }
        return Object.keys(map).sort().map(k => ({ tag: k, count: map[k] }));
    }
    readonly property var filteredTodos: {
        return todos.filter(t => {
            if (!t) return false;
            if (taskFilter === "active" && t.done) return false;
            if (taskFilter === "done" && !t.done) return false;
            if (taskFilter === "high" && t.priority !== "high") return false;
            if (taskTagFilter && !extractTags(t.text || "").includes(taskTagFilter)) return false;
            return true;
        });
    }

    function switchTab(idx) {
        if (idx === activeTab) return;
        prevTab = activeTab;
        activeTab = idx;
        tabSlideAnim.restart();
    }

    function extractTags(text) {
        const res = [];
        const re = /(?:^|\s)#([^\s#.,;:!?()\[\]{}]+)/g;
        let m;
        while ((m = re.exec(String(text || ""))) !== null) {
            if (!/^\d+$/.test(m[1]) && !res.includes(m[1])) res.push(m[1]);
        }
        return res;
    }

    function stripTags(text) {
        return String(text || "").replace(/(?:^|\s)#([^\s#.,;:!?()\[\]{}]+)/g, (full, tag) => /^\d+$/.test(tag) ? full : "").replace(/\s+/g, " ").trim();
    }

    function clockText(seconds) {
        if (shellState && shellState.formatTimerClock) return shellState.formatTimerClock(seconds);
        const s = Math.max(0, Math.floor(Number(seconds) || 0));
        return String(Math.floor(s / 60)).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0");
    }

    function swFormatted(ms) {
        if (shellState && shellState.formatStopwatchMs) return shellState.formatStopwatchMs(ms);
        const total = Math.max(0, Math.floor(Number(ms) || 0));
        const cs = Math.floor((total % 1000) / 10);
        const s = Math.floor(total / 1000) % 60;
        const m = Math.floor(total / 60000);
        return String(m).padStart(2, "0") + ":" + String(s).padStart(2, "0") + "." + String(cs).padStart(2, "0");
    }

    function parseCustomDuration(raw) {
        const s = String(raw || "").trim();
        if (!s) return 0;
        const mmss = s.match(/^(\d{1,3}):(\d{1,2})$/);
        if (mmss) return parseInt(mmss[1], 10) * 60 + parseInt(mmss[2], 10);
        const num = parseFloat(s);
        return isFinite(num) && num > 0 ? Math.round(num * 60) : 0;
    }

    function priorityColor(prio) {
        if (prio === "high") return LivePalette.color.error;
        if (prio === "low") return LivePalette.color.outlineVariant;
        return LivePalette.color.primary;
    }

    function nextPriority(prio) {
        if (prio === "normal") return "high";
        if (prio === "high") return "low";
        return "normal";
    }

    function loadTodos() {
        try {
            const parsed = JSON.parse(saved.todosJson || "[]");
            if (Array.isArray(parsed)) {
                todos = parsed.filter(t => t && typeof t.text === "string" && t.text.trim().length > 0)
                    .map((t, i) => ({
                        id: t.id || ("t_" + i + "_" + Date.now()),
                        text: t.text,
                        done: !!t.done,
                        priority: (t.priority === "high" || t.priority === "low") ? t.priority : "normal",
                        subs: Array.isArray(t.subs) ? t.subs.filter(x => x && typeof x.text === "string").map((x, j) => ({
                            id: x.id || ("s_" + j + "_" + Date.now()),
                            text: x.text,
                            done: !!x.done
                        })) : []
                    }));
            }
        } catch (_) {
            todos = [];
        }
    }

    function saveTodos(next) {
        todos = next;
        const json = JSON.stringify(next);
        saved.todosJson = json;
        saved.setValue("todosJson", json);
        saved.sync();
    }

    function addTodo(text) {
        const trimmed = String(text || "").trim();
        if (!trimmed) return;
        const item = {
            id: "t_" + Date.now() + "_" + Math.floor(Math.random() * 10000),
            text: trimmed,
            done: false,
            priority: newPriority,
            subs: []
        };
        saveTodos([item, ...todos].slice(0, 80));
    }

    Connections {
        target: root.shellState
        function onExternalTodoAdded(item) {
            if (!item || !item.id || typeof item.text !== "string") return;
            if (root.todos.some(t => t && t.id === item.id)) return;
            const next = [item, ...root.todos].slice(0, 80);
            if (root.shellState && root.shellState.claimTodoSave(item.id)) {
                root.saveTodos(next);
            } else {
                root.todos = next;
            }
        }
    }

    function toggleTodo(id) {
        saveTodos(todos.map(t => t.id === id ? Object.assign({}, t, { done: !t.done }) : t));
    }

    function cycleTodoPriority(id) {
        saveTodos(todos.map(t => t.id === id ? Object.assign({}, t, { priority: nextPriority(t.priority) }) : t));
    }

    function updateTodoText(id, newText) {
        const trimmed = String(newText || "").trim();
        editingTodoId = "";
        if (!trimmed) return;
        saveTodos(todos.map(t => t.id === id ? Object.assign({}, t, { text: trimmed }) : t));
    }

    function moveTodo(id, delta) {
        const idx = todos.findIndex(t => t.id === id);
        if (idx < 0) return;
        const dst = idx + delta;
        if (dst < 0 || dst >= todos.length) return;
        const copy = todos.slice();
        const item = copy.splice(idx, 1)[0];
        copy.splice(dst, 0, item);
        saveTodos(copy);
    }

    function addSubtask(todoId, text) {
        const trimmed = String(text || "").trim();
        if (!trimmed) return;
        saveTodos(todos.map(t => {
            if (t.id !== todoId) return t;
            const sub = { id: "s_" + Date.now() + "_" + Math.floor(Math.random() * 1000), text: trimmed, done: false };
            return Object.assign({}, t, { subs: [...(t.subs || []), sub] });
        }));
    }

    function toggleSubtask(todoId, subId) {
        saveTodos(todos.map(t => {
            if (t.id !== todoId) return t;
            const subs = (t.subs || []).map(s => s.id === subId ? Object.assign({}, s, { done: !s.done }) : s);
            return Object.assign({}, t, { subs: subs });
        }));
    }

    function removeSubtask(todoId, subId) {
        saveTodos(todos.map(t => {
            if (t.id !== todoId) return t;
            return Object.assign({}, t, { subs: (t.subs || []).filter(s => s.id !== subId) });
        }));
    }

    function removeTodo(id) {
        const idx = todos.findIndex(t => t.id === id);
        if (idx < 0) return;
        lastDeletedTodo = todos[idx];
        lastDeletedIndex = idx;
        undoTimer.restart();
        saveTodos(todos.filter(t => t.id !== id));
    }

    function undoDeleteTodo() {
        if (!lastDeletedTodo) return;
        const copy = todos.slice();
        const pos = Math.max(0, Math.min(copy.length, lastDeletedIndex));
        copy.splice(pos, 0, lastDeletedTodo);
        lastDeletedTodo = null;
        lastDeletedIndex = -1;
        undoTimer.stop();
        saveTodos(copy);
    }

    function clearDoneTodos() {
        saveTodos(todos.filter(t => !t.done));
    }

    function focusOnTodo(todo) {
        if (!todo || !shellState) return;
        const title = stripTags(todo.text) || todo.text;
        shellState.startFocusTimer(25, "Focus", "focus", title);
        switchTab(2);
    }

    Settings {
        id: saved
        location: "file://" + Quickshell.env("HOME") + "/.config/quickshell/main/daily-tools.ini"
        category: "DailyTools"
        property string notes: ""
        property string todosJson: "[]"
    }

    Component.onCompleted: loadTodos()

    Timer {
        id: undoTimer
        interval: 3800
        onTriggered: { root.lastDeletedTodo = null; root.lastDeletedIndex = -1; }
    }

    Timer {
        id: lapsCopyReset
        interval: 1200
        onTriggered: root.lapsCopied = false
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // ================= 2-Spring M3 Expressive Sub-View Switcher =================
        Rectangle {
            id: segTrack
            Layout.fillWidth: true
            implicitHeight: 38
            radius: 19
            color: LivePalette.color.surfaceContainer

            readonly property real slotW: Math.max(1, (width - 8) / 3)
            property real headX: 4 + root.activeTab * slotW
            property real tailX: 4 + root.activeTab * slotW

            onSlotWChanged: {
                headX = 4 + root.activeTab * slotW;
                tailX = 4 + root.activeTab * slotW;
            }
            Connections {
                target: root
                function onActiveTabChanged() {
                    segTrack.headX = 4 + root.activeTab * segTrack.slotW;
                    segTrack.tailX = 4 + root.activeTab * segTrack.slotW;
                }
            }

            Behavior on headX { SpringAnimation { spring: Theme.motion.springLead; damping: Theme.motion.dampingLead; epsilon: 0.2 } }
            Behavior on tailX { SpringAnimation { spring: Theme.motion.springTrail; damping: Theme.motion.dampingTrail; epsilon: 0.2 } }

            // Liquid 2-spring stretching pill thumb
            Rectangle {
                x: Math.min(segTrack.headX, segTrack.tailX)
                y: 4
                width: Math.max(24, segTrack.slotW + Math.abs(segTrack.headX - segTrack.tailX))
                height: segTrack.height - 8
                radius: height / 2
                color: LivePalette.color.primary
            }

            Row {
                anchors.fill: parent
                anchors.margins: 4
                Repeater {
                    model: [
                        { label: "Notes", icon: "accessories-text-editor-symbolic", dot: false },
                        { label: root.activeTodoCount > 0 ? ("Tasks " + root.activeTodoCount) : "Tasks", icon: "view-list-symbolic", dot: false },
                        { label: "Timer", icon: "alarm-symbolic", dot: root.timerActive || root.swRunning }
                    ]
                    delegate: Item {
                        id: segBtn
                        required property var modelData
                        required property int index
                        readonly property bool sel: root.activeTab === index
                        width: segTrack.slotW
                        height: segTrack.height - 8

                        Row {
                            anchors.centerIn: parent
                            spacing: 5
                            scale: segMouse.pressed ? 0.90 : (segMouse.containsMouse && !segBtn.sel ? 1.04 : 1.0)
                            Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                            SymbolIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: 13; implicitHeight: 13
                                iconName: segBtn.modelData.icon
                                tint: segBtn.sel ? LivePalette.color.onPrimary : LivePalette.color.onSurfaceVariant
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: segBtn.modelData.label
                                font.pixelSize: 12
                                font.weight: segBtn.sel ? Font.DemiBold : Font.Medium
                                color: segBtn.sel ? LivePalette.color.onPrimary : LivePalette.color.onSurfaceVariant
                            }
                            Rectangle {
                                visible: segBtn.modelData.dot && !segBtn.sel
                                anchors.verticalCenter: parent.verticalCenter
                                width: 5; height: 5; radius: 2.5
                                color: LivePalette.color.primary
                            }
                        }
                        MouseArea {
                            id: segMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.switchTab(segBtn.index)
                        }
                    }
                }
            }
        }

        // ================= Persistent Mini Active Clock Banner (on Notes/Tasks) =================
        Item {
            readonly property bool showBanner: root.activeTab !== 2 && (root.timerActive || root.swRunning)
            Layout.fillWidth: true
            implicitHeight: showBanner ? 34 : 0
            opacity: showBanner ? 1 : 0
            clip: true
            visible: implicitHeight > 1
            Behavior on implicitHeight { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }

            Rectangle {
                anchors.fill: parent
                radius: 17
                color: LivePalette.color.primaryContainer

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12; anchors.rightMargin: 6
                    spacing: 7

                    SymbolIcon {
                        implicitWidth: 13; implicitHeight: 13
                        iconName: "alarm-symbolic"
                        tint: LivePalette.color.primary
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.timerActive
                            ? ((root.timerTask || root.timerLabel) + " · " + root.clockText(root.timerSeconds))
                            : ("Stopwatch · " + root.swFormatted(root.swMs))
                        font.family: Theme.font.mono
                        font.pixelSize: 11; font.weight: Font.DemiBold
                        color: LivePalette.color.primary
                        elide: Text.ElideRight
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.switchTab(2) }
                    }
                    Rectangle {
                        width: 24; height: 24; radius: 12
                        color: LivePalette.color.primary
                        scale: miniPlayM.pressed ? 0.86 : 1.0
                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                        SymbolIcon {
                            anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11
                            iconName: (root.timerActive ? root.timerRunning : root.swRunning)
                                ? "media-playback-pause-symbolic"
                                : "media-playback-start-symbolic"
                            tint: LivePalette.color.onPrimary
                        }
                        MouseArea {
                            id: miniPlayM; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!root.shellState) return;
                                if (root.timerActive) root.shellState.toggleFocusTimerPause();
                                else root.shellState.toggleStopwatch();
                            }
                        }
                    }
                }
            }
        }

        // ================= Animated Sub-View Stage =================
        Item {
            id: tabStage
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            transform: Translate { id: tabTx }
            ParallelAnimation {
                id: tabSlideAnim
                NumberAnimation { target: tabStage; property: "opacity"; from: 0.35; to: 1.0; duration: Theme.motion.fast; easing.type: Easing.OutCubic }
                NumberAnimation { target: tabStage; property: "scale"; from: 0.975; to: 1.0; duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
                NumberAnimation {
                    target: tabTx; property: "x"
                    from: root.activeTab > root.prevTab ? 22 : -22; to: 0
                    duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle
                }
            }

            // ---------- TAB 0: OBSIDIAN-GRADE MARKDOWN VAULT ----------
            Loader {
                id: noteVaultLoader
                anchors.fill: parent
                visible: root.activeTab === 0
                source: Qt.resolvedUrl("NoteVault.qml")
                onLoaded: if (item) item.shellState = Qt.binding(() => root.shellState)
            }

            // ---------- TAB 1: PRO TO-DO MANAGER ----------
            ColumnLayout {
                anchors.fill: parent
                visible: root.activeTab === 1
                spacing: 8

                // Progress Summary Strip
                Rectangle {
                    visible: root.todos.length > 0
                    Layout.fillWidth: true
                    radius: 16
                    color: LivePalette.color.surfaceContainer
                    implicitHeight: 42

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12; anchors.rightMargin: 12; anchors.topMargin: 7; anchors.bottomMargin: 7
                        spacing: 5
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: root.doneTodoCount + " / " + root.todos.length + " 完了"
                                font.pixelSize: 11; font.weight: Font.DemiBold
                                color: LivePalette.color.onSurface
                            }
                            Text {
                                text: Math.round(root.todoProgress * 100) + "%"
                                font.family: Theme.font.mono; font.pixelSize: 10; font.weight: Font.Bold
                                color: LivePalette.color.primary
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                visible: root.doneTodoCount > 0
                                radius: 9; implicitHeight: 20; implicitWidth: cdTxt.implicitWidth + 10
                                color: cdMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : "transparent"
                                Text { id: cdTxt; anchors.centerIn: parent; text: "完了を削除"; font.pixelSize: 10; font.weight: Font.Medium; color: LivePalette.color.primary }
                                MouseArea { id: cdMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.clearDoneTodos() }
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true; implicitHeight: 4; radius: 2
                            color: LivePalette.color.surfaceContainerHigh
                            Rectangle {
                                width: parent.width * root.todoProgress
                                height: parent.height; radius: 2
                                color: LivePalette.color.primary
                                Behavior on width { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutCubic } }
                            }
                        }
                    }
                }

                // Quick-Add Card with Priority Picker
                Rectangle {
                    Layout.fillWidth: true
                    radius: 18
                    color: todoAddInput.activeFocus ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer
                    implicitHeight: addCol.implicitHeight + 14
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                    ColumnLayout {
                        id: addCol
                        anchors.fill: parent; anchors.margins: 7; anchors.leftMargin: 10; anchors.rightMargin: 7
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            TextField {
                                id: todoAddInput
                                Layout.fillWidth: true
                                implicitHeight: 32
                                placeholderText: "タスク追加（#タグ 対応 · Enter）"
                                font.pixelSize: 12
                                leftPadding: 2; rightPadding: 4
                                color: LivePalette.color.onSurface
                                placeholderTextColor: LivePalette.color.onSurfaceVariant
                                background: Item {}
                                onAccepted: { root.addTodo(text); text = ""; }
                            }
                            Rectangle {
                                width: 32; height: 32; radius: addBtnM.pressed ? 9 : 16
                                color: todoAddInput.text.trim().length > 0 ? LivePalette.color.primary : LivePalette.color.surface
                                scale: addBtnM.pressed ? 0.88 : 1.0
                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                SymbolIcon {
                                    anchors.centerIn: parent; implicitWidth: 15; implicitHeight: 15
                                    iconName: "list-add-symbolic"
                                    tint: todoAddInput.text.trim().length > 0 ? LivePalette.color.onPrimary : LivePalette.color.onSurfaceVariant
                                }
                                MouseArea {
                                    id: addBtnM; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    enabled: todoAddInput.text.trim().length > 0
                                    onClicked: { root.addTodo(todoAddInput.text); todoAddInput.text = ""; }
                                }
                            }
                        }

                        Row {
                            spacing: 5
                            Text { anchors.verticalCenter: parent.verticalCenter; text: "優先度:"; font.pixelSize: 10; color: LivePalette.color.onSurfaceVariant }
                            Repeater {
                                model: [
                                    { key: "high", label: "High" },
                                    { key: "normal", label: "Normal" },
                                    { key: "low", label: "Low" }
                                ]
                                delegate: Rectangle {
                                    id: prChip
                                    required property var modelData
                                    readonly property bool sel: root.newPriority === modelData.key
                                    height: 20; radius: sel ? 7 : 10; width: prRow.implicitWidth + 12
                                    color: sel
                                        ? (modelData.key === "high" ? LivePalette.color.errorContainer : LivePalette.color.primaryContainer)
                                        : LivePalette.color.surface
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                    Row {
                                        id: prRow; anchors.centerIn: parent; spacing: 4
                                        Rectangle { width: 5; height: 5; radius: 2.5; anchors.verticalCenter: parent.verticalCenter; color: root.priorityColor(prChip.modelData.key) }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: prChip.modelData.label
                                            font.pixelSize: 10; font.weight: prChip.sel ? Font.DemiBold : Font.Normal
                                            color: prChip.sel
                                                ? (prChip.modelData.key === "high" ? LivePalette.color.error : LivePalette.color.primary)
                                                : LivePalette.color.onSurfaceVariant
                                        }
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.newPriority = prChip.modelData.key }
                                }
                            }
                        }
                    }
                }

                // Filter Chips (Status + auto-extracted #tags)
                Flickable {
                    Layout.fillWidth: true
                    implicitHeight: 28
                    contentWidth: tfRow.implicitWidth
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Row {
                        id: tfRow; spacing: 5
                        Repeater {
                            model: [
                                { k: "all", l: "All " + root.todos.length },
                                { k: "active", l: "Active " + root.activeTodoCount },
                                { k: "high", l: "High" },
                                { k: "done", l: "Done " + root.doneTodoCount }
                            ]
                            delegate: Rectangle {
                                id: stChip
                                required property var modelData
                                readonly property bool sel: root.taskFilter === modelData.k && root.taskTagFilter === ""
                                height: 26; radius: sel ? 9 : 13; width: stTxt.implicitWidth + 14
                                color: sel ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                                Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                Text {
                                    id: stTxt; anchors.centerIn: parent; text: stChip.modelData.l
                                    font.pixelSize: 10; font.weight: stChip.sel ? Font.DemiBold : Font.Medium
                                    color: stChip.sel ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.taskFilter = stChip.modelData.k; root.taskTagFilter = ""; } }
                            }
                        }
                        Repeater {
                            model: root.taskTags
                            delegate: Rectangle {
                                id: ttgChip
                                required property var modelData
                                readonly property bool sel: root.taskTagFilter === modelData.tag
                                height: 26; radius: sel ? 9 : 13; width: ttgTxt.implicitWidth + 14
                                color: sel ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                                Text {
                                    id: ttgTxt; anchors.centerIn: parent; text: "#" + ttgChip.modelData.tag
                                    font.pixelSize: 10; font.weight: ttgChip.sel ? Font.DemiBold : Font.Medium
                                    color: ttgChip.sel ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.taskTagFilter = ttgChip.sel ? "" : ttgChip.modelData.tag }
                            }
                        }
                    }
                }

                // Task List
                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 6
                    model: root.filteredTodos
                    ScrollBar.vertical: ScrollBar {}
                    add: Transition {
                        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.motion.fast; easing.type: Easing.OutCubic }
                        NumberAnimation { property: "scale"; from: 0.92; to: 1; duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard }
                    }
                    displaced: Transition {
                        NumberAnimation { properties: "y"; duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
                    }

                    delegate: Rectangle {
                        id: tItem
                        required property var modelData
                        required property int index
                        readonly property bool isEditing: root.editingTodoId === modelData.id
                        readonly property bool isExpanded: root.expandedTodoId === modelData.id
                        readonly property var subs: modelData.subs || []
                        readonly property int subsDone: subs.filter(s => s.done).length
                        readonly property var tags: root.extractTags(modelData.text || "")
                        readonly property bool hovered: tHover.hovered

                        width: ListView.view.width - 2
                        implicitHeight: tItemCol.implicitHeight + 16
                        radius: isExpanded ? 20 : 16
                        color: hovered ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer
                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                        HoverHandler { id: tHover }

                        ColumnLayout {
                            id: tItemCol
                            anchors.fill: parent
                            anchors.leftMargin: 10; anchors.rightMargin: 8; anchors.topMargin: 8; anchors.bottomMargin: 8
                            spacing: 5

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 7

                                // Animated M3 Checkbox
                                Rectangle {
                                    Layout.preferredWidth: 20; Layout.preferredHeight: 20
                                    Layout.alignment: Qt.AlignTop; Layout.topMargin: 1
                                    radius: tItem.modelData.done ? 10 : 6
                                    color: tItem.modelData.done ? LivePalette.color.primary : LivePalette.color.surface
                                    scale: tCbM.pressed ? 0.82 : 1.0
                                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                    SymbolIcon {
                                        anchors.centerIn: parent; implicitWidth: 12; implicitHeight: 12
                                        visible: scale > 0.05
                                        scale: tItem.modelData.done ? 1.0 : 0.0
                                        iconName: "object-select-symbolic"
                                        tint: LivePalette.color.onPrimary
                                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                                    }
                                    MouseArea { id: tCbM; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleTodo(tItem.modelData.id) }
                                }

                                // Priority dot (click to cycle High / Normal / Low)
                                Rectangle {
                                    Layout.preferredWidth: 7; Layout.preferredHeight: 7; radius: 3.5
                                    Layout.alignment: Qt.AlignTop; Layout.topMargin: 7
                                    color: root.priorityColor(tItem.modelData.priority)
                                    opacity: tItem.modelData.done ? 0.35 : 1.0
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                    MouseArea {
                                        anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.cycleTodoPriority(tItem.modelData.id)
                                    }
                                }

                                // Task text or inline editor
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 3

                                    Text {
                                        visible: !tItem.isEditing
                                        Layout.fillWidth: true
                                        text: root.stripTags(tItem.modelData.text) || tItem.modelData.text
                                        textFormat: Text.PlainText
                                        wrapMode: Text.Wrap
                                        font.pixelSize: 12
                                        font.weight: tItem.modelData.priority === "high" && !tItem.modelData.done ? Font.DemiBold : Font.Normal
                                        font.strikeout: tItem.modelData.done
                                        color: tItem.modelData.done ? LivePalette.color.onSurfaceVariant : LivePalette.color.onSurface
                                        opacity: tItem.modelData.done ? 0.6 : 1.0
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.expandedTodoId = tItem.isExpanded ? "" : tItem.modelData.id
                                            onDoubleClicked: {
                                                tEditField.text = tItem.modelData.text;
                                                root.editingTodoId = tItem.modelData.id;
                                                Qt.callLater(() => { tEditField.forceActiveFocus(); tEditField.selectAll(); });
                                            }
                                        }
                                    }

                                    TextField {
                                        id: tEditField
                                        visible: tItem.isEditing
                                        Layout.fillWidth: true
                                        implicitHeight: 28
                                        font.pixelSize: 12
                                        leftPadding: 6; rightPadding: 6
                                        color: LivePalette.color.onSurface
                                        background: Rectangle { radius: 8; color: LivePalette.color.surface }
                                        onAccepted: root.updateTodoText(tItem.modelData.id, text)
                                        Keys.onEscapePressed: root.editingTodoId = ""
                                    }

                                    Row {
                                        visible: tItem.tags.length > 0 || tItem.subs.length > 0
                                        spacing: 4
                                        Repeater {
                                            model: tItem.tags
                                            delegate: Rectangle {
                                                required property string modelData
                                                radius: 6; implicitHeight: 16; implicitWidth: tkTg.implicitWidth + 8
                                                color: Qt.alpha(LivePalette.color.primary, 0.14)
                                                Text { id: tkTg; anchors.centerIn: parent; text: "#" + modelData; font.pixelSize: 9; color: LivePalette.color.primary }
                                            }
                                        }
                                        Rectangle {
                                            visible: tItem.subs.length > 0
                                            radius: 6; implicitHeight: 16; implicitWidth: sbCnt.implicitWidth + 8
                                            color: LivePalette.color.surface
                                            Text {
                                                id: sbCnt; anchors.centerIn: parent
                                                text: "↳ " + tItem.subsDone + "/" + tItem.subs.length
                                                font.family: Theme.font.mono; font.pixelSize: 9
                                                color: tItem.subsDone === tItem.subs.length ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                            }
                                        }
                                    }
                                }

                                // Quick hover actions: Focus Timer, Edit, Delete
                                Row {
                                    Layout.alignment: Qt.AlignTop
                                    spacing: 1
                                    opacity: tItem.hovered || tItem.isExpanded ? 1.0 : 0.28
                                    Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }

                                    Rectangle {
                                        visible: !tItem.modelData.done
                                        width: 22; height: 22; radius: 11
                                        color: focM.containsMouse ? LivePalette.color.primaryContainer : "transparent"
                                        SymbolIcon { anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11; iconName: "media-playback-start-symbolic"; tint: focM.containsMouse ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant }
                                        MouseArea { id: focM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.focusOnTodo(tItem.modelData) }
                                    }
                                    Rectangle {
                                        width: 22; height: 22; radius: 11
                                        color: edM.containsMouse ? LivePalette.color.surface : "transparent"
                                        SymbolIcon { anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11; iconName: "document-edit-symbolic"; tint: LivePalette.color.onSurfaceVariant }
                                        MouseArea {
                                            id: edM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (tItem.isEditing) root.updateTodoText(tItem.modelData.id, tEditField.text);
                                                else {
                                                    tEditField.text = tItem.modelData.text;
                                                    root.editingTodoId = tItem.modelData.id;
                                                    Qt.callLater(() => { tEditField.forceActiveFocus(); tEditField.selectAll(); });
                                                }
                                            }
                                        }
                                    }
                                    Rectangle {
                                        width: 22; height: 22; radius: 11
                                        color: dlM.containsMouse ? LivePalette.color.errorContainer : "transparent"
                                        SymbolIcon { anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11; iconName: "window-close-symbolic"; tint: dlM.containsMouse ? LivePalette.color.error : LivePalette.color.onSurfaceVariant }
                                        MouseArea { id: dlM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.removeTodo(tItem.modelData.id) }
                                    }
                                }
                            }

                            // Expandable Subtasks & Reorder Controls
                            ColumnLayout {
                                visible: tItem.isExpanded
                                Layout.fillWidth: true
                                Layout.leftMargin: 26
                                Layout.topMargin: 2
                                spacing: 4

                                Repeater {
                                    model: tItem.subs
                                    delegate: RowLayout {
                                        id: sRow
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Rectangle {
                                            width: 15; height: 15; radius: sRow.modelData.done ? 7.5 : 4
                                            color: sRow.modelData.done ? LivePalette.color.primary : LivePalette.color.surface
                                            SymbolIcon { anchors.centerIn: parent; implicitWidth: 9; implicitHeight: 9; visible: sRow.modelData.done; iconName: "object-select-symbolic"; tint: LivePalette.color.onPrimary }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleSubtask(tItem.modelData.id, sRow.modelData.id) }
                                        }
                                        Text {
                                            Layout.fillWidth: true; text: sRow.modelData.text; textFormat: Text.PlainText
                                            font.pixelSize: 11; font.strikeout: sRow.modelData.done
                                            color: sRow.modelData.done ? LivePalette.color.onSurfaceVariant : LivePalette.color.onSurface
                                            elide: Text.ElideRight
                                        }
                                        SymbolIcon {
                                            implicitWidth: 10; implicitHeight: 10; iconName: "window-close-symbolic"; tint: LivePalette.color.onSurfaceVariant; opacity: 0.6
                                            MouseArea { anchors.fill: parent; anchors.margins: -3; cursorShape: Qt.PointingHandCursor; onClicked: root.removeSubtask(tItem.modelData.id, sRow.modelData.id) }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    TextField {
                                        id: subIn
                                        Layout.fillWidth: true; implicitHeight: 26
                                        placeholderText: "サブタスク追加…"
                                        font.pixelSize: 11; leftPadding: 8; rightPadding: 6
                                        color: LivePalette.color.onSurface
                                        placeholderTextColor: LivePalette.color.onSurfaceVariant
                                        background: Rectangle { radius: 8; color: LivePalette.color.surface }
                                        onAccepted: { root.addSubtask(tItem.modelData.id, text); text = ""; }
                                    }
                                    Rectangle {
                                        width: 24; height: 24; radius: 12; color: LivePalette.color.surface
                                        SymbolIcon { anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11; iconName: "go-up-symbolic"; tint: LivePalette.color.onSurfaceVariant }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.moveTodo(tItem.modelData.id, -1) }
                                    }
                                    Rectangle {
                                        width: 24; height: 24; radius: 12; color: LivePalette.color.surface
                                        SymbolIcon { anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11; iconName: "go-down-symbolic"; tint: LivePalette.color.onSurfaceVariant }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.moveTodo(tItem.modelData.id, 1) }
                                    }
                                }
                            }
                        }
                    }

                    Label {
                        anchors.centerIn: parent
                        visible: parent.count === 0
                        text: root.todos.length === 0 ? "タスクなし — 上から追加" : "該当するタスクがありません"
                        font.pixelSize: 12
                        color: LivePalette.color.onSurfaceVariant
                    }
                }

                // Undo Delete Snackbar
                Item {
                    readonly property bool shown: !!root.lastDeletedTodo
                    Layout.fillWidth: true
                    implicitHeight: shown ? 36 : 0
                    opacity: shown ? 1 : 0
                    clip: true
                    visible: implicitHeight > 1
                    Behavior on implicitHeight { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }

                    Rectangle {
                        anchors.fill: parent; radius: 18
                        color: LivePalette.color.surfaceContainerHigh
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8
                            Text {
                                Layout.fillWidth: true
                                text: "削除しました: " + (root.lastDeletedTodo ? root.lastDeletedTodo.text : "")
                                font.pixelSize: 11; color: LivePalette.color.onSurface; elide: Text.ElideRight
                            }
                            Rectangle {
                                radius: 11; implicitHeight: 24; implicitWidth: undoLbl.implicitWidth + 14
                                color: LivePalette.color.primaryContainer
                                Text { id: undoLbl; anchors.centerIn: parent; text: "元に戻す"; font.pixelSize: 10; font.weight: Font.DemiBold; color: LivePalette.color.primary }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.undoDeleteTodo() }
                            }
                        }
                    }
                }
            }

            // ---------- TAB 2: CIRCULAR POMODORO TIMER & SUB-SECOND STOPWATCH ----------
            ScrollView {
                anchors.fill: parent
                visible: root.activeTab === 2
                contentWidth: availableWidth
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                ColumnLayout {
                    width: parent.width
                    spacing: 12

                    // Circular Pomodoro Ring Card
                    Rectangle {
                        Layout.fillWidth: true
                        radius: root.timerRunning ? 28 : 22
                        color: root.timerRunning ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                        implicitHeight: pomoCol.implicitHeight + 28
                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                        ColumnLayout {
                            id: pomoCol
                            anchors.fill: parent; anchors.margins: 14
                            spacing: 10

                            // Header: round dots + today completed pill
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Row {
                                    spacing: 4
                                    Repeater {
                                        model: 4
                                        delegate: Rectangle {
                                            required property int index
                                            readonly property bool filled: index < root.pomoRound
                                            readonly property bool current: index === root.pomoRound && root.timerRunning && root.timerMode === "focus"
                                            width: current ? 14 : 6; height: 6; radius: 3
                                            color: (filled || current) ? LivePalette.color.primary : Qt.alpha(LivePalette.color.onSurfaceVariant, 0.32)
                                            Behavior on width { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                        }
                                    }
                                }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    radius: 9; implicitHeight: 20; implicitWidth: pTodayTxt.implicitWidth + 12
                                    color: Qt.alpha(LivePalette.color.surface, 0.55)
                                    Text {
                                        id: pTodayTxt; anchors.centerIn: parent
                                        text: "Today " + root.pomoToday
                                        font.family: Theme.font.mono; font.pixelSize: 10; font.weight: Font.DemiBold
                                        color: LivePalette.color.primary
                                    }
                                }
                            }

                            // Smooth Circular Progress Ring
                            Item {
                                Layout.alignment: Qt.AlignHCenter
                                width: 158; height: 158

                                Canvas {
                                    id: ringCanvas
                                    anchors.fill: parent
                                    property real animProgress: root.timerActive ? root.timerProgress : 1.0
                                    property color activeCol: root.timerRunning ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                    property color trackCol: Qt.alpha(LivePalette.color.onSurface, 0.10)
                                    Behavior on animProgress { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                                    onAnimProgressChanged: requestPaint()
                                    onActiveColChanged: requestPaint()
                                    onTrackColChanged: requestPaint()
                                    onVisibleChanged: if (visible) requestPaint()

                                    onPaint: {
                                        const ctx = getContext("2d");
                                        ctx.reset();
                                        const cx = width / 2;
                                        const cy = height / 2;
                                        const r = Math.min(cx, cy) - 10;
                                        ctx.lineWidth = 9;
                                        ctx.lineCap = "round";

                                        // Background track
                                        ctx.beginPath();
                                        ctx.arc(cx, cy, r, 0, Math.PI * 2);
                                        ctx.strokeStyle = trackCol;
                                        ctx.stroke();

                                        // Progress arc
                                        if (root.timerActive && animProgress > 0.002) {
                                            const start = -Math.PI / 2;
                                            const end = start + Math.PI * 2 * animProgress;
                                            ctx.beginPath();
                                            ctx.arc(cx, cy, r, start, end);
                                            ctx.strokeStyle = activeCol;
                                            ctx.stroke();
                                        }
                                    }
                                }

                                Column {
                                    anchors.centerIn: parent
                                    spacing: 2
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: root.timerActive
                                            ? (root.timerRunning ? root.timerLabel : "Paused")
                                            : "Ready"
                                        font.pixelSize: 11; font.weight: Font.DemiBold
                                        color: root.timerRunning ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                    }
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: root.timerActive ? root.clockText(root.timerSeconds) : "25:00"
                                        font.family: Theme.font.display
                                        font.pixelSize: 32
                                        color: root.timerRunning ? LivePalette.color.primary : LivePalette.color.onSurface
                                    }
                                    Text {
                                        visible: root.timerTask !== ""
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: 118
                                        horizontalAlignment: Text.AlignHCenter
                                        text: root.timerTask
                                        font.pixelSize: 10
                                        color: LivePalette.color.onSurfaceVariant
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            // Active / Start Controls
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                SettingsActionButton {
                                    Layout.fillWidth: true
                                    implicitHeight: 38
                                    primary: true
                                    iconName: root.timerRunning ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                                    text: root.timerActive ? (root.timerRunning ? "Pause" : "Resume") : "Start 25m Focus"
                                    onClicked: {
                                        if (!root.shellState) return;
                                        if (root.timerActive) root.shellState.toggleFocusTimerPause();
                                        else root.shellState.startFocusTimer(25, "Focus", "focus", taskLabelInput.text.trim());
                                    }
                                }

                                Rectangle {
                                    visible: root.timerActive
                                    Layout.preferredWidth: 38; Layout.preferredHeight: 38
                                    radius: stpM.pressed ? 10 : 19
                                    color: stpM.containsMouse ? LivePalette.color.errorContainer : LivePalette.color.surfaceContainerHigh
                                    scale: stpM.pressed ? 0.88 : 1.0
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                    SymbolIcon { anchors.centerIn: parent; implicitWidth: 16; implicitHeight: 16; iconName: "media-playback-stop-symbolic"; tint: stpM.containsMouse ? LivePalette.color.error : LivePalette.color.onSurface }
                                    MouseArea { id: stpM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.shellState) root.shellState.stopFocusTimer() }
                                }
                            }

                            // Quick Adjust (-1m / +1m / +5m) when active
                            RowLayout {
                                visible: root.timerActive
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: [
                                        { l: "-1m", d: -1 },
                                        { l: "+1m", d: 1 },
                                        { l: "+5m", d: 5 }
                                    ]
                                    delegate: Rectangle {
                                        id: adjBtn
                                        required property var modelData
                                        Layout.fillWidth: true; implicitHeight: 28
                                        radius: adjM.pressed ? 8 : 14
                                        color: Qt.alpha(LivePalette.color.surface, adjM.containsMouse ? 0.85 : 0.55)
                                        scale: adjM.pressed ? 0.93 : 1.0
                                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                        Text { anchors.centerIn: parent; text: adjBtn.modelData.l; font.family: Theme.font.mono; font.pixelSize: 11; font.weight: Font.DemiBold; color: LivePalette.color.onSurface }
                                        MouseArea { id: adjM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.shellState) root.shellState.adjustFocusTimer(adjBtn.modelData.d) }
                                    }
                                }
                            }

                            // Preset Chips + Custom Input Toggle
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                Repeater {
                                    model: [
                                        { l: "5m",  m: 5,  k: "Break", mode: "shortBreak" },
                                        { l: "15m", m: 15, k: "Long Break", mode: "longBreak" },
                                        { l: "25m", m: 25, k: "Focus", mode: "focus" },
                                        { l: "45m", m: 45, k: "Focus", mode: "focus" },
                                        { l: "60m", m: 60, k: "Focus", mode: "focus" }
                                    ]
                                    delegate: Rectangle {
                                        id: preChip
                                        required property var modelData
                                        Layout.fillWidth: true; implicitHeight: 30
                                        radius: preM.pressed ? 8 : 15
                                        color: LivePalette.color.surfaceContainerHigh
                                        scale: preM.pressed ? 0.92 : 1.0
                                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                        Text { anchors.centerIn: parent; text: preChip.modelData.l; font.family: Theme.font.mono; font.pixelSize: 10; font.weight: Font.DemiBold; color: LivePalette.color.onSurface }
                                        MouseArea {
                                            id: preM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: if (root.shellState) root.shellState.startFocusTimer(preChip.modelData.m, preChip.modelData.k, preChip.modelData.mode, taskLabelInput.text.trim())
                                        }
                                    }
                                }
                                Rectangle {
                                    Layout.preferredWidth: 32; implicitHeight: 30
                                    radius: root.customTimerOpen ? 9 : 15
                                    color: root.customTimerOpen ? LivePalette.color.primary : LivePalette.color.surfaceContainerHigh
                                    SymbolIcon { anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13; iconName: "list-add-symbolic"; tint: root.customTimerOpen ? LivePalette.color.onPrimary : LivePalette.color.onSurface }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: { root.customTimerOpen = !root.customTimerOpen; if (root.customTimerOpen) Qt.callLater(() => customDurIn.forceActiveFocus()); }
                                    }
                                }
                            }

                            // Custom Duration (min or MM:SS)
                            RowLayout {
                                visible: root.customTimerOpen
                                Layout.fillWidth: true; spacing: 6
                                TextField {
                                    id: customDurIn; Layout.fillWidth: true; implicitHeight: 34
                                    placeholderText: "分 または MM:SS（例: 10, 1:30）"
                                    font.pixelSize: 12; leftPadding: 11
                                    color: LivePalette.color.onSurface
                                    placeholderTextColor: LivePalette.color.onSurfaceVariant
                                    background: Rectangle { radius: 12; color: LivePalette.color.surface }
                                    onAccepted: {
                                        const secs = root.parseCustomDuration(text);
                                        if (secs > 0 && root.shellState) {
                                            root.shellState.startFocusTimerSeconds(secs, "Timer", "custom", taskLabelInput.text.trim());
                                            text = ""; root.customTimerOpen = false;
                                        }
                                    }
                                }
                                SettingsActionButton {
                                    implicitHeight: 34; horizontalPadding: 14; primary: true; text: "Go"
                                    enabled: root.parseCustomDuration(customDurIn.text) > 0
                                    onClicked: {
                                        const secs = root.parseCustomDuration(customDurIn.text);
                                        if (secs > 0 && root.shellState) {
                                            root.shellState.startFocusTimerSeconds(secs, "Timer", "custom", taskLabelInput.text.trim());
                                            customDurIn.text = ""; root.customTimerOpen = false;
                                        }
                                    }
                                }
                            }

                            // Task Label + Auto-Cycle & Sound Option Chips
                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                TextField {
                                    id: taskLabelInput
                                    Layout.fillWidth: true; implicitHeight: 30
                                    text: root.timerTask
                                    placeholderText: "セッションラベル（任意）"
                                    font.pixelSize: 11; leftPadding: 10; rightPadding: 8
                                    color: LivePalette.color.onSurface
                                    placeholderTextColor: LivePalette.color.onSurfaceVariant
                                    background: Rectangle { radius: 11; color: Qt.alpha(LivePalette.color.surface, 0.72) }
                                    onTextEdited: if (root.shellState) root.shellState.focusTimerTask = text.trim()
                                }
                                Rectangle {
                                    Layout.preferredWidth: 30; implicitHeight: 30; radius: root.pomoAuto ? 9 : 15
                                    color: root.pomoAuto ? LivePalette.color.primary : Qt.alpha(LivePalette.color.surface, 0.72)
                                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                    SymbolIcon { anchors.centerIn: parent; implicitWidth: 14; implicitHeight: 14; iconName: "media-playlist-repeat-symbolic"; tint: root.pomoAuto ? LivePalette.color.onPrimary : LivePalette.color.onSurfaceVariant }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.shellState) root.shellState.setPomodoroAutoCycle(!root.pomoAuto) }
                                }
                                Rectangle {
                                    Layout.preferredWidth: 30; implicitHeight: 30; radius: root.timerSound ? 9 : 15
                                    color: root.timerSound ? LivePalette.color.surfaceContainerHigh : Qt.alpha(LivePalette.color.surface, 0.72)
                                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                    SymbolIcon {
                                        anchors.centerIn: parent; implicitWidth: 14; implicitHeight: 14
                                        iconName: root.timerSound ? "audio-volume-high-symbolic" : "audio-volume-muted-symbolic"
                                        tint: root.timerSound ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.shellState) root.shellState.setTimerSoundEnabled(!root.timerSound) }
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: (root.pomoAuto ? "自動サイクル ON (25→5→…→15m)" : "自動サイクル OFF") + " · " + (root.timerSound ? "通知音 ON" : "通知音 OFF")
                                font.pixelSize: 10; color: LivePalette.color.onSurfaceVariant; opacity: 0.78
                            }
                        }
                    }

                    // ================= Sub-Second Stopwatch & Laps Card =================
                    Rectangle {
                        Layout.fillWidth: true
                        radius: root.swRunning ? 26 : 22
                        color: root.swRunning ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                        implicitHeight: swCol.implicitHeight + 28
                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                        ColumnLayout {
                            id: swCol
                            anchors.fill: parent; anchors.margins: 14
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "Stopwatch"
                                    font.pixelSize: 12; font.weight: Font.DemiBold
                                    color: root.swRunning ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    visible: root.swLaps.length > 0
                                    radius: 9; implicitHeight: 22; implicitWidth: cpLapTxt.implicitWidth + 12
                                    color: Qt.alpha(LivePalette.color.surface, 0.65)
                                    Text {
                                        id: cpLapTxt; anchors.centerIn: parent
                                        text: root.lapsCopied ? "Copied" : "Copy laps"
                                        font.pixelSize: 10; font.weight: Font.DemiBold; color: LivePalette.color.primary
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const lines = root.swLaps.slice().reverse().map(l =>
                                                "Lap " + String(l.num).padStart(2, "0") + "  +" + root.swFormatted(l.splitMs) + "  (" + root.swFormatted(l.totalMs) + ")"
                                            );
                                            const out = lines.join("\n");
                                            if (root.shellState) root.shellState.copyToClipboard(out);
                                            else Quickshell.clipboardText = out;
                                            root.lapsCopied = true;
                                            lapsCopyReset.restart();
                                        }
                                    }
                                }
                            }

                            // Main readout: MM:SS + .cc centiseconds
                            Row {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 2
                                readonly property string full: root.swFormatted(root.swMs)
                                readonly property int dotIdx: full.lastIndexOf(".")
                                Text {
                                    anchors.baseline: csText.baseline
                                    text: parent.dotIdx > 0 ? parent.full.slice(0, parent.dotIdx) : parent.full
                                    font.family: Theme.font.display; font.pixelSize: 32
                                    color: root.swRunning ? LivePalette.color.primary : LivePalette.color.onSurface
                                }
                                Text {
                                    id: csText
                                    text: parent.dotIdx > 0 ? parent.full.slice(parent.dotIdx) : ".00"
                                    font.family: Theme.font.mono; font.pixelSize: 17; font.weight: Font.DemiBold
                                    color: root.swRunning ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                SettingsActionButton {
                                    Layout.fillWidth: true; implicitHeight: 36
                                    primary: !root.swRunning
                                    iconName: root.swRunning ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                                    text: root.swRunning ? "Pause" : (root.swMs > 0 ? "Resume" : "Start")
                                    onClicked: if (root.shellState) root.shellState.toggleStopwatch()
                                }
                                SettingsActionButton {
                                    implicitHeight: 36; horizontalPadding: 16
                                    text: "Lap"
                                    enabled: root.swRunning
                                    onClicked: if (root.shellState) root.shellState.recordStopwatchLap()
                                }
                                SettingsActionButton {
                                    implicitHeight: 36; horizontalPadding: 14
                                    text: "Reset"
                                    enabled: root.swMs > 0 || root.swRunning
                                    onClicked: if (root.shellState) root.shellState.resetStopwatch()
                                }
                            }

                            // Recorded Laps with BEST / SLOW badges
                            ColumnLayout {
                                visible: root.swLaps.length > 0
                                Layout.fillWidth: true
                                spacing: 4

                                Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(LivePalette.color.outlineVariant, 0.35) }

                                Repeater {
                                    model: root.swLaps.slice(0, 12)
                                    delegate: Rectangle {
                                        id: lapRow
                                        required property var modelData
                                        readonly property bool isBest: root.bestLapMs >= 0 && modelData.splitMs === root.bestLapMs && root.bestLapMs !== root.worstLapMs
                                        readonly property bool isSlow: root.worstLapMs >= 0 && modelData.splitMs === root.worstLapMs && root.bestLapMs !== root.worstLapMs
                                        Layout.fillWidth: true; implicitHeight: 28; radius: 10
                                        color: isBest ? Qt.alpha(LivePalette.color.primary, 0.16)
                                             : (isSlow ? Qt.alpha(LivePalette.color.error, 0.14)
                                                : Qt.alpha(LivePalette.color.surface, 0.45))

                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                            spacing: 6
                                            Text {
                                                text: "#" + String(lapRow.modelData.num).padStart(2, "0")
                                                font.family: Theme.font.mono; font.pixelSize: 10; font.weight: Font.Bold
                                                color: LivePalette.color.onSurfaceVariant
                                            }
                                            Rectangle {
                                                visible: lapRow.isBest || lapRow.isSlow
                                                radius: 5; implicitHeight: 15; implicitWidth: tagL.implicitWidth + 6
                                                color: lapRow.isBest ? LivePalette.color.primary : LivePalette.color.errorContainer
                                                Text {
                                                    id: tagL; anchors.centerIn: parent
                                                    text: lapRow.isBest ? "Best" : "Slow"
                                                    font.pixelSize: 9; font.weight: Font.DemiBold
                                                    color: lapRow.isBest ? LivePalette.color.onPrimary : LivePalette.color.error
                                                }
                                            }
                                            Item { Layout.fillWidth: true }
                                            Text {
                                                text: "+" + root.swFormatted(lapRow.modelData.splitMs)
                                                font.family: Theme.font.mono; font.pixelSize: 11; font.weight: Font.DemiBold
                                                color: lapRow.isBest ? LivePalette.color.primary : (lapRow.isSlow ? LivePalette.color.error : LivePalette.color.onSurface)
                                            }
                                            Text {
                                                text: root.swFormatted(lapRow.modelData.totalMs)
                                                font.family: Theme.font.mono; font.pixelSize: 10
                                                color: LivePalette.color.onSurfaceVariant
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Item { implicitHeight: 8 }
                }
            }
        }
    }
}
