import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import "Theme.js" as Theme

ScrollView {
    id: panel
    property var shellState: null
    property real panelWidth: 380
    property var hostScreen: null

    contentWidth: availableWidth
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

    readonly property string ctlScript: Quickshell.env("HOME") + "/.config/quickshell/main/streamdeck-ctl.py"

    property bool serviceActive: false
    property string devicePath: ""
    property var configData: ({ brightness: 75, pages: [] })
    property int currentPageIdx: 0
    property int selectedKeyIdx: 0
    property bool swapMode: false
    property bool editingPageName: false
    property string editorTab: "preset"     // "preset" | "custom"
    property string presetCat: "hade"       // "hade" | "window" | "media" | "system"
    property bool savedFlash: false
    property bool suppressToast: false

    // Custom form state
    property string editLabel: ""
    property string editKind: "shell"       // "shell" | "workspace" | "page"
    property string editCommand: ""
    property int editWorkspace: 1
    property string editIcon: "terminal"
    property bool editDanger: false

    // Verified system -symbolic icon mapping (zero Nerd Font tofu)
    readonly property var symbolicMap: ({
        "camera": "camera-photo-symbolic",
        "record": "media-record-symbolic",
        "launcher": "view-app-grid-symbolic",
        "clipboard": "edit-paste-symbolic",
        "tools": "preferences-system-symbolic",
        "bell": "notifications-symbolic",
        "shelf": "document-save-symbolic",
        "terminal": "utilities-terminal-symbolic",
        "folder": "folder-symbolic",
        "scratchpad": "view-grid-symbolic",
        "float": "window-maximize-symbolic",
        "fullscreen": "view-fullscreen-symbolic",
        "split": "view-dual-symbolic",
        "close": "window-close-symbolic",
        "vol_down": "audio-volume-low-symbolic",
        "vol_up": "audio-volume-high-symbolic",
        "vol_mute": "audio-volume-muted-symbolic",
        "mic": "audio-input-microphone-symbolic",
        "prev": "media-skip-backward-symbolic",
        "play": "media-playback-start-symbolic",
        "next": "media-skip-forward-symbolic",
        "palette": "applications-graphics-symbolic",
        "settings": "preferences-system-symbolic",
        "sun_down": "display-brightness-symbolic",
        "sun_up": "display-brightness-symbolic",
        "emoji": "face-smile-symbolic",
        "ai": "starred-symbolic",
        "arrow_left": "go-previous-symbolic",
        "arrow_right": "go-next-symbolic",
        "clock": "preferences-system-time-symbolic"
    })

    readonly property var customIcons: [
        "terminal", "folder", "launcher", "camera", "record", "clipboard",
        "tools", "bell", "shelf", "play", "mic", "palette", "settings", "ai", "close"
    ]

    readonly property var presetGroups: ({
        "hade": [
            { id: "shot", label: "スクショ", icon: "camera", spec: { widget: "screenshot", label: "SHOT", action: { type: "qs_ipc", target: "capture", method: "toggleScreenshot" } } },
            { id: "rec", label: "録画", icon: "record", spec: { widget: "record", label: "REC", action: { type: "qs_ipc", target: "capture", method: "toggleRecord" } } },
            { id: "launch", label: "ランチャー", icon: "launcher", spec: { icon: "launcher", label: "LAUNCH", action: { type: "qs_ipc", target: "launcher", method: "toggle" }, long_action: { type: "qs_ipc", target: "launcher", method: "emoji" } } },
            { id: "clip", label: "クリップ", icon: "clipboard", spec: { icon: "clipboard", label: "CLIP", action: { type: "qs_ipc", target: "clipboard", method: "toggle" } } },
            { id: "tools", label: "Quick Tools", icon: "tools", spec: { icon: "tools", label: "TOOLS", action: { type: "qs_ipc", target: "quickTools_{screen}", method: "toggle" } } },
            { id: "alerts", label: "通知", icon: "bell", spec: { icon: "bell", label: "ALERTS", action: { type: "qs_ipc", target: "alerts_{screen}", method: "toggle" } } },
            { id: "shelf", label: "Drop Shelf", icon: "shelf", spec: { icon: "shelf", label: "SHELF", action: { type: "qs_ipc", target: "quickTools_{screen}", method: "toggleDropShelf" } } },
            { id: "clock", label: "時計 / Island", icon: "clock", spec: { widget: "clock", action: { type: "qs_ipc", target: "island_{screen}", method: "toggle" } } },
            { id: "emoji", label: "絵文字", icon: "emoji", spec: { icon: "emoji", label: "EMOJI", action: { type: "qs_ipc", target: "launcher", method: "emoji" } } }
        ],
        "window": [
            { id: "ws1", label: "WS 1", icon: "scratchpad", spec: { widget: "workspace", workspace: 1, label: "WS", action: { type: "hyprctl", args: ["dispatch", "hl.dsp.focus({ workspace = 1 })"] }, long_action: { type: "hyprctl", args: ["dispatch", "hl.dsp.window.move({ workspace = 1 })"] } } },
            { id: "ws2", label: "WS 2", icon: "scratchpad", spec: { widget: "workspace", workspace: 2, label: "WS", action: { type: "hyprctl", args: ["dispatch", "hl.dsp.focus({ workspace = 2 })"] }, long_action: { type: "hyprctl", args: ["dispatch", "hl.dsp.window.move({ workspace = 2 })"] } } },
            { id: "ws3", label: "WS 3", icon: "scratchpad", spec: { widget: "workspace", workspace: 3, label: "WS", action: { type: "hyprctl", args: ["dispatch", "hl.dsp.focus({ workspace = 3 })"] }, long_action: { type: "hyprctl", args: ["dispatch", "hl.dsp.window.move({ workspace = 3 })"] } } },
            { id: "ws4", label: "WS 4", icon: "scratchpad", spec: { widget: "workspace", workspace: 4, label: "WS", action: { type: "hyprctl", args: ["dispatch", "hl.dsp.focus({ workspace = 4 })"] }, long_action: { type: "hyprctl", args: ["dispatch", "hl.dsp.window.move({ workspace = 4 })"] } } },
            { id: "ws5", label: "WS 5", icon: "scratchpad", spec: { widget: "workspace", workspace: 5, label: "WS", action: { type: "hyprctl", args: ["dispatch", "hl.dsp.focus({ workspace = 5 })"] }, long_action: { type: "hyprctl", args: ["dispatch", "hl.dsp.window.move({ workspace = 5 })"] } } },
            { id: "scratch", label: "Scratchpad", icon: "scratchpad", spec: { widget: "scratchpad", label: "SCRATCH", action: { type: "hyprctl", args: ["dispatch", "hl.dsp.workspace.toggle_special('magic')"] }, long_action: { type: "hyprctl", args: ["dispatch", "hl.dsp.window.move({ workspace = 'special:magic' })"] } } },
            { id: "float", label: "Float", icon: "float", spec: { widget: "floating", label: "FLOAT", action: { type: "hyprctl", args: ["dispatch", "hl.dsp.window.float({ action = 'toggle' })"] } } },
            { id: "full", label: "Fullscreen", icon: "fullscreen", spec: { widget: "fullscreen", label: "FULL", action: { type: "hyprctl", args: ["dispatch", "hl.dsp.window.fullscreen({ mode = 'fullscreen', action = 'toggle' })"] } } },
            { id: "split", label: "分割反転", icon: "split", spec: { icon: "split", label: "SPLIT", action: { type: "hyprctl", args: ["dispatch", "hl.dsp.layout('togglesplit')"] } } },
            { id: "close", label: "閉じる", icon: "close", spec: { icon: "close", label: "CLOSE", danger: true, action: { type: "hyprctl", args: ["dispatch", "hl.dsp.window.close()"] } } }
        ],
        "media": [
            { id: "prev", label: "前の曲", icon: "prev", spec: { icon: "prev", label: "PREV", action: { type: "mpris", method: "Previous" } } },
            { id: "play", label: "再生 / 停止", icon: "play", spec: { widget: "media_play", action: { type: "mpris", method: "PlayPause" } } },
            { id: "next", label: "次の曲", icon: "next", spec: { icon: "next", label: "NEXT", action: { type: "mpris", method: "Next" } } },
            { id: "voldn", label: "音量 −", icon: "vol_down", spec: { icon: "vol_down", label: "VOL -", action: { type: "shell", cmd: "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-" } } },
            { id: "vol", label: "音量 / ミュート", icon: "vol_mute", spec: { widget: "volume", action: { type: "shell", cmd: "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle" } } },
            { id: "volup", label: "音量 ＋", icon: "vol_up", spec: { icon: "vol_up", label: "VOL +", action: { type: "shell", cmd: "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+" } } },
            { id: "mic", label: "マイク", icon: "mic", spec: { widget: "mic", action: { type: "shell", cmd: "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle" } } },
            { id: "kitty", label: "Kitty", icon: "terminal", spec: { icon: "terminal", label: "KITTY", action: { type: "hyprctl", args: ["dispatch", "hl.dsp.exec_cmd('kitty')"] } } },
            { id: "files", label: "Dolphin", icon: "folder", spec: { icon: "folder", label: "FILES", action: { type: "hyprctl", args: ["dispatch", "hl.dsp.exec_cmd('dolphin')"] } } }
        ],
        "system": [
            { id: "cpu", label: "CPU %", icon: "settings", spec: { widget: "cpu", action: { type: "qs_ipc", target: "settings", method: "togglePage", args: [4] } } },
            { id: "ram", label: "RAM %", icon: "settings", spec: { widget: "ram", action: { type: "qs_ipc", target: "settings", method: "togglePage", args: [4] } } },
            { id: "ai", label: "AI クォータ", icon: "ai", spec: { widget: "ai_quota", action: { type: "ai_cycle" } } },
            { id: "about", label: "設定 About", icon: "settings", spec: { icon: "settings", label: "ABOUT", action: { type: "qs_ipc", target: "settings", method: "togglePage", args: [4] } } },
            { id: "p_auto", label: "色: AUTO", icon: "palette", spec: { widget: "palette_preset", preset: "auto", label: "AUTO", action: { type: "qs_ipc", target: "palette", method: "select", args: ["auto"] } } },
            { id: "p_pink", label: "色: PINK", icon: "palette", spec: { widget: "palette_preset", preset: "pink", label: "PINK", accent: "#ffb0ca", action: { type: "qs_ipc", target: "palette", method: "select", args: ["pink"] } } },
            { id: "p_blue", label: "色: BLUE", icon: "palette", spec: { widget: "palette_preset", preset: "blue", label: "BLUE", accent: "#a9c7ff", action: { type: "qs_ipc", target: "palette", method: "select", args: ["blue"] } } },
            { id: "p_green", label: "色: GREEN", icon: "palette", spec: { widget: "palette_preset", preset: "green", label: "GREEN", accent: "#a6d0a0", action: { type: "qs_ipc", target: "palette", method: "select", args: ["green"] } } },
            { id: "dimdn", label: "輝度 −", icon: "sun_down", spec: { icon: "sun_down", label: "DIM -", action: { type: "brightness", delta: -15 } } },
            { id: "dimup", label: "輝度 ＋", icon: "sun_up", spec: { icon: "sun_up", label: "DIM +", action: { type: "brightness", delta: 15 } } },
            { id: "pprev", label: "前ページ", icon: "arrow_left", spec: { widget: "page_prev", label: "PREV", action: { type: "page_prev" }, long_action: { type: "page_set", page: 0 } } },
            { id: "pnext", label: "次ページ", icon: "arrow_right", spec: { widget: "page_next", label: "NEXT", action: { type: "page_next" }, long_action: { type: "page_set", page: 0 } } }
        ]
    })

    function currentPages() {
        return (configData && configData.pages) ? configData.pages : [];
    }

    function currentKeys() {
        const pages = currentPages();
        if (currentPageIdx < 0 || currentPageIdx >= pages.length) return [];
        return pages[currentPageIdx].keys || [];
    }

    function selectedSpec() {
        const ks = currentKeys();
        return (selectedKeyIdx < ks.length && ks[selectedKeyIdx]) ? ks[selectedKeyIdx] : {};
    }

    function iconForSpec(spec) {
        if (!spec || Object.keys(spec).length === 0) return "";
        if (spec.icon && symbolicMap[spec.icon]) return symbolicMap[spec.icon];
        if (spec.widget === "screenshot") return symbolicMap["camera"];
        if (spec.widget === "record") return symbolicMap["record"];
        if (spec.widget === "clock") return symbolicMap["clock"];
        if (spec.widget === "volume") return symbolicMap["vol_up"];
        if (spec.widget === "mic") return symbolicMap["mic"];
        if (spec.widget === "media_play") return symbolicMap["play"];
        if (spec.widget === "floating") return symbolicMap["float"];
        if (spec.widget === "fullscreen") return symbolicMap["fullscreen"];
        if (spec.widget === "scratchpad") return symbolicMap["scratchpad"];
        if (spec.widget === "palette_preset" || spec.widget === "palette_cycle") return symbolicMap["palette"];
        if (spec.widget === "ai_quota") return symbolicMap["ai"];
        if (spec.widget === "page_prev") return symbolicMap["arrow_left"];
        if (spec.widget === "page_next") return symbolicMap["arrow_right"];
        return "";
    }

    function bigTextForSpec(spec) {
        if (!spec || Object.keys(spec).length === 0) return "";
        if (spec.widget === "workspace") return String(spec.workspace || 1);
        if (spec.widget === "cpu") return "CPU";
        if (spec.widget === "ram") return "RAM";
        return "";
    }

    function keyLabel(spec) {
        if (!spec || Object.keys(spec).length === 0) return "";
        if (spec.widget === "workspace") return "WS " + (spec.workspace || 1);
        if (spec.widget === "clock") return "CLOCK";
        if (spec.widget === "volume") return "VOL";
        if (spec.widget === "mic") return "MIC";
        if (spec.widget === "media_play") return "PLAY";
        if (spec.widget === "cpu") return "CPU";
        if (spec.widget === "ram") return "RAM";
        if (spec.widget === "ai_quota") return "AI";
        return spec.label || (spec.widget ? spec.widget.toUpperCase() : "");
    }

    function presetMatchesSelected(presetSpec) {
        const cur = selectedSpec();
        if (!cur || !presetSpec) return false;
        if (presetSpec.widget && cur.widget === presetSpec.widget) {
            if (presetSpec.widget === "workspace") return Number(cur.workspace) === Number(presetSpec.workspace);
            if (presetSpec.widget === "palette_preset") return cur.preset === presetSpec.preset;
            return true;
        }
        if (presetSpec.action && cur.action && presetSpec.action.type === cur.action.type) {
            return JSON.stringify(presetSpec.action) === JSON.stringify(cur.action);
        }
        return false;
    }

    function loadKeyIntoForm() {
        const spec = selectedSpec();
        editLabel = spec.label || "";
        editIcon = spec.icon || "terminal";
        editDanger = !!spec.danger;
        editWorkspace = Number(spec.workspace || 1);

        if (spec.widget === "workspace") {
            editKind = "workspace";
            editCommand = "";
        } else if (spec.widget === "page_next" || spec.widget === "page_prev") {
            editKind = "page";
            editCommand = spec.widget;
        } else if (spec.action && spec.action.type === "shell") {
            editKind = "shell";
            editCommand = spec.action.cmd || "";
        } else if (spec.action && spec.action.type === "hyprctl") {
            editKind = "shell";
            const args = spec.action.args || [];
            const raw = args.length >= 2 ? String(args[1]) : "";
            const m = raw.match(/hl\.dsp\.exec_cmd\(['"](.+)['"]\)/);
            editCommand = m ? m[1] : raw;
        } else {
            editKind = "shell";
            editCommand = "";
        }
    }

    function applyStatusJson(raw, fromSave) {
        try {
            const parsed = JSON.parse(raw);
            serviceActive = !!parsed.serviceActive;
            devicePath = parsed.devicePath || "";
            if (parsed.config) {
                configData = parsed.config;
                const pages = currentPages();
                if (currentPageIdx >= pages.length) currentPageIdx = Math.max(0, pages.length - 1);
                if (!brightnessSlider.pressed) brightnessSlider.value = Number(configData.brightness || 75);
                if (!fromSave) loadKeyIntoForm();
            }
            if (fromSave && !suppressToast) {
                savedFlash = true;
                savedTimer.restart();
            }
            suppressToast = false;
        } catch (e) {
            suppressToast = false;
        }
    }

    function cloneConfig() {
        return JSON.parse(JSON.stringify(configData || { brightness: 75, pages: [] }));
    }

    function saveConfigObj(obj, silent) {
        suppressToast = !!silent;
        saveProc.payload = JSON.stringify(obj);
        saveProc.running = true;
    }

    function switchPage(idx) {
        currentPageIdx = idx;
        selectedKeyIdx = 0;
        swapMode = false;
        editingPageName = false;
        loadKeyIntoForm();
        const cfg = cloneConfig();
        cfg.activePage = idx;
        saveConfigObj(cfg, true);
    }

    function renameCurrentPage(newName) {
        const trimmed = newName.trim();
        editingPageName = false;
        if (!trimmed) return;
        const cfg = cloneConfig();
        if (!cfg.pages || !cfg.pages[currentPageIdx]) return;
        cfg.pages[currentPageIdx].name = trimmed;
        saveConfigObj(cfg, false);
    }

    function addPage() {
        const cfg = cloneConfig();
        if (!cfg.pages) cfg.pages = [];
        const keys = [];
        for (let i = 0; i < 15; i++) keys.push({});
        keys[10] = { widget: "page_prev", label: "PREV", action: { type: "page_prev" }, long_action: { type: "page_set", page: 0 } };
        keys[14] = { widget: "page_next", label: "NEXT", action: { type: "page_next" }, long_action: { type: "page_set", page: 0 } };
        cfg.pages.push({ name: "PAGE " + (cfg.pages.length + 1), keys: keys });
        currentPageIdx = cfg.pages.length - 1;
        cfg.activePage = currentPageIdx;
        selectedKeyIdx = 0;
        saveConfigObj(cfg, false);
    }

    function deleteCurrentPage() {
        const cfg = cloneConfig();
        if (!cfg.pages || cfg.pages.length <= 1) return;
        cfg.pages.splice(currentPageIdx, 1);
        currentPageIdx = Math.max(0, currentPageIdx - 1);
        cfg.activePage = currentPageIdx;
        selectedKeyIdx = 0;
        editingPageName = false;
        saveConfigObj(cfg, false);
    }

    function swapKeys(a, b) {
        const cfg = cloneConfig();
        if (!cfg.pages || !cfg.pages[currentPageIdx]) return;
        const ks = cfg.pages[currentPageIdx].keys;
        while (ks.length < 15) ks.push({});
        const tmp = ks[a];
        ks[a] = ks[b];
        ks[b] = tmp;
        selectedKeyIdx = b;
        swapMode = false;
        saveConfigObj(cfg, false);
    }

    function applyPreset(presetSpec) {
        const cfg = cloneConfig();
        if (!cfg.pages || !cfg.pages[currentPageIdx]) return;
        while (cfg.pages[currentPageIdx].keys.length < 15) cfg.pages[currentPageIdx].keys.push({});
        cfg.pages[currentPageIdx].keys[selectedKeyIdx] = JSON.parse(JSON.stringify(presetSpec));
        configData = cfg;
        loadKeyIntoForm();
        saveConfigObj(cfg, false);
    }

    function saveCustomKey() {
        const cfg = cloneConfig();
        if (!cfg.pages || !cfg.pages[currentPageIdx]) return;
        while (cfg.pages[currentPageIdx].keys.length < 15) cfg.pages[currentPageIdx].keys.push({});

        let spec = {};
        if (editKind === "workspace") {
            const ws = Math.max(1, Math.min(10, parseInt(editWorkspace, 10) || 1));
            spec = {
                widget: "workspace",
                workspace: ws,
                label: editLabel.trim() || "WS",
                action: { type: "hyprctl", args: ["dispatch", "hl.dsp.focus({ workspace = " + ws + " })"] },
                long_action: { type: "hyprctl", args: ["dispatch", "hl.dsp.window.move({ workspace = " + ws + " })"] }
            };
        } else if (editKind === "shell") {
            const cmd = editCommand.trim();
            if (!cmd) return;
            spec = {
                icon: editIcon || "terminal",
                label: editLabel.trim() || cmd.split(/\s+/)[0].toUpperCase().slice(0, 7),
                action: cmd.startsWith("hl.dsp.")
                    ? { type: "hyprctl", args: ["dispatch", cmd] }
                    : { type: "hyprctl", args: ["dispatch", "hl.dsp.exec_cmd('" + cmd.replace(/'/g, "\\'") + "')"] }
            };
            if (editDanger) spec.danger = true;
        } else if (editKind === "page") {
            const isPrev = (editCommand === "page_prev");
            spec = {
                widget: isPrev ? "page_prev" : "page_next",
                label: editLabel.trim() || (isPrev ? "PREV" : "NEXT"),
                action: { type: isPrev ? "page_prev" : "page_next" },
                long_action: { type: "page_set", page: 0 }
            };
        }

        cfg.pages[currentPageIdx].keys[selectedKeyIdx] = spec;
        configData = cfg;
        saveConfigObj(cfg, false);
    }

    Component.onCompleted: statusProc.running = true

    Timer {
        id: savedTimer
        interval: 1400
        onTriggered: panel.savedFlash = false
    }

    Timer {
        id: brightnessDebounce
        interval: 100
        onTriggered: {
            const cfg = panel.cloneConfig();
            cfg.brightness = Math.round(brightnessSlider.value);
            panel.saveConfigObj(cfg, true);
        }
    }

    Process {
        id: statusProc
        command: ["python3", panel.ctlScript, "status"]
        stdout: StdioCollector { onStreamFinished: panel.applyStatusJson(text, false) }
    }

    Process {
        id: saveProc
        property string payload: "{}"
        command: ["python3", panel.ctlScript, "save-arg", payload]
        stdout: StdioCollector { onStreamFinished: panel.applyStatusJson(text, true) }
    }

    Process {
        id: serviceProc
        property string action: "restart"
        command: ["python3", panel.ctlScript, "service", action]
        stdout: StdioCollector { onStreamFinished: panel.applyStatusJson(text, false) }
    }

    ColumnLayout {
        width: panel.availableWidth
        spacing: 9

        // ── 1. Slim Device + Brightness Strip ──
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: topBarCol.implicitHeight + 18
            radius: 18
            color: LivePalette.color.surfaceContainer

            ColumnLayout {
                id: topBarCol
                anchors { fill: parent; margins: 9 }
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 7

                    Rectangle {
                        Layout.preferredWidth: 8
                        Layout.preferredHeight: 8
                        radius: 4
                        color: (panel.serviceActive && panel.devicePath) ? LivePalette.color.primary : LivePalette.color.outlineVariant
                    }

                    Text {
                        Layout.fillWidth: true
                        text: panel.devicePath ? (panel.serviceActive ? "MK.2 接続中" : "MK.2 停止中") : "MK.2 未接続"
                        font.family: Theme.font.ui
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        color: LivePalette.color.onSurface
                    }

                    // Power toggle icon button
                    Rectangle {
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        radius: pwrMouse.pressed ? 9 : 14
                        color: panel.serviceActive ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainerHigh
                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack } }
                        SymbolIcon {
                            anchors.centerIn: parent
                            implicitWidth: 14; implicitHeight: 14
                            iconName: panel.serviceActive ? "media-playback-stop-symbolic" : "media-playback-start-symbolic"
                            tint: panel.serviceActive ? LivePalette.color.primary : LivePalette.color.onSurface
                        }
                        MouseArea {
                            id: pwrMouse
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                serviceProc.action = panel.serviceActive ? "stop" : "start";
                                serviceProc.running = true;
                            }
                        }
                    }

                    // Restart icon button
                    Rectangle {
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        radius: rstMouse.pressed ? 9 : 14
                        color: LivePalette.color.surfaceContainerHigh
                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack } }
                        SymbolIcon {
                            anchors.centerIn: parent
                            implicitWidth: 14; implicitHeight: 14
                            iconName: "view-refresh-symbolic"
                            tint: LivePalette.color.onSurface
                        }
                        MouseArea {
                            id: rstMouse
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                serviceProc.action = "restart";
                                serviceProc.running = true;
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    SymbolIcon {
                        implicitWidth: 15; implicitHeight: 15
                        iconName: "display-brightness-symbolic"
                        tint: LivePalette.color.onSurfaceVariant
                    }
                    BarSlider {
                        id: brightnessSlider
                        Layout.fillWidth: true
                        from: 10
                        to: 100
                        stepSize: 5
                        value: 75
                        onMoved: brightnessDebounce.restart()
                    }
                    Text {
                        text: Math.round(brightnessSlider.value) + "%"
                        font.family: Theme.font.mono
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        color: LivePalette.color.primary
                        Layout.preferredWidth: 34
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }
        }

        // ── 2. 5x3 Interactive Deck + Page Bar ──
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: deckCol.implicitHeight + 18
            radius: 20
            color: LivePalette.color.surfaceContainer

            ColumnLayout {
                id: deckCol
                anchors { fill: parent; margins: 9 }
                spacing: 8

                // Page Tabs + Add / Delete
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    Flow {
                        Layout.fillWidth: true
                        spacing: 5
                        Repeater {
                            model: panel.currentPages()
                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                readonly property bool active: index === panel.currentPageIdx
                                implicitWidth: pTxt.implicitWidth + 16
                                implicitHeight: 26
                                radius: active ? 13 : 11
                                color: active ? LivePalette.color.primary : LivePalette.color.surfaceContainerHigh
                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                Text {
                                    id: pTxt
                                    anchors.centerIn: parent
                                    text: (index + 1) + ". " + (modelData.name || "").split(" ")[0]
                                    font.family: Theme.font.ui
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: active ? LivePalette.color.onPrimary : LivePalette.color.onSurface
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (active) panel.editingPageName = !panel.editingPageName;
                                        else panel.switchPage(index);
                                    }
                                }
                            }
                        }

                        // Add Page
                        Rectangle {
                            implicitWidth: 26; implicitHeight: 26; radius: 13
                            color: LivePalette.color.surfaceContainerHigh
                            SymbolIcon {
                                anchors.centerIn: parent
                                implicitWidth: 13; implicitHeight: 13
                                iconName: "list-add-symbolic"
                                tint: LivePalette.color.primary
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: panel.addPage()
                            }
                        }
                    }

                    // Delete Page (only when >1 page)
                    Rectangle {
                        visible: panel.currentPages().length > 1
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        radius: 13
                        color: LivePalette.color.surfaceContainerHigh
                        SymbolIcon {
                            anchors.centerIn: parent
                            implicitWidth: 13; implicitHeight: 13
                            iconName: "user-trash-symbolic"
                            tint: "#f2b8b5"
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: panel.deleteCurrentPage()
                        }
                    }
                }

                // Inline Page Rename Field (shown when tapping active page tab)
                RowLayout {
                    visible: panel.editingPageName
                    Layout.fillWidth: true
                    spacing: 6
                    TextField {
                        id: pageNameField
                        Layout.fillWidth: true
                        text: (panel.currentPages()[panel.currentPageIdx] || {}).name || ""
                        placeholderText: "ページ名を変更して Enter"
                        font.family: Theme.font.ui
                        font.pixelSize: 11
                        color: LivePalette.color.onSurface
                        onAccepted: panel.renameCurrentPage(text)
                        background: Rectangle {
                            radius: 10
                            color: LivePalette.color.surface
                            border.width: 1.5
                            border.color: LivePalette.color.primary
                        }
                    }
                    Rectangle {
                        implicitWidth: 44; implicitHeight: 28; radius: 10
                        color: LivePalette.color.primary
                        Text {
                            anchors.centerIn: parent
                            text: "OK"
                            font.family: Theme.font.ui
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: LivePalette.color.onPrimary
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: panel.renameCurrentPage(pageNameField.text)
                        }
                    }
                }

                // Matte 5x3 Stream Deck Bezel
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: keyGrid.implicitHeight + 14
                    radius: 16
                    color: LivePalette.color.surface

                    GridLayout {
                        id: keyGrid
                        anchors { fill: parent; margins: 7 }
                        columns: 5
                        rowSpacing: 5
                        columnSpacing: 5

                        Repeater {
                            model: 15
                            delegate: Rectangle {
                                required property int index
                                readonly property var spec: {
                                    const ks = panel.currentKeys();
                                    return (index < ks.length && ks[index]) ? ks[index] : {};
                                }
                                readonly property bool selected: index === panel.selectedKeyIdx
                                readonly property bool isEmpty: !spec || Object.keys(spec).length === 0
                                readonly property string symIcon: panel.iconForSpec(spec)
                                readonly property string bigTxt: panel.bigTextForSpec(spec)

                                Layout.fillWidth: true
                                implicitHeight: 50
                                radius: keyMouse.pressed ? 8 : (selected ? 14 : 11)
                                scale: keyMouse.pressed ? 0.92 : (keyMouse.containsMouse ? 1.03 : 1.0)
                                color: selected
                                    ? LivePalette.color.primaryContainer
                                    : (isEmpty ? LivePalette.color.surface : LivePalette.color.surfaceContainerHigh)
                                border.width: selected ? 2 : 1
                                border.color: selected
                                    ? LivePalette.color.primary
                                    : (spec.accent ? spec.accent : (spec.danger ? "#f2b8b5" : LivePalette.color.outlineVariant))

                                Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack } }
                                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack } }
                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                                ColumnLayout {
                                    anchors { fill: parent; margins: 4 }
                                    spacing: 1

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        SymbolIcon {
                                            visible: symIcon.length > 0 && bigTxt.length === 0
                                            anchors.centerIn: parent
                                            implicitWidth: 17; implicitHeight: 17
                                            iconName: symIcon
                                            tint: selected
                                                ? LivePalette.color.primary
                                                : (spec.danger ? "#f2b8b5" : (spec.accent || LivePalette.color.primary))
                                        }

                                        Text {
                                            visible: bigTxt.length > 0 || (isEmpty && symIcon.length === 0)
                                            anchors.centerIn: parent
                                            text: isEmpty ? "·" : bigTxt
                                            font.family: Theme.font.display
                                            font.pixelSize: bigTxt.length > 2 ? 11 : 16
                                            color: selected
                                                ? LivePalette.color.primary
                                                : (isEmpty ? LivePalette.color.outlineVariant : LivePalette.color.primary)
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        visible: !isEmpty
                                        text: panel.keyLabel(spec)
                                        font.family: Theme.font.ui
                                        font.pixelSize: 9
                                        font.weight: Font.DemiBold
                                        color: selected ? LivePalette.color.onSurface : LivePalette.color.onSurfaceVariant
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: keyMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (panel.swapMode && index !== panel.selectedKeyIdx) {
                                            panel.swapKeys(panel.selectedKeyIdx, index);
                                        } else {
                                            panel.selectedKeyIdx = index;
                                            panel.loadKeyIntoForm();
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── 3. Key Editor Card ──
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: edCol.implicitHeight + 18
            radius: 20
            color: LivePalette.color.surfaceContainer

            ColumnLayout {
                id: edCol
                anchors { fill: parent; margins: 9 }
                spacing: 8

                // Selected Key Header + Swap + Clear + Inline Saved Pill
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: "キー " + (panel.selectedKeyIdx + 1)
                        font.family: Theme.font.ui
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: LivePalette.color.onSurface
                    }

                    Rectangle {
                        visible: panel.savedFlash
                        implicitWidth: svTxt.implicitWidth + 12
                        implicitHeight: 20
                        radius: 10
                        color: LivePalette.color.primaryContainer
                        Text {
                            id: svTxt
                            anchors.centerIn: parent
                            text: "反映済み"
                            font.family: Theme.font.ui
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            color: LivePalette.color.primary
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Swap Toggle Button
                    Rectangle {
                        implicitWidth: swRow.implicitWidth + 14
                        implicitHeight: 26
                        radius: 13
                        color: panel.swapMode ? LivePalette.color.primary : LivePalette.color.surfaceContainerHigh
                        RowLayout {
                            id: swRow
                            anchors.centerIn: parent
                            spacing: 4
                            SymbolIcon {
                                implicitWidth: 12; implicitHeight: 12
                                iconName: "object-flip-horizontal-symbolic"
                                tint: panel.swapMode ? LivePalette.color.onPrimary : LivePalette.color.onSurfaceVariant
                            }
                            Text {
                                text: panel.swapMode ? "入替先を選択" : "入替"
                                font.family: Theme.font.ui
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                color: panel.swapMode ? LivePalette.color.onPrimary : LivePalette.color.onSurface
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: panel.swapMode = !panel.swapMode
                        }
                    }

                    // Direct Clear Key Button
                    Rectangle {
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        radius: 13
                        color: LivePalette.color.surfaceContainerHigh
                        SymbolIcon {
                            anchors.centerIn: parent
                            implicitWidth: 13; implicitHeight: 13
                            iconName: "edit-clear-symbolic"
                            tint: "#f2b8b5"
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: panel.applyPreset({})
                        }
                    }
                }

                // Segmented Mode Toggle (プリセット | カスタム)
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 32
                    radius: 16
                    color: LivePalette.color.surface

                    RowLayout {
                        anchors { fill: parent; margins: 3 }
                        spacing: 3

                        Repeater {
                            model: [
                                { id: "preset", label: "プリセットから選ぶ" },
                                { id: "custom", label: "カスタム設定" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool active: panel.editorTab === modelData.id
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 13
                                color: active ? LivePalette.color.primary : "transparent"
                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    font.family: Theme.font.ui
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: active ? LivePalette.color.onPrimary : LivePalette.color.onSurfaceVariant
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: panel.editorTab = modelData.id
                                }
                            }
                        }
                    }
                }

                // ── TAB A: Categorized 1-Tap Presets with Icons & Active Highlight ──
                ColumnLayout {
                    visible: panel.editorTab === "preset"
                    Layout.fillWidth: true
                    spacing: 7

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        Repeater {
                            model: [
                                { id: "hade", label: "HaDE" },
                                { id: "window", label: "Window" },
                                { id: "media", label: "Media" },
                                { id: "system", label: "System" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool active: panel.presetCat === modelData.id
                                Layout.fillWidth: true
                                implicitHeight: 26
                                radius: 13
                                color: active ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainerHigh
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    font.family: Theme.font.ui
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: active ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: panel.presetCat = modelData.id
                                }
                            }
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        rowSpacing: 6
                        columnSpacing: 6

                        Repeater {
                            model: panel.presetGroups[panel.presetCat] || []
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool isCurrent: panel.presetMatchesSelected(modelData.spec)
                                Layout.fillWidth: true
                                implicitHeight: 38
                                radius: pMouse.pressed ? 10 : (isCurrent ? 18 : 13)
                                scale: pMouse.pressed ? 0.95 : 1.0
                                color: isCurrent
                                    ? LivePalette.color.primaryContainer
                                    : (pMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surface)
                                border.width: isCurrent ? 1.5 : 1
                                border.color: isCurrent ? LivePalette.color.primary : LivePalette.color.outlineVariant

                                Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack } }
                                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack } }

                                RowLayout {
                                    anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                    spacing: 8
                                    SymbolIcon {
                                        implicitWidth: 15; implicitHeight: 15
                                        iconName: panel.symbolicMap[modelData.icon] || "starred-symbolic"
                                        tint: isCurrent ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.label
                                        font.family: Theme.font.ui
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: isCurrent ? LivePalette.color.primary : LivePalette.color.onSurface
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: pMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: panel.applyPreset(modelData.spec)
                                }
                            }
                        }
                    }
                }

                // ── TAB B: Clean Custom Key Form ──
                ColumnLayout {
                    visible: panel.editorTab === "custom"
                    Layout.fillWidth: true
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        Repeater {
                            model: [
                                { id: "shell", label: "アプリ / コマンド" },
                                { id: "workspace", label: "WS" },
                                { id: "page", label: "ページ送り" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool active: panel.editKind === modelData.id
                                Layout.fillWidth: true
                                implicitHeight: 28
                                radius: 14
                                color: active ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainerHigh
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    font.family: Theme.font.ui
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: active ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: panel.editKind = modelData.id
                                }
                            }
                        }
                    }

                    TextField {
                        Layout.fillWidth: true
                        text: panel.editLabel
                        placeholderText: "表示名（例: BRAVE）"
                        font.family: Theme.font.ui
                        font.pixelSize: 12
                        color: LivePalette.color.onSurface
                        placeholderTextColor: LivePalette.color.onSurfaceVariant
                        onTextEdited: panel.editLabel = text
                        onAccepted: panel.saveCustomKey()
                        background: Rectangle {
                            radius: 12
                            color: LivePalette.color.surface
                            border.width: parent.activeFocus ? 1.5 : 1
                            border.color: parent.activeFocus ? LivePalette.color.primary : LivePalette.color.outlineVariant
                        }
                    }

                    TextField {
                        visible: panel.editKind === "shell"
                        Layout.fillWidth: true
                        text: panel.editCommand
                        placeholderText: "起動コマンド（例: brave / vesktop / kitty）"
                        font.family: Theme.font.mono
                        font.pixelSize: 11
                        color: LivePalette.color.onSurface
                        placeholderTextColor: LivePalette.color.onSurfaceVariant
                        onTextEdited: panel.editCommand = text
                        onAccepted: panel.saveCustomKey()
                        background: Rectangle {
                            radius: 12
                            color: LivePalette.color.surface
                            border.width: parent.activeFocus ? 1.5 : 1
                            border.color: parent.activeFocus ? LivePalette.color.primary : LivePalette.color.outlineVariant
                        }
                    }

                    RowLayout {
                        visible: panel.editKind === "workspace"
                        Layout.fillWidth: true
                        spacing: 4
                        Repeater {
                            model: 10
                            delegate: Rectangle {
                                required property int index
                                readonly property int wsNum: index + 1
                                readonly property bool active: panel.editWorkspace === wsNum
                                Layout.fillWidth: true
                                implicitHeight: 28
                                radius: 10
                                color: active ? LivePalette.color.primary : LivePalette.color.surfaceContainerHigh
                                Text {
                                    anchors.centerIn: parent
                                    text: String(wsNum)
                                    font.family: Theme.font.mono
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: active ? LivePalette.color.onPrimary : LivePalette.color.onSurface
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: panel.editWorkspace = wsNum
                                }
                            }
                        }
                    }

                    RowLayout {
                        visible: panel.editKind === "page"
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: [
                                { id: "page_prev", label: "前のページ" },
                                { id: "page_next", label: "次のページ" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool active: panel.editCommand === modelData.id
                                Layout.fillWidth: true
                                implicitHeight: 30
                                radius: 12
                                color: active ? LivePalette.color.primary : LivePalette.color.surfaceContainerHigh
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    font.family: Theme.font.ui
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: active ? LivePalette.color.onPrimary : LivePalette.color.onSurface
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: panel.editCommand = modelData.id
                                }
                            }
                        }
                    }

                    // Real SymbolIcon Picker (zero tofu)
                    Flow {
                        visible: panel.editKind === "shell"
                        Layout.fillWidth: true
                        spacing: 5
                        Repeater {
                            model: panel.customIcons
                            delegate: Rectangle {
                                required property string modelData
                                readonly property bool active: panel.editIcon === modelData
                                implicitWidth: 32; implicitHeight: 30; radius: 10
                                color: active ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainerHigh
                                border.width: active ? 1.5 : 0
                                border.color: LivePalette.color.primary
                                SymbolIcon {
                                    anchors.centerIn: parent
                                    implicitWidth: 15; implicitHeight: 15
                                    iconName: panel.symbolicMap[modelData] || "starred-symbolic"
                                    tint: active ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: panel.editIcon = modelData
                                }
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 36
                        radius: saveBtnMouse.pressed ? 12 : 18
                        color: LivePalette.color.primary
                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack } }
                        Text {
                            anchors.centerIn: parent
                            text: "保存"
                            font.family: Theme.font.ui
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: LivePalette.color.onPrimary
                        }
                        MouseArea {
                            id: saveBtnMouse
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: panel.saveCustomKey()
                        }
                    }
                }
            }
        }

        Item { implicitHeight: 6 }
    }
}
