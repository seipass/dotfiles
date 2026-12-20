import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "Theme.js" as Theme

Scope {
    id: root
    property var shellState

    property bool active: false
    property string mode: "screenshot" // "screenshot" | "record" | "quicksave" | "ocr" | "translate" | "search"
    property string activeMonitor: ""
    property var monitors: []
    property var windows: []
    property string sessionToken: ""
    property bool hasTesseract: false
    property bool hasYomitoku: false
    readonly property bool hasOcr: hasYomitoku || hasTesseract
    property string ocrEngine: "yomitoku" // "yomitoku" | "tesseract" 

    // Shared active selection in local monitor coordinates
    property bool hasSelection: false
    property real selX: 0
    property real selY: 0
    property real selW: 0
    property real selH: 0

    // Annotation state
    property string tool: "select" // "select" | "pen" | "highlight" | "arrow" | "rect" | "redact" | "text"
    property color strokeColor: LivePalette.color.primary
    property real strokeWidth: 3.5
    property var strokes: []
    property var redactRects: []
    property var currentStroke: null
    property bool exporting: false

    // Record options
    property string recordAudio: "none" // "none" | "system" | "mic" | "both"
    property int recordFps: 60
    property bool recordCursor: true

    // Live recording state (exposed to shell / top bar)
    property bool recordingActive: recordProcess.running
    property int recordingSeconds: 0
    property string currentRecordPath: ""
    property bool pendingStopByUser: false

    property string snipShape: "rect" // "rect" | "window" | "full"

    readonly property var accentPalette: [
        "#60cdff",
        "#ff5252",
        "#fce100",
        "#6ccb5f",
        "#ffffff"
    ]

    function open(requestedMode) {
        if (recordingActive && requestedMode === "record") {
            stopRecording();
            return;
        }
        if (active || prepProc.running) return;
        mode = requestedMode || "screenshot";
        snipShape = "rect";
        hasSelection = false;
        selX = 0; selY = 0; selW = 0; selH = 0;
        strokes = [];
        redactRects = [];
        currentStroke = null;
        tool = "select";
        strokeColor = "#ff5252";
        prepProc.freeze = (mode !== "record");
        prepProc.running = true;
    }

    property string pendingReopenMode: ""

    Timer {
        id: reopenTimer
        interval: 90
        repeat: false
        onTriggered: {
            const nextMode = root.pendingReopenMode;
            root.pendingReopenMode = "";
            if (nextMode) root.open(nextMode);
        }
    }

    function toggleMode(requestedMode) {
        if (requestedMode === "record" && recordingActive) {
            stopRecording();
            return;
        }
        if (active) {
            const sameMode = (mode === requestedMode);
            closeOverlay();
            if (!sameMode) {
                pendingReopenMode = requestedMode;
                reopenTimer.restart();
            }
            return;
        }
        open(requestedMode);
    }

    function toggleRecord() {
        toggleMode("record");
    }

    function toggleScreenshot() {
        toggleMode("screenshot");
    }

    function closeOverlay() {
        if (!active) return;
        const tokenToClean = root.sessionToken;
        active = false;
        hasSelection = false;
        strokes = [];
        redactRects = [];
        currentStroke = null;
        monitors = [];
        windows = [];
        sessionToken = "";
        const script = Quickshell.env("HOME") + "/.config/quickshell/main/capture-helper.py";
        cleanupProc.command = tokenToClean
            ? ["python3", script, "cleanup", tokenToClean]
            : ["python3", script, "cleanup"];
        cleanupProc.running = true;
    }

    function stopRecording() {
        if (!recordProcess.running) return;
        pendingStopByUser = true;
        recordProcess.signal(2); // SIGINT -> clean MP4 moov flush
    }

    function switchMode(nextMode) {
        if (mode === nextMode) return;
        mode = nextMode;
        if (nextMode === "record") {
            tool = "select";
            strokes = [];
            redactRects = [];
            currentStroke = null;
        } else if (nextMode === "screenshot") {
            const hadFreeze = monitors.some(m => !!m.freezePath);
            if (!hadFreeze && !prepProc.running) {
                active = false;
                prepProc.freeze = true;
                prepProc.running = true;
            }
        }
    }

    function startRecording(monObj, useRegion) {
        if (!monObj) return;
        const ts = Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH-mm-ss");
        const recDir = Quickshell.env("HOME") + "/Videos/Recordings";
        const outFile = recDir + "/Recording_" + ts + ".mp4";
        const bin = Quickshell.env("HOME") + "/.config/quickshell/main/hade-screenrec";
        const args = [
            "sh", "-c",
            "mkdir -p \"$1\" && shift && exec \"$@\"",
            "_", recDir, bin,
            "--fps", String(root.recordFps),
            "--cursor", root.recordCursor ? "1" : "0",
            "--audio", root.recordAudio
        ];
        if (useRegion && root.hasSelection && root.selW >= 16 && root.selH >= 16) {
            const gx = Math.round(monObj.x + root.selX);
            const gy = Math.round(monObj.y + root.selY);
            const gw = Math.max(16, Math.round(root.selW) & ~1);
            const gh = Math.max(16, Math.round(root.selH) & ~1);
            args.push("--region", gx + "," + gy + "," + gw + "," + gh);
        } else {
            args.push("--output", monObj.name);
        }
        args.push("--out", outFile);

        root.currentRecordPath = outFile;
        root.recordingSeconds = 0;
        root.pendingStopByUser = false;
        closeOverlay();
        recordProcess.command = args;
        recordProcess.running = true;
    }

    function undoAnnotation() {
        if (strokes.length > 0) {
            const last = strokes[strokes.length - 1];
            strokes = strokes.slice(0, -1);
            if (last.kind === "redact" && redactRects.length > 0)
                redactRects = redactRects.slice(0, -1);
        }
    }

    function clearAnnotations() {
        strokes = [];
        redactRects = [];
    }

    Process {
        id: prepProc
        property bool freeze: true
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/capture-helper.py", freeze ? "prepare" : "layout"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const info = JSON.parse(this.text.trim());
                    root.monitors = info.monitors || [];
                    root.windows = info.windows || [];
                    root.sessionToken = info.sessionToken || "";
                    root.activeMonitor = info.focusedMonitor || (root.monitors.length ? root.monitors[0].name : "");
                    root.hasTesseract = !!info.hasTesseract;
                    root.hasYomitoku = !!info.hasYomitoku;
                    if (!root.hasYomitoku && root.ocrEngine === "yomitoku") root.ocrEngine = "tesseract";
                    if (!root.hasTesseract && root.ocrEngine === "tesseract" && root.hasYomitoku) root.ocrEngine = "yomitoku";
                    root.active = root.monitors.length > 0;
                } catch (e) {
                    console.warn("Capture prep failed:", e);
                    root.active = false;
                }
            }
        }
    }

    Process {
        id: cleanupProc
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/capture-helper.py", "cleanup"]
    }

    Process {
        id: finalizeProc
        property bool wantSave: false
        property bool wantCopy: false
        property string notifyTitle: ""
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(this.text.trim());
                    if (finalizeProc.wantCopy && res.clipboardPath && root.shellState) {
                        root.shellState.copyClipboardEntry({
                            type: "image",
                            id: res.digest || "",
                            path: res.clipboardPath,
                            mime: "image/png",
                            width: res.width || 0,
                            height: res.height || 0,
                            size: res.size || 0
                        });
                    }
                    if (res.ocrText && finalizeProc.wantCopy && root.shellState) {
                        root.shellState.copyToClipboard(res.ocrText);
                    }
                    if (!res.error && root.shellState && root.shellState.shelfAutoAddCapture) {
                        const shelfShotPath = res.savedPath || (finalizeProc.wantCopy ? res.clipboardPath : "");
                        if (shelfShotPath) {
                            root.shellState.addShelfFilePath(shelfShotPath, "image/png");
                            root.shellState.shelfActivity("スクショを Drop Shelf に追加しました");
                        }
                    }
                    if (res.error) {
                        Quickshell.execDetached(["notify-send", "Snipping Tool", res.error]);
                    } else if (res.savedPath && finalizeProc.wantCopy) {
                        Quickshell.execDetached(["notify-send", "切り取り領域をコピーして保存しました", res.savedPath]);
                    } else if (res.savedPath) {
                        Quickshell.execDetached(["notify-send", "スクリーンショットを保存しました", res.savedPath]);
                    } else if (finalizeProc.wantCopy && res.clipboardPath) {
                        Quickshell.execDetached(["notify-send", "切り取り領域をクリップボードにコピーしました", "貼り付けるか、Win + V で履歴を確認できます。"]);
                    }
                } catch (e) {
                    console.warn("Capture finalize failed:", e);
                }
            }
        }
    }

    Process {
        id: recordProcess
        stderr: StdioCollector {
            onStreamFinished: if (this.text.trim()) console.warn("hade-screenrec:", this.text.trim())
        }
        onExited: function(exitCode) {
            const path = root.currentRecordPath;
            const dur = root.recordingSeconds;
            const mins = Math.floor(dur / 60);
            const secs = String(dur % 60).padStart(2, "0");
            if (exitCode === 0 || root.pendingStopByUser) {
                Quickshell.execDetached(["notify-send", "画面録画を保存しました (" + mins + ":" + secs + ")", path]);
                if (path && root.shellState && root.shellState.shelfAutoAddCapture) {
                    root.shellState.addShelfFilePath(path, "video/mp4");
                    root.shellState.shelfActivity("録画をファイル置き場に追加しました");
                }
            } else {
                Quickshell.execDetached(["notify-send", "録画に失敗しました", "画面録画を開始または終了できませんでした。"]);
            }
            root.pendingStopByUser = false;
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.recordingActive
        onTriggered: root.recordingSeconds++
    }

    IpcHandler {
        target: "capture"
        function status(): string { return (root.active ? root.mode : "") + "|" + (root.recordingActive ? "1" : "0"); }
        function screenshot(): void { root.open("screenshot"); }
        function toggleScreenshot(): void { root.toggleScreenshot(); }
        function record(): void { root.open("record"); }
        function toggleRecord(): void { root.toggleRecord(); }
        function quicksave(): void { root.open("quicksave"); }
        function ocr(): void { root.open("ocr"); }
        function translate(): void { root.open("translate"); }
        function imageSearch(): void { root.open("search"); }
        function close(): void { root.closeOverlay(); }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: overlayWin
            required property var modelData
            screen: modelData

            readonly property string monName: modelData ? modelData.name : ""
            readonly property var monInfo: root.monitors.find(m => m.name === monName) || null
            readonly property var monWindows: root.windows.filter(w => w.monitor === monName)
            readonly property bool isCurrentMonitor: root.activeMonitor === monName
            readonly property bool showSel: root.hasSelection && isCurrentMonitor && root.selW >= 4 && root.selH >= 4

            property string dragAction: "" // "draw" | "move" | "tl" | "tr" | "bl" | "br" | "annot"
            property real dragStartX: 0
            property real dragStartY: 0
            property real initSelX: 0
            property real initSelY: 0
            property real initSelW: 0
            property real initSelH: 0
            property bool movedEnough: false
            property var hoveredWin: null
            property bool textPromptOpen: false
            property real textAnchorX: 0
            property real textAnchorY: 0

            visible: root.active
            focusable: root.active && isCurrentMonitor
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "win11-acrylic"
            WlrLayershell.keyboardFocus: root.active && isCurrentMonitor ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            anchors { left: true; right: true; top: true; bottom: true }

            readonly property string fontName: Theme.font.ui

            onVisibleChanged: {
                if (visible) {
                    textPromptOpen = false;
                    hoveredWin = null;
                    if (isCurrentMonitor) Qt.callLater(() => overlayFocusItem.forceActiveFocus());
                }
            }

            Connections {
                target: root
                function onStrokesChanged() { if (overlayWin.isCurrentMonitor) annotCanvas.requestPaint(); }
                function onCurrentStrokeChanged() { if (overlayWin.isCurrentMonitor) annotCanvas.requestPaint(); }
                function onActiveMonitorChanged() {
                    if (root.active && overlayWin.isCurrentMonitor)
                        Qt.callLater(() => overlayFocusItem.forceActiveFocus());
                }
            }

            function findHoveredWindow(px, py) {
                for (let i = 0; i < monWindows.length; ++i) {
                    const w = monWindows[i];
                    if (px >= w.x && px <= w.x + w.w && py >= w.y && py <= w.y + w.h)
                        return w;
                }
                return null;
            }

            function selectFullMonitor() {
                root.activeMonitor = monName;
                root.selX = 0;
                root.selY = 0;
                root.selW = overlayWin.width;
                root.selH = overlayWin.height;
                root.hasSelection = true;
                root.strokes = [];
                root.redactRects = [];
            }

            function exportSelection(doSave, doCopy, extraFlags) {
                if (!overlayWin.showSel || root.exporting) return;
                root.exporting = true;
                const dpr = monInfo ? (monInfo.scale || 1) : 1;
                const tw = Math.max(2, Math.round(root.selW * dpr));
                const th = Math.max(2, Math.round(root.selH * dpr));
                const tmpPath = "/tmp/hade-shot-export-" + Date.now() + ".png";
                exportCanvasItem.grabToImage(result => {
                    const ok = result.saveToFile(tmpPath);
                    root.exporting = false;
                    root.closeOverlay();
                    if (!ok) {
                        Quickshell.execDetached(["notify-send", "Capture failed", "Could not export selection image."]);
                        return;
                    }
                    const args = ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/capture-helper.py", "finalize-shot", tmpPath];
                    if (doSave) args.push("--save");
                    if (doCopy) args.push("--copy");
                    const ef = extraFlags || [];
                    for (const fl of ef) args.push(fl);
                    if (ef.indexOf("--ocr") !== -1 || ef.indexOf("--translate") !== -1) {
                        args.push("--ocr-engine=" + root.ocrEngine);
                    }
                    finalizeProc.wantSave = doSave;
                    finalizeProc.wantCopy = doCopy;
                    finalizeProc.command = args;
                    finalizeProc.running = true;
                }, Qt.size(tw, th));
            }

            function commitAnnotationText() {
                const txt = textStampInput.text.trim();
                textPromptOpen = false;
                if (!txt) { overlayFocusItem.forceActiveFocus(); return; }
                root.strokes = [...root.strokes, {
                    kind: "text",
                    color: String(root.strokeColor),
                    width: root.strokeWidth,
                    x: textAnchorX,
                    y: textAnchorY,
                    text: txt
                }];
                textStampInput.text = "";
                overlayFocusItem.forceActiveFocus();
            }

            Item {
                id: overlayFocusItem
                anchors.fill: parent
                focus: overlayWin.visible && overlayWin.isCurrentMonitor

                Keys.onPressed: function(event) {
                    if (overlayWin.textPromptOpen) return;
                    if (event.key === Qt.Key_Escape) {
                        root.closeOverlay();
                        event.accepted = true;
                    } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_Z) {
                        root.undoAnnotation();
                        event.accepted = true;
                    } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C) {
                        if (root.mode === "screenshot" && overlayWin.showSel) overlayWin.exportSelection(false, true, []);
                        event.accepted = true;
                    } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_S) {
                        if (root.mode === "screenshot" && overlayWin.showSel) overlayWin.exportSelection(true, false, []);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (root.mode === "record") {
                            root.startRecording(overlayWin.monInfo, overlayWin.showSel);
                        } else if (overlayWin.showSel) {
                            overlayWin.exportSelection(true, true, []);
                        }
                        event.accepted = true;
                    }
                }

                // Frozen monitor background (screenshot mode only)
                Image {
                    anchors.fill: parent
                    visible: root.mode !== "record" && !!(overlayWin.monInfo && overlayWin.monInfo.freezePath)
                    source: (root.active && overlayWin.monInfo && overlayWin.monInfo.freezePath) ? ("file://" + overlayWin.monInfo.freezePath) : ""
                    cache: false
                    smooth: false
                    fillMode: Image.Stretch
                }

                // Fullscreen interaction layer
                MouseArea {
                    id: bgMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: overlayWin.showSel && root.tool !== "select"
                        ? Qt.CrosshairCursor
                        : (hoveredWin && !root.hasSelection ? Qt.PointingHandCursor : Qt.CrosshairCursor)

                    onPositionChanged: function(mouse) {
                        if (!overlayWin.dragAction) {
                            if (!root.hasSelection) {
                                overlayWin.hoveredWin = overlayWin.findHoveredWindow(mouse.x, mouse.y);
                            } else {
                                overlayWin.hoveredWin = null;
                            }
                            return;
                        }
                        if (!overlayWin.isCurrentMonitor) return;
                        const dx = mouse.x - overlayWin.dragStartX;
                        const dy = mouse.y - overlayWin.dragStartY;
                        if (Math.abs(dx) > 4 || Math.abs(dy) > 4) overlayWin.movedEnough = true;

                        if (overlayWin.dragAction === "draw") {
                            root.hasSelection = true;
                            root.selX = Math.max(0, Math.min(overlayWin.dragStartX, mouse.x));
                            root.selY = Math.max(0, Math.min(overlayWin.dragStartY, mouse.y));
                            root.selW = Math.min(overlayWin.width - root.selX, Math.abs(dx));
                            root.selH = Math.min(overlayWin.height - root.selY, Math.abs(dy));
                        } else if (overlayWin.dragAction === "move") {
                            root.selX = Math.max(0, Math.min(overlayWin.width - root.selW, overlayWin.initSelX + dx));
                            root.selY = Math.max(0, Math.min(overlayWin.height - root.selH, overlayWin.initSelY + dy));
                        } else if (overlayWin.dragAction === "tl") {
                            const nx = Math.max(0, Math.min(overlayWin.initSelX + overlayWin.initSelW - 12, overlayWin.initSelX + dx));
                            const ny = Math.max(0, Math.min(overlayWin.initSelY + overlayWin.initSelH - 12, overlayWin.initSelY + dy));
                            root.selW = overlayWin.initSelX + overlayWin.initSelW - nx;
                            root.selH = overlayWin.initSelY + overlayWin.initSelH - ny;
                            root.selX = nx; root.selY = ny;
                        } else if (overlayWin.dragAction === "tr") {
                            const ny = Math.max(0, Math.min(overlayWin.initSelY + overlayWin.initSelH - 12, overlayWin.initSelY + dy));
                            root.selW = Math.max(12, Math.min(overlayWin.width - overlayWin.initSelX, overlayWin.initSelW + dx));
                            root.selH = overlayWin.initSelY + overlayWin.initSelH - ny;
                            root.selY = ny;
                        } else if (overlayWin.dragAction === "bl") {
                            const nx = Math.max(0, Math.min(overlayWin.initSelX + overlayWin.initSelW - 12, overlayWin.initSelX + dx));
                            root.selW = overlayWin.initSelX + overlayWin.initSelW - nx;
                            root.selX = nx;
                            root.selH = Math.max(12, Math.min(overlayWin.height - overlayWin.initSelY, overlayWin.initSelH + dy));
                        } else if (overlayWin.dragAction === "br") {
                            root.selW = Math.max(12, Math.min(overlayWin.width - overlayWin.initSelX, overlayWin.initSelW + dx));
                            root.selH = Math.max(12, Math.min(overlayWin.height - overlayWin.initSelY, overlayWin.initSelH + dy));
                        } else if (overlayWin.dragAction === "annot" && root.currentStroke) {
                            const lx = Math.max(0, Math.min(root.selW, mouse.x - root.selX));
                            const ly = Math.max(0, Math.min(root.selH, mouse.y - root.selY));
                            const st = root.currentStroke;
                            if (st.kind === "pen" || st.kind === "highlight") {
                                st.points.push({ x: lx, y: ly });
                            } else {
                                st.x2 = lx;
                                st.y2 = ly;
                            }
                            root.currentStroke = st;
                            annotCanvas.requestPaint();
                        }
                    }

                    onPressed: function(mouse) {
                        if (mouse.button === Qt.RightButton) {
                            if (root.hasSelection) {
                                root.hasSelection = false;
                                root.strokes = [];
                                root.redactRects = [];
                                root.tool = "select";
                            } else {
                                root.closeOverlay();
                            }
                            return;
                        }
                        if (overlayWin.textPromptOpen) {
                            overlayWin.commitAnnotationText();
                            return;
                        }

                        root.activeMonitor = overlayWin.monName;
                        overlayFocusItem.forceActiveFocus();
                        overlayWin.dragStartX = mouse.x;
                        overlayWin.dragStartY = mouse.y;
                        overlayWin.movedEnough = false;

                        if (overlayWin.showSel) {
                            const hPad = 14;
                            const sx = root.selX, sy = root.selY, sw = root.selW, sh = root.selH;
                            const nearL = Math.abs(mouse.x - sx) <= hPad;
                            const nearR = Math.abs(mouse.x - (sx + sw)) <= hPad;
                            const nearT = Math.abs(mouse.y - sy) <= hPad;
                            const nearB = Math.abs(mouse.y - (sy + sh)) <= hPad;
                            const inside = mouse.x >= sx && mouse.x <= sx + sw && mouse.y >= sy && mouse.y <= sy + sh;

                            if (nearL && nearT) overlayWin.dragAction = "tl";
                            else if (nearR && nearT) overlayWin.dragAction = "tr";
                            else if (nearL && nearB) overlayWin.dragAction = "bl";
                            else if (nearR && nearB) overlayWin.dragAction = "br";
                            else if (inside && root.mode === "screenshot" && root.tool !== "select") {
                                const lx = mouse.x - sx;
                                const ly = mouse.y - sy;
                                if (root.tool === "text") {
                                    overlayWin.textAnchorX = lx;
                                    overlayWin.textAnchorY = ly;
                                    overlayWin.textPromptOpen = true;
                                    textStampInput.text = "";
                                    Qt.callLater(() => textStampInput.forceActiveFocus());
                                    return;
                                }
                                overlayWin.dragAction = "annot";
                                if (root.tool === "pen" || root.tool === "highlight") {
                                    root.currentStroke = {
                                        kind: root.tool,
                                        color: String(root.strokeColor),
                                        width: root.tool === "highlight" ? 20 : root.strokeWidth,
                                        points: [{ x: lx, y: ly }]
                                    };
                                } else {
                                    root.currentStroke = {
                                        kind: root.tool,
                                        color: String(root.strokeColor),
                                        width: root.strokeWidth,
                                        x1: lx, y1: ly, x2: lx, y2: ly
                                    };
                                }
                                return;
                            } else if (inside) {
                                overlayWin.dragAction = "move";
                            } else {
                                overlayWin.dragAction = "draw";
                                root.strokes = [];
                                root.redactRects = [];
                            }
                            overlayWin.initSelX = sx;
                            overlayWin.initSelY = sy;
                            overlayWin.initSelW = sw;
                            overlayWin.initSelH = sh;
                            return;
                        }

                        overlayWin.dragAction = "draw";
                        root.strokes = [];
                        root.redactRects = [];
                    }

                    onReleased: function(mouse) {
                        const action = overlayWin.dragAction;
                        overlayWin.dragAction = "";
                        if (!overlayWin.isCurrentMonitor) return;

                        if (action === "annot" && root.currentStroke) {
                            const st = root.currentStroke;
                            root.currentStroke = null;
                            root.strokes = [...root.strokes, st];
                            if (st.kind === "redact") {
                                const rx = Math.min(st.x1, st.x2);
                                const ry = Math.min(st.y1, st.y2);
                                const rw = Math.abs(st.x2 - st.x1);
                                const rh = Math.abs(st.y2 - st.y1);
                                root.redactRects = [...root.redactRects, { x: rx, y: ry, w: rw, h: rh }];
                            }
                            annotCanvas.requestPaint();
                            return;
                        }

                        if (action === "draw" && !overlayWin.movedEnough) {
                            // Single click without drag -> snap hovered window if any
                            const w = overlayWin.findHoveredWindow(mouse.x, mouse.y);
                            if (w) {
                                root.selX = Math.max(0, w.x);
                                root.selY = Math.max(0, w.y);
                                root.selW = Math.min(overlayWin.width - root.selX, w.w);
                                root.selH = Math.min(overlayWin.height - root.selY, w.h);
                                root.hasSelection = true;
                            } else {
                                root.hasSelection = false;
                            }
                        }

                        if (overlayWin.showSel) {
                            if (root.mode === "quicksave") {
                                overlayWin.exportSelection(true, true, []);
                            } else if (root.mode === "ocr") {
                                overlayWin.exportSelection(false, true, ["--ocr"]);
                            } else if (root.mode === "translate") {
                                overlayWin.exportSelection(false, false, ["--translate"]);
                            } else if (root.mode === "search") {
                                overlayWin.exportSelection(true, false, ["--search"]);
                            }
                        }
                    }
                }

                // Dimmed scrim outside selection (authentic Windows 11 Snipping Tool dim)
                Rectangle {
                    visible: !overlayWin.showSel
                    anchors.fill: parent
                    color: "#66000000"
                }
                Rectangle {
                    visible: overlayWin.showSel
                    x: 0; y: 0; width: parent.width; height: root.selY
                    color: "#73000000"
                }
                Rectangle {
                    visible: overlayWin.showSel
                    x: 0; y: root.selY + root.selH; width: parent.width; height: Math.max(0, parent.height - (root.selY + root.selH))
                    color: "#73000000"
                }
                Rectangle {
                    visible: overlayWin.showSel
                    x: 0; y: root.selY; width: root.selX; height: root.selH
                    color: "#73000000"
                }
                Rectangle {
                    visible: overlayWin.showSel
                    x: root.selX + root.selW; y: root.selY; width: Math.max(0, parent.width - (root.selX + root.selW)); height: root.selH
                    color: "#73000000"
                }

                // Hovered Window Snap Frame (Authentic Windows 11 crisp white highlight frame)
                Rectangle {
                    visible: !root.hasSelection && !!overlayWin.hoveredWin && (root.snipShape === "window" || root.mode === "record")
                    x: overlayWin.hoveredWin ? Math.max(0, overlayWin.hoveredWin.x) : 0
                    y: overlayWin.hoveredWin ? Math.max(0, overlayWin.hoveredWin.y) : 0
                    width: overlayWin.hoveredWin ? Math.min(parent.width - x, overlayWin.hoveredWin.w) : 0
                    height: overlayWin.hoveredWin ? Math.min(parent.height - y, overlayWin.hoveredWin.h) : 0
                    color: "#14ffffff"
                    border.width: 2
                    border.color: "#ffffff"
                    radius: 4

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: 10
                        height: 26
                        radius: 4
                        width: Math.min(parent.width - 20, winBadgeTxt.implicitWidth + 18)
                        color: Theme.color.surfaceFlyout
                        border.width: 1
                        border.color: Theme.color.outline
                        Text {
                            id: winBadgeTxt
                            anchors.centerIn: parent
                            width: parent.width - 14
                            text: overlayWin.hoveredWin ? ("クリックして選択 · " + overlayWin.hoveredWin.title) : ""
                            textFormat: Text.PlainText
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.type.caption
                            color: Theme.color.onSurface
                            elide: Text.ElideRight
                        }
                    }
                }

                // Exportable Screenshot Composition (exact selected pixels + mosaic redact + vector Canvas)
                Item {
                    id: exportCanvasItem
                    visible: overlayWin.showSel
                    x: root.selX
                    y: root.selY
                    width: root.selW
                    height: root.selH
                    clip: true

                    Image {
                        visible: root.mode !== "record" && !!(overlayWin.monInfo && overlayWin.monInfo.freezePath)
                        x: -root.selX
                        y: -root.selY
                        width: overlayWin.width
                        height: overlayWin.height
                        source: (root.active && overlayWin.monInfo && overlayWin.monInfo.freezePath) ? ("file://" + overlayWin.monInfo.freezePath) : ""
                        cache: false
                        smooth: false
                    }

                    // Privacy Pixelation Mosaic Layer
                    Repeater {
                        model: root.mode !== "record" ? root.redactRects : []
                        delegate: Item {
                            required property var modelData
                            x: modelData.x
                            y: modelData.y
                            width: modelData.w
                            height: modelData.h
                            clip: true

                            Image {
                                x: -(root.selX + parent.x)
                                y: -(root.selY + parent.y)
                                width: overlayWin.width
                                height: overlayWin.height
                                source: (root.active && overlayWin.monInfo && overlayWin.monInfo.freezePath) ? ("file://" + overlayWin.monInfo.freezePath) : ""
                                sourceSize: Qt.size(Math.max(16, Math.round(overlayWin.width / 14)), Math.max(16, Math.round(overlayWin.height / 14)))
                                smooth: false
                                mipmap: false
                                cache: false
                            }
                        }
                    }

                    Canvas {
                        id: annotCanvas
                        anchors.fill: parent
                        visible: root.mode !== "record"
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);

                            function drawStroke(st) {
                                if (!st) return;
                                ctx.save();
                                ctx.lineCap = "round";
                                ctx.lineJoin = "round";
                                ctx.strokeStyle = st.color || "#b6c8e2";
                                ctx.fillStyle = st.color || "#b6c8e2";
                                ctx.lineWidth = st.width || 3.5;

                                if (st.kind === "pen" || st.kind === "highlight") {
                                    ctx.globalAlpha = st.kind === "highlight" ? 0.36 : 1.0;
                                    const pts = st.points || [];
                                    if (pts.length === 1) {
                                        ctx.beginPath();
                                        ctx.arc(pts[0].x, pts[0].y, ctx.lineWidth / 2, 0, Math.PI * 2);
                                        ctx.fill();
                                    } else if (pts.length > 1) {
                                        ctx.beginPath();
                                        ctx.moveTo(pts[0].x, pts[0].y);
                                        for (let i = 1; i < pts.length; ++i)
                                            ctx.lineTo(pts[i].x, pts[i].y);
                                        ctx.stroke();
                                    }
                                } else if (st.kind === "rect") {
                                    const x = Math.min(st.x1, st.x2), y = Math.min(st.y1, st.y2);
                                    const w = Math.abs(st.x2 - st.x1), h = Math.abs(st.y2 - st.y1);
                                    ctx.strokeRect(x, y, w, h);
                                } else if (st.kind === "arrow") {
                                    const dx = st.x2 - st.x1, dy = st.y2 - st.y1;
                                    const ang = Math.atan2(dy, dx);
                                    const head = Math.max(12, ctx.lineWidth * 3.4);
                                    ctx.beginPath();
                                    ctx.moveTo(st.x1, st.y1);
                                    ctx.lineTo(st.x2, st.y2);
                                    ctx.stroke();
                                    ctx.beginPath();
                                    ctx.moveTo(st.x2, st.y2);
                                    ctx.lineTo(st.x2 - head * Math.cos(ang - Math.PI / 6), st.y2 - head * Math.sin(ang - Math.PI / 6));
                                    ctx.lineTo(st.x2 - head * Math.cos(ang + Math.PI / 6), st.y2 - head * Math.sin(ang + Math.PI / 6));
                                    ctx.closePath();
                                    ctx.fill();
                                } else if (st.kind === "redact") {
                                    const x = Math.min(st.x1, st.x2), y = Math.min(st.y1, st.y2);
                                    const w = Math.abs(st.x2 - st.x1), h = Math.abs(st.y2 - st.y1);
                                    ctx.strokeStyle = "rgba(255,255,255,0.28)";
                                    ctx.lineWidth = 1;
                                    ctx.strokeRect(x, y, w, h);
                                } else if (st.kind === "text") {
                                    const fontPx = Math.max(15, Math.round((st.width || 3.5) * 4.5));
                                    ctx.font = "600 " + fontPx + "px 'Yu Gothic UI', 'Segoe UI Variable', sans-serif";
                                    ctx.shadowColor = "rgba(0,0,0,0.72)";
                                    ctx.shadowBlur = 6;
                                    ctx.fillText(st.text || "", st.x, st.y);
                                }
                                ctx.restore();
                            }

                            for (let i = 0; i < root.strokes.length; ++i)
                                drawStroke(root.strokes[i]);
                            if (root.currentStroke)
                                drawStroke(root.currentStroke);
                        }
                    }
                }

                // Authentic Windows 11 Snipping Tool 1px Crisp White Selection Frame & Sharp Corner Handles
                Rectangle {
                    visible: overlayWin.showSel && !root.exporting
                    x: root.selX
                    y: root.selY
                    width: root.selW
                    height: root.selH
                    color: "transparent"
                    border.width: 1
                    border.color: root.mode === "record" ? "#ff5252" : "#ffffff"

                    Repeater {
                        model: [
                            { ax: -4, ay: -4 },
                            { ax: parent.width - 4, ay: -4 },
                            { ax: -4, ay: parent.height - 4 },
                            { ax: parent.width - 4, ay: parent.height - 4 }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            x: modelData.ax
                            y: modelData.ay
                            width: 8
                            height: 8
                            radius: 1
                            color: root.mode === "record" ? "#ff5252" : "#ffffff"
                            border.width: 1
                            border.color: "#66000000"
                        }
                    }
                }

                // Compact Win11 Dimensions Badge
                Rectangle {
                    visible: overlayWin.showSel && !root.exporting
                    x: Math.max(12, Math.min(parent.width - width - 12, root.selX))
                    y: root.selY >= 38 ? (root.selY - 30) : (root.selY + 8)
                    height: 24
                    width: dimTxt.implicitWidth + 14
                    radius: 4
                    color: Theme.color.surfaceFlyout
                    border.width: 1
                    border.color: Theme.color.outline
                    Text {
                        id: dimTxt
                        anchors.centerIn: parent
                        text: Math.round(root.selW) + " × " + Math.round(root.selH)
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.type.caption
                        color: Theme.color.onSurface
                    }
                }

                // WinUI 3 Inline Text Stamp Input Box
                Rectangle {
                    visible: overlayWin.textPromptOpen
                    x: Math.max(16, Math.min(parent.width - width - 16, root.selX + overlayWin.textAnchorX))
                    y: Math.max(16, Math.min(parent.height - height - 16, root.selY + overlayWin.textAnchorY - 22))
                    width: 248
                    height: 38
                    radius: Theme.shape.controlRadius
                    color: Theme.color.surfaceFlyout
                    border.width: 1
                    border.color: Theme.color.outlineStrong

                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 2; color: root.strokeColor }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 8
                        spacing: 6
                        TextInput {
                            id: textStampInput
                            Layout.fillWidth: true
                            color: Theme.color.onSurface
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.type.body
                            verticalAlignment: TextInput.AlignVCenter
                            onAccepted: overlayWin.commitAnnotationText()
                            Keys.onEscapePressed: {
                                overlayWin.textPromptOpen = false;
                                overlayFocusItem.forceActiveFocus();
                            }
                            Text {
                                anchors.fill: parent
                                verticalAlignment: TextInput.AlignVCenter
                                text: "テキストを入力して Enter"
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.type.body
                                color: Theme.color.onSurfaceMuted
                                visible: parent.text.length === 0
                            }
                        }
                    }
                }

                // Authentic Windows 11 24H2 Top-Center Floating Acrylic Snipping Tool Toolbar (Win + Shift + S)
                Rectangle {
                    id: win11SnipBar
                    visible: overlayWin.isCurrentMonitor && !root.exporting
                    anchors.top: parent.top
                    anchors.topMargin: 14
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 50
                    width: topBarRow.implicitWidth + 16
                    radius: Theme.shape.flyoutRadius
                    color: Theme.color.surfaceFlyout
                    border.width: 1
                    border.color: Theme.color.outline

                    Rectangle {
                        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 4; rightMargin: 4 }
                        height: 1; color: "#1cffffff"
                    }

                    MouseArea { anchors.fill: parent }

                    Row {
                        id: topBarRow
                        anchors.centerIn: parent
                        spacing: 4

                        // 1. Segmented Screenshot / Video Recording Switch
                        Rectangle {
                            height: 36
                            width: segRow.implicitWidth + 6
                            radius: Theme.shape.controlRadius
                            color: "#0effffff"
                            border.width: 1
                            border.color: Theme.color.outlineVariant
                            anchors.verticalCenter: parent.verticalCenter

                            Row {
                                id: segRow
                                anchors.centerIn: parent
                                spacing: 2

                                Repeater {
                                    model: [
                                        { id: "screenshot", label: "切り取り", icon: "camera" },
                                        { id: "record",     label: "録画",     icon: "record" }
                                    ]
                                    delegate: Rectangle {
                                        id: mChip
                                        required property var modelData
                                        readonly property bool selected: (modelData.id === "record") ? (root.mode === "record") : (root.mode !== "record")
                                        height: 30
                                        width: 34
                                        radius: 3
                                        color: selected
                                            ? (modelData.id === "record" ? "#38ff5252" : "#22ffffff")
                                            : (mChipM.containsMouse ? Theme.color.surfaceHover : "transparent")
                                        border.width: selected ? 1 : 0
                                        border.color: selected ? (modelData.id === "record" ? "#66ff5252" : "#26ffffff") : "transparent"

                                        FluentIcon {
                                            anchors.centerIn: parent
                                            implicitWidth: 16; implicitHeight: 16
                                            name: mChip.modelData.icon
                                            tint: mChip.selected && mChip.modelData.id === "record" ? "#ff7b7b" : Theme.color.onSurface
                                        }
                                        MouseArea {
                                            id: mChipM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.switchMode(mChip.modelData.id)
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle { width: 1; height: 22; anchors.verticalCenter: parent.verticalCenter; color: Theme.color.divider }

                        // 2. Capture Shape Modes (四角形 / ウィンドウ / 全画面)
                        Repeater {
                            model: [
                                { id: "rect",   label: "四角形",     icon: "snip-rect" },
                                { id: "window", label: "ウィンドウ", icon: "snip-window" },
                                { id: "full",   label: "全画面",     icon: "snip-full" }
                            ]
                            delegate: Rectangle {
                                id: shapeBtn
                                required property var modelData
                                readonly property bool active: root.mode !== "ocr" && root.mode !== "translate" && root.snipShape === modelData.id
                                height: 36
                                width: shapeRow.implicitWidth + 16
                                radius: Theme.shape.controlRadius
                                anchors.verticalCenter: parent.verticalCenter
                                color: active ? Theme.color.surfaceActive : (shM.containsMouse ? Theme.color.surfaceHover : "transparent")
                                border.width: active ? 1 : 0
                                border.color: "#22ffffff"

                                Row {
                                    id: shapeRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    FluentIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        implicitWidth: 16; implicitHeight: 16
                                        name: shapeBtn.modelData.icon
                                        tint: shapeBtn.active ? Theme.color.primary : Theme.color.onSurface
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: shapeBtn.modelData.label
                                        font.family: Theme.font.ui
                                        font.pixelSize: 13
                                        color: Theme.color.onSurface
                                    }
                                }

                                Rectangle {
                                    visible: shapeBtn.active
                                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 2 }
                                    width: 16; height: 2.5; radius: 1.25
                                    color: Theme.color.primary
                                }

                                MouseArea {
                                    id: shM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (root.mode === "ocr" || root.mode === "translate" || root.mode === "search") root.mode = "screenshot";
                                        root.snipShape = shapeBtn.modelData.id;
                                        if (shapeBtn.modelData.id === "full") {
                                            if (root.mode === "record") root.startRecording(overlayWin.monInfo, false);
                                            else overlayWin.selectFullMonitor();
                                        }
                                    }
                                }
                            }
                        }

                        // 3. Text Extractor (OCR) button
                        Rectangle {
                            visible: root.hasOcr && root.mode !== "record"
                            height: 36
                            width: ocrTopRow.implicitWidth + 16
                            radius: Theme.shape.controlRadius
                            anchors.verticalCenter: parent.verticalCenter
                            color: root.mode === "ocr" ? Theme.color.surfaceActive : (ocrTopM.containsMouse ? Theme.color.surfaceHover : "transparent")
                            Row {
                                id: ocrTopRow; anchors.centerIn: parent; spacing: 6
                                FluentIcon { anchors.verticalCenter: parent.verticalCenter; implicitWidth: 15; implicitHeight: 15; name: "search"; tint: root.mode === "ocr" ? Theme.color.primary : Theme.color.onSurface }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "テキスト抽出"; font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurface }
                            }
                            MouseArea {
                                id: ocrTopM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.mode = (root.mode === "ocr" ? "screenshot" : "ocr")
                            }
                        }

                        Rectangle {
                            visible: root.mode === "record" && !overlayWin.showSel
                            height: 34
                            width: recMonTxt.implicitWidth + 20
                            radius: Theme.shape.controlRadius
                            anchors.verticalCenter: parent.verticalCenter
                            color: recMonM.containsMouse ? "#e04848" : "#c42b1c"
                            Text {
                                id: recMonTxt
                                anchors.centerIn: parent
                                text: "● 全画面録画"
                                font.family: Theme.font.ui
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: "#ffffff"
                            }
                            MouseArea {
                                id: recMonM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.startRecording(overlayWin.monInfo, false)
                            }
                        }

                        Rectangle { width: 1; height: 22; anchors.verticalCenter: parent.verticalCenter; color: Theme.color.divider }

                        // 4. Close Snipping Overlay (×)
                        Rectangle {
                            width: 36; height: 36; radius: Theme.shape.controlRadius
                            anchors.verticalCenter: parent.verticalCenter
                            color: cancelSnipM.containsMouse ? Theme.color.surfaceHover : "transparent"
                            FluentIcon { anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13; name: "close"; tint: Theme.color.onSurface }
                            MouseArea {
                                id: cancelSnipM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.closeOverlay()
                            }
                        }
                    }
                }

                // Authentic Windows 11 Quick Markup & Action Toolbar (appears right below selection!)
                Rectangle {
                    id: actionDock
                    visible: overlayWin.showSel && !root.exporting && (root.mode === "screenshot" || root.mode === "record")
                    readonly property real preferredY: root.selY + root.selH + 10
                    x: Math.max(12, Math.min(parent.width - width - 12, root.selX + root.selW / 2 - width / 2))
                    y: preferredY + height <= parent.height - 12
                        ? preferredY
                        : Math.max(72, root.selY - height - 10)
                    height: 46
                    width: Math.min(parent.width - 24, dockRow.implicitWidth + 16)
                    radius: Theme.shape.flyoutRadius
                    color: Theme.color.surfaceFlyout
                    border.width: 1
                    border.color: Theme.color.outline

                    MouseArea { anchors.fill: parent }

                    Row {
                        id: dockRow
                        anchors.centerIn: parent
                        spacing: 4

                        Repeater {
                            model: root.mode === "screenshot" ? [
                                { id: "select",    label: "移動" },
                                { id: "pen",       label: "ペン" },
                                { id: "highlight", label: "蛍光ペン" },
                                { id: "arrow",     label: "矢印" },
                                { id: "rect",      label: "枠線" },
                                { id: "redact",    label: "モザイク" },
                                { id: "text",      label: "テキスト" }
                            ] : []
                            delegate: Rectangle {
                                id: tChip
                                required property var modelData
                                readonly property bool selected: root.tool === modelData.id
                                height: 32
                                width: tTxt.implicitWidth + 16
                                radius: Theme.shape.controlRadius
                                anchors.verticalCenter: parent.verticalCenter
                                color: selected ? Theme.color.surfaceActive : (tChipM.containsMouse ? Theme.color.surfaceHover : "transparent")
                                border.width: selected ? 1 : 0
                                border.color: "#22ffffff"
                                Text {
                                    id: tTxt
                                    anchors.centerIn: parent
                                    text: tChip.modelData.label
                                    font.family: Theme.font.ui
                                    font.pixelSize: 13
                                    color: tChip.selected ? Theme.color.primary : Theme.color.onSurface
                                }
                                MouseArea {
                                    id: tChipM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.tool = tChip.modelData.id
                                }
                            }
                        }

                        Rectangle {
                            visible: root.mode === "screenshot"
                            width: 1; height: 20; anchors.verticalCenter: parent.verticalCenter; color: Theme.color.divider
                        }

                        Repeater {
                            model: root.mode === "screenshot" ? root.accentPalette : []
                            delegate: Rectangle {
                                id: cDot
                                required property color modelData
                                width: 18; height: 18; radius: 9
                                anchors.verticalCenter: parent.verticalCenter
                                color: modelData
                                border.width: String(root.strokeColor) === String(modelData) ? 2 : 1
                                border.color: String(root.strokeColor) === String(modelData) ? "#ffffff" : "#44ffffff"
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.strokeColor = cDot.modelData
                                }
                            }
                        }

                        Rectangle {
                            visible: root.mode === "screenshot" && root.strokes.length > 0
                            height: 32; width: undoTxt.implicitWidth + 16; radius: Theme.shape.controlRadius
                            anchors.verticalCenter: parent.verticalCenter
                            color: undoM.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                            border.width: 1; border.color: Theme.color.outlineVariant
                            Text { id: undoTxt; anchors.centerIn: parent; text: "元に戻す"; font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurface }
                            MouseArea { id: undoM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.undoAnnotation() }
                        }

                        Repeater {
                            model: root.mode === "record" ? [
                                { id: "none",   label: "ミュート" },
                                { id: "system", label: "システム音" },
                                { id: "mic",    label: "マイク" },
                                { id: "both",   label: "両方" }
                            ] : []
                            delegate: Rectangle {
                                id: audChip
                                required property var modelData
                                readonly property bool selected: root.recordAudio === modelData.id
                                height: 32; width: audTxt.implicitWidth + 16; radius: Theme.shape.controlRadius
                                anchors.verticalCenter: parent.verticalCenter
                                color: selected ? Theme.color.surfaceActive : (audM.containsMouse ? Theme.color.surfaceHover : "transparent")
                                border.width: selected ? 1 : 0; border.color: "#22ffffff"
                                Text {
                                    id: audTxt; anchors.centerIn: parent
                                    text: audChip.modelData.label
                                    font.family: Theme.font.ui; font.pixelSize: 13
                                    color: audChip.selected ? Theme.color.primary : Theme.color.onSurface
                                }
                                MouseArea { id: audM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.recordAudio = audChip.modelData.id }
                            }
                        }

                        Rectangle {
                            visible: root.mode === "record"
                            height: 32; width: fpsTxt.implicitWidth + 16; radius: Theme.shape.controlRadius
                            anchors.verticalCenter: parent.verticalCenter
                            color: fpsM.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                            border.width: 1; border.color: Theme.color.outlineVariant
                            Text { id: fpsTxt; anchors.centerIn: parent; text: root.recordFps + " fps"; font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurface }
                            MouseArea { id: fpsM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.recordFps = (root.recordFps === 60 ? 30 : 60) }
                        }

                        Rectangle {
                            visible: root.mode === "record"
                            height: 32; width: curTxt.implicitWidth + 16; radius: Theme.shape.controlRadius
                            anchors.verticalCenter: parent.verticalCenter
                            color: root.recordCursor ? Theme.color.surfaceActive : Theme.color.surfaceControl
                            border.width: 1; border.color: Theme.color.outlineVariant
                            Text {
                                id: curTxt; anchors.centerIn: parent
                                text: root.recordCursor ? "カーソル: あり" : "カーソル: なし"
                                font.family: Theme.font.ui; font.pixelSize: 13
                                color: root.recordCursor ? Theme.color.primary : Theme.color.onSurfaceVariant
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.recordCursor = !root.recordCursor }
                        }

                        Rectangle { width: 1; height: 20; anchors.verticalCenter: parent.verticalCenter; color: Theme.color.divider }

                        Rectangle {
                            visible: root.mode === "screenshot"
                            height: 32; width: copyTxt.implicitWidth + 20; radius: Theme.shape.controlRadius
                            anchors.verticalCenter: parent.verticalCenter
                            color: copyBtnM.containsMouse ? Theme.color.primaryHover : Theme.color.primary
                            Text { id: copyTxt; anchors.centerIn: parent; text: "コピー"; font.family: Theme.font.ui; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.color.onPrimary }
                            MouseArea { id: copyBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: overlayWin.exportSelection(false, true, []) }
                        }

                        Rectangle {
                            visible: root.mode === "screenshot"
                            height: 32; width: saveTxt.implicitWidth + 18; radius: Theme.shape.controlRadius
                            anchors.verticalCenter: parent.verticalCenter
                            color: saveBtnM.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                            border.width: 1; border.color: Theme.color.outlineVariant
                            Text { id: saveTxt; anchors.centerIn: parent; text: "保存"; font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurface }
                            MouseArea { id: saveBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: overlayWin.exportSelection(true, false, []) }
                        }

                        Rectangle {
                            visible: root.mode === "screenshot" && root.hasOcr
                            height: 32; width: ocrTxt.implicitWidth + 16; radius: Theme.shape.controlRadius
                            anchors.verticalCenter: parent.verticalCenter
                            color: ocrBtnM.containsMouse ? Theme.color.surfaceControlHover : Theme.color.surfaceControl
                            border.width: 1; border.color: Theme.color.outlineVariant
                            Text { id: ocrTxt; anchors.centerIn: parent; text: "文字抽出"; font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurface }
                            MouseArea { id: ocrBtnM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: overlayWin.exportSelection(false, true, ["--ocr"]) }
                        }

                        Rectangle {
                            visible: root.mode === "record"
                            height: 32; width: startRecTxt.implicitWidth + 22; radius: Theme.shape.controlRadius
                            anchors.verticalCenter: parent.verticalCenter
                            color: startRecM.containsMouse ? "#e04848" : "#c42b1c"
                            Text { id: startRecTxt; anchors.centerIn: parent; text: "● 録画開始"; font.family: Theme.font.ui; font.pixelSize: 13; font.weight: Font.DemiBold; color: "#ffffff" }
                            MouseArea { id: startRecM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.startRecording(overlayWin.monInfo, true) }
                        }
                    }
                }
            }
        }
    }
}
