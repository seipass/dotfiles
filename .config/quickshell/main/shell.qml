//@ pragma IconTheme Adwaita
//@ pragma UseQApplication

import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Services.Pipewire
import QtCore
import QtQuick

ShellRoot {
    id: root
    property var codexQuota: ({})
    property alias quotaProvider: settings.quotaProvider
    property alias quotaInterval: settings.quotaInterval
    function refreshQuota() {
        if (!quotaReader.running) quotaReader.running = true;
    }
    Process {
        id: quotaReader
        running: true
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/ai-usage.py"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.codexQuota = JSON.parse(text); }
                catch (_) { root.codexQuota = {}; }
            }
        }
    }
    Timer {
        interval: Math.max(15, settings.quotaInterval || 60) * 1000
        running: true
        repeat: true
        onTriggered: quotaReader.running = true
    }
    Connections {
        target: settings
        function onQuotaIntervalChanged() { quotaReader.running = true; }
    }
    property var pinnedToolsWidths: ({})
    function setPinnedToolsWidth(screenName, width) {
        if (!screenName) return;
        const w = Math.max(0, Math.round(Number(width) || 0));
        if ((pinnedToolsWidths[screenName] || 0) === w) return;
        const next = Object.assign({}, pinnedToolsWidths);
        if (w > 0) next[screenName] = w;
        else delete next[screenName];
        pinnedToolsWidths = next;
    }
    function pinnedToolsWidthFor(screen) {
        if (!screen || !screen.name) return 0;
        return Number(pinnedToolsWidths[screen.name] || 0);
    }

    property var notificationHistory: []
    property int unreadNotifications: 0
    property bool doNotDisturb: false
    property bool rightFlyoutOpen: false
    property var clipboardHistory: []
    property var latestClipboardEntry: null
    Settings {
        id: clipboardSaved
        location: "file://" + Quickshell.env("HOME") + "/.config/quickshell/main/daily-tools.ini"
        category: "Clipboard"
        property string pinnedTextsJson: "[]"
    }
    function clipboardMatches(a, b) {
        if (!a || !b || a.type !== b.type) return false;
        if (a.type === "image") return (a.id || a.path) === (b.id || b.path);
        return a.text === b.text;
    }
    function sortClipboard(list) {
        const pinned = list.filter(item => item && item.pinned);
        const unpinned = list.filter(item => item && !item.pinned).slice(0, 40);
        return [...pinned, ...unpinned];
    }
    function persistPinnedClipboard() {
        const pinnedTexts = clipboardHistory
            .filter(item => item && item.type === "text" && item.pinned && typeof item.text === "string" && item.text.length > 0)
            .slice(0, 30)
            .map(item => ({ text: item.text, time: item.time || "" }));
        const json = JSON.stringify(pinnedTexts);
        clipboardSaved.pinnedTextsJson = json;
        clipboardSaved.setValue("pinnedTextsJson", json);
        clipboardSaved.sync();
    }
    function hydratePinnedClipboard() {
        try {
            const arr = JSON.parse(clipboardSaved.pinnedTextsJson || "[]");
            if (!Array.isArray(arr) || arr.length === 0) return;
            let next = clipboardHistory.slice();
            for (let i = arr.length - 1; i >= 0; --i) {
                const it = arr[i];
                if (!it || typeof it.text !== "string" || !it.text) continue;
                const norm = { type: "text", id: it.text, text: it.text, time: it.time || "", pinned: true };
                next = [norm, ...next.filter(x => !(x.type === "text" && x.text === norm.text))];
            }
            clipboardHistory = sortClipboard(next);
        } catch (_) {}
    }
    Process {
        id: clipboardDaemon
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/clipboard-daemon.py"]
        running: true
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                try {
                    const entry = JSON.parse(line);
                    root.recordClipboardEntry(entry);
                } catch (_) {}
            }
        }
        onExited: clipboardRestartTimer.restart()
    }
    Timer {
        id: clipboardRestartTimer
        interval: 2000
        onTriggered: clipboardDaemon.running = true
    }
    function recordClipboardEntry(entry) {
        if (!entry || !entry.type) return;
        if (entry.type === "text") {
            if (typeof entry.text !== "string" || !entry.text || entry.text.length > 65536) return;
            const key = entry.id || entry.text;
            const existing = clipboardHistory.find(item => item.type === "text" && item.text === entry.text);
            const norm = {
                type: "text",
                id: key,
                text: entry.text,
                time: entry.time || Qt.formatTime(new Date(), "HH:mm"),
                pinned: !!(existing ? existing.pinned : entry.pinned)
            };
            const rest = clipboardHistory.filter(item => !(item.type === "text" && item.text === norm.text));
            latestClipboardEntry = norm;
            clipboardHistory = sortClipboard([norm, ...rest]);
        } else if (entry.type === "image") {
            if (!entry.path) return;
            const key = entry.id || entry.path;
            const existing = clipboardHistory.find(item => item.type === "image" && (item.id || item.path) === key);
            const norm = {
                type: "image",
                id: key,
                path: entry.path,
                mime: entry.mime || "image/png",
                width: entry.width || 0,
                height: entry.height || 0,
                size: entry.size || 0,
                time: entry.time || Qt.formatTime(new Date(), "HH:mm"),
                pinned: !!(existing ? existing.pinned : entry.pinned)
            };
            const rest = clipboardHistory.filter(item => !(item.type === "image" && (item.id || item.path) === norm.id));
            latestClipboardEntry = norm;
            clipboardHistory = sortClipboard([norm, ...rest]);
        }
    }
    function togglePinClipboardEntry(entry) {
        if (!entry) return;
        const next = clipboardHistory.map(item => {
            if (!clipboardMatches(item, entry)) return item;
            return Object.assign({}, item, { pinned: !item.pinned });
        });
        clipboardHistory = sortClipboard(next);
        persistPinnedClipboard();
    }
    function removeClipboardEntry(entry) {
        if (!entry) return;
        const wasPinnedText = entry.type === "text" && !!entry.pinned;
        clipboardHistory = clipboardHistory.filter(item => !clipboardMatches(item, entry));
        if (wasPinnedText) persistPinnedClipboard();
    }
    function copyClipboardEntry(entry) {
        if (!entry) return;
        if (typeof entry === "string") {
            copyToClipboard(entry);
            return;
        }
        if (entry.type === "image" && entry.path) {
            if (clipboardDaemon.running) {
                clipboardDaemon.write(JSON.stringify({ cmd: "copy_image", path: entry.path, mime: entry.mime || "image/png" }) + "\n");
            }
            recordClipboardEntry({
                type: "image",
                id: entry.id,
                path: entry.path,
                mime: entry.mime,
                width: entry.width,
                height: entry.height,
                size: entry.size,
                time: Qt.formatTime(new Date(), "HH:mm"),
                pinned: !!entry.pinned
            });
        } else if (entry.text) {
            copyToClipboard(entry.text);
        }
    }
    function copyToClipboard(value) {
        if (typeof value !== "string" || !value) return;
        if (clipboardDaemon.running) {
            clipboardDaemon.write(JSON.stringify({ cmd: "copy_text", text: value }) + "\n");
        } else {
            Quickshell.clipboardText = value;
        }
        recordClipboardEntry({ type: "text", text: value, time: Qt.formatTime(new Date(), "HH:mm") });
    }
    function clearClipboard() {
        const kept = clipboardHistory.filter(item => item && item.pinned);
        clipboardHistory = kept;
        latestClipboardEntry = null;
        if (kept.length === 0 && clipboardDaemon.running) {
            clipboardDaemon.write(JSON.stringify({ cmd: "clear" }) + "\n");
        }
    }

    // Quick Drop Shelf (persistent temporary tray for files, images, URLs & text)
    Settings {
        id: shelfSaved
        location: "file://" + Quickshell.env("HOME") + "/.config/quickshell/main/daily-tools.ini"
        category: "DropShelf"
        property string itemsJson: "[]"
        property bool autoPop: false
        property string viewMode: "list"
        property bool autoAddCapture: false
    }
    property var shelfItems: []
    readonly property bool shelfAutoPop: shelfSaved.autoPop
    readonly property string shelfViewMode: shelfSaved.viewMode === "grid" ? "grid" : "list"
    readonly property bool shelfAutoAddCapture: shelfSaved.autoAddCapture

    // 4-second Undo snackbar state (shared across DropShelf & Home Drop Strip)
    property var shelfUndoItems: []
    property string shelfUndoLabel: ""
    property bool shelfUndoVisible: false
    property int shelfUndoNonce: 0
    property bool shelfZipping: false
    property bool shelfDraggingOut: false
    property var _shelfTitleQueue: []
    property bool _shelfProbePending: false

    signal shelfZipDone(bool ok, string path, string message)
    signal shelfActivity(string message)

    Timer {
        id: shelfUndoTimer
        interval: 4000
        onTriggered: {
            root.shelfUndoVisible = false;
            root.shelfUndoItems = [];
            root.shelfUndoLabel = "";
        }
    }
    Timer {
        id: shelfProbeDebounce
        interval: 140
        onTriggered: root._runShelfProbe()
    }
    Process {
        id: shelfProbeProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(this.text.trim());
                    if (res && res.ok && Array.isArray(res.results) && res.results.length > 0) {
                        const byId = {};
                        for (let i = 0; i < res.results.length; ++i) {
                            const r = res.results[i];
                            if (r && r.id) byId[r.id] = r;
                        }
                        let changed = false;
                        const updated = root.shelfItems.map(it => {
                            if (!it || !byId[it.id]) return it;
                            const m = byId[it.id];
                            if (!!it.missing === !!m.missing
                                && !!it.isDir === !!m.isDir
                                && Number(it.size || 0) === Number(m.size || 0)
                                && String(it.sizeText || "") === String(m.sizeText || "")
                                && Number(it.width || 0) === Number(m.width || 0)
                                && Number(it.height || 0) === Number(m.height || 0)
                                && String(it.dimText || "") === String(m.dimText || "")) {
                                return it;
                            }
                            changed = true;
                            return Object.assign({}, it, {
                                missing: !!m.missing,
                                isDir: !!m.isDir,
                                size: Number(m.size || 0),
                                sizeText: String(m.sizeText || ""),
                                width: Number(m.width || 0),
                                height: Number(m.height || 0),
                                dimText: String(m.dimText || "")
                            });
                        });
                        if (changed) {
                            root.shelfItems = updated;
                            root.persistShelf();
                        }
                    }
                } catch (_) {}
            }
        }
        onExited: {
            if (root._shelfProbePending) {
                root._shelfProbePending = false;
                shelfProbeDebounce.restart();
            }
        }
    }
    Process {
        id: shelfTitleProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(this.text.trim());
                    if (res && res.id) {
                        const gotTitle = res.ok && res.title ? String(res.title).trim() : "";
                        let changed = false;
                        const updated = root.shelfItems.map(it => {
                            if (!it || it.id !== res.id || it.kind !== "url") return it;
                            changed = true;
                            return Object.assign({}, it, {
                                title: gotTitle || it.title,
                                fetchedTitle: true
                            });
                        });
                        if (changed) {
                            root.shelfItems = updated;
                            root.persistShelf();
                        }
                    }
                } catch (_) {}
            }
        }
        onExited: root._pumpShelfTitleQueue()
    }
    Process {
        id: shelfZipProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.shelfZipping = false;
                try {
                    const res = JSON.parse(this.text.trim());
                    if (res && res.ok && res.path) {
                        root.addShelfFilePath(res.path, "application/zip");
                        const msg = "ZIP作成: " + (res.name || "archive.zip") + (res.sizeText ? (" (" + res.sizeText + ")") : "");
                        root.shelfZipDone(true, res.path, msg);
                        root.shelfActivity(msg);
                    } else {
                        const err = (res && res.error) ? String(res.error) : "ZIP作成に失敗しました";
                        root.shelfZipDone(false, "", err);
                    }
                } catch (_) {
                    root.shelfZipDone(false, "", "ZIP作成に失敗しました");
                }
            }
        }
        onExited: {
            if (root.shelfZipping) root.shelfZipping = false;
        }
    }

    function setShelfAutoPop(enabled) {
        shelfSaved.autoPop = !!enabled;
        shelfSaved.setValue("autoPop", shelfSaved.autoPop);
        shelfSaved.sync();
    }
    function setShelfViewMode(mode) {
        shelfSaved.viewMode = mode === "grid" ? "grid" : "list";
        shelfSaved.setValue("viewMode", shelfSaved.viewMode);
        shelfSaved.sync();
    }
    function setShelfAutoAddCapture(enabled) {
        shelfSaved.autoAddCapture = !!enabled;
        shelfSaved.setValue("autoAddCapture", shelfSaved.autoAddCapture);
        shelfSaved.sync();
    }
    function pushShelfUndo(removedList, label) {
        if (!removedList || removedList.length === 0) return;
        shelfUndoItems = removedList.map(it => Object.assign({}, it));
        shelfUndoLabel = label || (removedList.length === 1
            ? ("「" + String(removedList[0].title || "項目").slice(0, 22) + "」を削除")
            : (removedList.length + " 件を削除"));
        shelfUndoNonce = shelfUndoNonce + 1;
        shelfUndoVisible = true;
        shelfUndoTimer.restart();
    }
    function dismissShelfUndo() {
        shelfUndoTimer.stop();
        shelfUndoVisible = false;
        shelfUndoItems = [];
        shelfUndoLabel = "";
    }
    function undoShelfRemove() {
        if (!shelfUndoItems || shelfUndoItems.length === 0) return;
        const existingKeys = {};
        for (let i = 0; i < shelfItems.length; ++i) {
            const x = shelfItems[i];
            if (x) existingKeys[x.kind + "::" + (x.path || x.value || x.id)] = true;
        }
        const restored = [];
        for (let i = 0; i < shelfUndoItems.length; ++i) {
            const r = shelfUndoItems[i];
            if (!r) continue;
            const k = r.kind + "::" + (r.path || r.value || r.id);
            if (!existingKeys[k]) restored.push(r);
        }
        shelfItems = sortShelf([...restored, ...shelfItems]);
        persistShelf();
        dismissShelfUndo();
        scheduleShelfProbe();
    }
    function scheduleShelfProbe() {
        if (shelfProbeProc.running) {
            _shelfProbePending = true;
            return;
        }
        shelfProbeDebounce.restart();
    }
    function refreshShelfMeta() {
        scheduleShelfProbe();
        for (let i = 0; i < shelfItems.length; ++i) {
            const it = shelfItems[i];
            if (it && it.kind === "url" && !it.fetchedTitle && it.value) {
                queueShelfTitleFetch(it.id, it.value);
            }
        }
    }
    function _runShelfProbe() {
        const targets = [];
        for (let i = 0; i < shelfItems.length; ++i) {
            const it = shelfItems[i];
            if (it && (it.kind === "file" || it.kind === "image") && it.path) {
                targets.push({ id: it.id, kind: it.kind, path: it.path, isDir: !!it.isDir });
            }
        }
        if (targets.length === 0) return;
        if (shelfProbeProc.running) {
            _shelfProbePending = true;
            return;
        }
        shelfProbeProc.command = [
            "python3",
            Quickshell.env("HOME") + "/.config/quickshell/main/shelf-helper.py",
            "probe",
            "--items-b64",
            toUtf8Base64(JSON.stringify(targets))
        ];
        shelfProbeProc.running = true;
    }
    function queueShelfTitleFetch(id, url) {
        if (!id || !url || !/^https?:\/\//i.test(url)) return;
        for (let i = 0; i < _shelfTitleQueue.length; ++i) {
            if (_shelfTitleQueue[i].id === id) return;
        }
        _shelfTitleQueue = [..._shelfTitleQueue, { id: id, url: url }];
        _pumpShelfTitleQueue();
    }
    function _pumpShelfTitleQueue() {
        if (shelfTitleProc.running || _shelfTitleQueue.length === 0) return;
        const next = _shelfTitleQueue[0];
        _shelfTitleQueue = _shelfTitleQueue.slice(1);
        shelfTitleProc.command = [
            "python3",
            Quickshell.env("HOME") + "/.config/quickshell/main/shelf-helper.py",
            "fetch-title",
            "--id", String(next.id),
            "--url", String(next.url)
        ];
        shelfTitleProc.running = true;
    }
    function zipShelfItems(ids) {
        if (shelfZipping || !ids || ids.length === 0) return false;
        const idSet = {};
        for (let i = 0; i < ids.length; ++i) idSet[ids[i]] = true;
        const paths = [];
        for (let i = 0; i < shelfItems.length; ++i) {
            const it = shelfItems[i];
            if (it && idSet[it.id] && (it.kind === "file" || it.kind === "image") && it.path && !it.missing) {
                paths.push(it.path);
            }
        }
        if (paths.length === 0) {
            shelfZipDone(false, "", "ZIP化できるファイルがありません");
            return false;
        }
        shelfZipping = true;
        shelfZipProc.command = [
            "python3",
            Quickshell.env("HOME") + "/.config/quickshell/main/shelf-helper.py",
            "zip",
            "--paths-b64",
            toUtf8Base64(JSON.stringify(paths))
        ];
        shelfZipProc.running = true;
        return true;
    }
    property string _lastClaimedTodoId: ""
    signal externalTodoAdded(var item)
    function claimTodoSave(todoId) {
        if (!todoId || _lastClaimedTodoId === todoId) return false;
        _lastClaimedTodoId = todoId;
        return true;
    }
    function toUtf8Base64(str) {
        const s = encodeURIComponent(String(str || ""));
        const bytes = [];
        for (let i = 0; i < s.length; ++i) {
            if (s[i] === "%") {
                bytes.push(parseInt(s.slice(i + 1, i + 3), 16));
                i += 2;
            } else {
                bytes.push(s.charCodeAt(i));
            }
        }
        return Qt.btoa(new Uint8Array(bytes));
    }
    function sortShelf(list) {
        const pinned = list.filter(item => item && item.pinned);
        const unpinned = list.filter(item => item && !item.pinned).slice(0, 40);
        return [...pinned, ...unpinned];
    }
    function persistShelf() {
        const json = JSON.stringify(shelfItems);
        shelfSaved.itemsJson = json;
        shelfSaved.setValue("itemsJson", json);
        shelfSaved.sync();
    }
    function hydrateShelf() {
        try {
            const arr = JSON.parse(shelfSaved.itemsJson || "[]");
            if (!Array.isArray(arr)) return;
            const valid = arr.filter(it => it && it.id && it.kind && (it.value || it.path || it.title));
            shelfItems = sortShelf(valid);
        } catch (_) {
            shelfItems = [];
        }
        scheduleShelfProbe();
    }
    function decodeFileUrl(raw) {
        let s = String(raw || "").trim();
        if (s.startsWith("file://localhost")) s = s.slice("file://localhost".length);
        else if (s.startsWith("file://")) s = s.slice("file://".length);
        try { return decodeURIComponent(s); }
        catch (_) { return s; }
    }
    function isImagePath(filePath) {
        return /\.(png|jpe?g|webp|gif|bmp|svg|avif)$/i.test(String(filePath || ""));
    }
    function isVideoPath(filePath) {
        return /\.(mp4|mkv|webm|mov|avi|m4v)$/i.test(String(filePath || ""));
    }
    function mimeForPath(filePath) {
        const lower = String(filePath || "").toLowerCase();
        if (lower.endsWith(".jpg") || lower.endsWith(".jpeg")) return "image/jpeg";
        if (lower.endsWith(".webp")) return "image/webp";
        if (lower.endsWith(".gif")) return "image/gif";
        if (lower.endsWith(".bmp")) return "image/bmp";
        if (lower.endsWith(".svg")) return "image/svg+xml";
        if (lower.endsWith(".avif")) return "image/avif";
        if (lower.endsWith(".mp4")) return "video/mp4";
        if (lower.endsWith(".webm")) return "video/webm";
        if (lower.endsWith(".mkv")) return "video/x-matroska";
        if (lower.endsWith(".zip")) return "application/zip";
        return "image/png";
    }
    function shortenHomeDir(dirPath) {
        const home = Quickshell.env("HOME") || "";
        const s = String(dirPath || "");
        if (home && s === home) return "~";
        if (home && s.startsWith(home + "/")) return "~" + s.slice(home.length);
        return s;
    }
    function upsertShelfItem(item) {
        if (!item || !item.kind) return false;
        const matchKey = item.path || item.value || "";
        if (!matchKey) return false;
        const existing = shelfItems.find(x => x && x.kind === item.kind && (x.path || x.value) === matchKey);
        const norm = Object.assign({}, existing || {}, item, {
            id: existing ? existing.id : ("sh_" + Date.now() + "_" + Math.floor(Math.random() * 100000)),
            pinned: existing ? !!existing.pinned : !!item.pinned,
            time: Qt.formatTime(new Date(), "HH:mm")
        });
        if (existing && existing.fetchedTitle && norm.kind === "url") {
            norm.title = existing.title;
            norm.fetchedTitle = true;
        }
        const rest = shelfItems.filter(x => !(x && x.kind === norm.kind && (x.path || x.value) === matchKey));
        shelfItems = sortShelf([norm, ...rest]);
        persistShelf();
        if ((norm.kind === "file" || norm.kind === "image") && norm.path) {
            scheduleShelfProbe();
        } else if (norm.kind === "url" && !norm.fetchedTitle && norm.value) {
            queueShelfTitleFetch(norm.id, norm.value);
        }
        return true;
    }
    function addShelfFilePath(rawPath, mimeHint) {
        let p = String(rawPath || "").trim();
        if (!p) return false;
        const isDir = p.length > 1 && p.endsWith("/");
        if (isDir) p = p.replace(/\/+$/, "");
        const slash = p.lastIndexOf("/");
        const baseName = slash >= 0 ? p.slice(slash + 1) : p;
        const parentDir = slash > 0 ? p.slice(0, slash) : "/";
        const isImg = !isDir && (isImagePath(p) || (mimeHint && String(mimeHint).startsWith("image/")));
        const isVid = !isDir && !isImg && (isVideoPath(p) || (mimeHint && String(mimeHint).startsWith("video/")));
        return upsertShelfItem({
            kind: isImg ? "image" : "file",
            title: baseName || p,
            subtitle: shortenHomeDir(parentDir),
            path: p,
            value: p,
            mime: isImg ? (mimeHint || mimeForPath(p)) : (isVid ? (mimeHint || mimeForPath(p)) : (mimeHint || "")),
            isDir: isDir,
            isVideo: isVid,
            missing: false
        });
    }
    function addShelfUrls(urls) {
        if (!urls || urls.length === 0) return false;
        let added = false;
        for (let i = 0; i < urls.length; ++i) {
            const raw = String(urls[i] || "").trim();
            if (!raw) continue;
            if (raw.startsWith("file://")) {
                if (addShelfFilePath(decodeFileUrl(raw))) added = true;
            } else if (/^https?:\/\/\S+$/i.test(raw)) {
                const m = raw.match(/^https?:\/\/([^\/?#]+)([^\s]*)$/i);
                const host = m ? m[1].replace(/^www\./i, "") : raw;
                const rest = m ? m[2].replace(/\/$/, "") : "";
                const label = rest && rest.length > 1 ? (host + rest) : host;
                if (upsertShelfItem({
                    kind: "url",
                    title: label.length > 96 ? (label.slice(0, 95) + "…") : label,
                    subtitle: host,
                    value: raw
                })) added = true;
            } else if (raw.startsWith("/")) {
                if (addShelfFilePath(raw)) added = true;
            } else {
                if (addShelfText(raw)) added = true;
            }
        }
        return added;
    }
    function addShelfText(text) {
        const raw = String(text || "").trim();
        if (!raw) return false;
        const lines = raw.split(/\r?\n/).map(l => l.trim()).filter(Boolean);
        if (lines.length > 0 && lines.every(l => l.startsWith("file://"))) {
            return addShelfUrls(lines);
        }
        if (lines.length === 1 && /^https?:\/\/\S+$/i.test(lines[0])) {
            return addShelfUrls([lines[0]]);
        }
        if (lines.length === 1 && /^\/[^\s\0]+$/.test(lines[0])) {
            return addShelfFilePath(lines[0]);
        }
        const clipped = raw.slice(0, 65536);
        const firstLine = (lines[0] || clipped).slice(0, 160);
        const sub = lines.length > 1
            ? (lines.length + " lines · " + clipped.length + " chars")
            : (clipped.length + " chars");
        return upsertShelfItem({
            kind: "text",
            title: firstLine,
            subtitle: sub,
            value: clipped
        });
    }
    function addShelfFromClipboard() {
        const entry = latestClipboardEntry || (clipboardHistory.length > 0 ? clipboardHistory[0] : null);
        if (entry) {
            if (entry.type === "image" && entry.path) {
                return addShelfFilePath(entry.path, entry.mime || "image/png");
            }
            if (entry.type === "text" && entry.text && entry.text.trim()) {
                return addShelfText(entry.text);
            }
        }
        const clip = String(Quickshell.clipboardText || "").trim();
        if (clip) return addShelfText(clip);
        return false;
    }
    function togglePinShelfItem(id) {
        if (!id) return;
        shelfItems = sortShelf(shelfItems.map(it => it && it.id === id ? Object.assign({}, it, { pinned: !it.pinned }) : it));
        persistShelf();
    }
    function updateShelfTextItem(id, newText) {
        const raw = String(newText || "").trim();
        if (!id || !raw) return false;
        const clipped = raw.slice(0, 65536);
        const lines = clipped.split(/\r?\n/).map(l => l.trim()).filter(Boolean);
        const firstLine = (lines[0] || clipped).slice(0, 160);
        const sub = lines.length > 1
            ? (lines.length + " lines · " + clipped.length + " chars")
            : (clipped.length + " chars");
        let changed = false;
        shelfItems = shelfItems.map(it => {
            if (!it || it.id !== id) return it;
            changed = true;
            return Object.assign({}, it, {
                title: firstLine,
                subtitle: sub,
                value: clipped,
                time: Qt.formatTime(new Date(), "HH:mm")
            });
        });
        if (changed) persistShelf();
        return changed;
    }
    function removeShelfItem(id, undoLabel) {
        if (!id) return;
        const target = shelfItems.find(it => it && it.id === id);
        if (!target) return;
        shelfItems = shelfItems.filter(it => it && it.id !== id);
        persistShelf();
        pushShelfUndo([target], undoLabel || ("「" + String(target.title || "項目").slice(0, 22) + "」を削除"));
    }
    function removeShelfItems(ids, undoLabel) {
        if (!ids || ids.length === 0) return 0;
        const idSet = {};
        for (let i = 0; i < ids.length; ++i) idSet[ids[i]] = true;
        const removed = shelfItems.filter(it => it && idSet[it.id]);
        if (removed.length === 0) return 0;
        shelfItems = shelfItems.filter(it => it && !idSet[it.id]);
        persistShelf();
        pushShelfUndo(removed, undoLabel || (removed.length === 1
            ? ("「" + String(removed[0].title || "項目").slice(0, 22) + "」を削除")
            : (removed.length + " 件を削除")));
        return removed.length;
    }
    function popShelfItemsAfterDrag(ids) {
        if (!shelfAutoPop || !ids || ids.length === 0) return 0;
        const idSet = {};
        for (let i = 0; i < ids.length; ++i) idSet[ids[i]] = true;
        const popped = shelfItems.filter(it => it && idSet[it.id] && !it.pinned);
        if (popped.length === 0) return 0;
        const popSet = {};
        for (let i = 0; i < popped.length; ++i) popSet[popped[i].id] = true;
        shelfItems = shelfItems.filter(it => it && !popSet[it.id]);
        persistShelf();
        pushShelfUndo(popped, popped.length === 1
            ? ("「" + String(popped[0].title || "項目").slice(0, 20) + "」を棚から移動")
            : (popped.length + " 件を棚から移動"));
        return popped.length;
    }
    function clearShelf() {
        const removed = shelfItems.filter(it => it && !it.pinned);
        if (removed.length === 0) return;
        shelfItems = shelfItems.filter(it => it && it.pinned);
        persistShelf();
        pushShelfUndo(removed, removed.length + " 件をクリアしました");
    }
    function sendShelfItemToDailyNote(item) {
        if (!item) return;
        let line = "";
        if (item.kind === "url") {
            const label = String(item.title || item.value || "").replace(/[\[\]]/g, "");
            line = "- [" + label + "](" + String(item.value || "") + ")";
        } else if ((item.kind === "file" || item.kind === "image") && item.path) {
            line = "- " + String(item.title || item.path) + " (`" + String(item.path) + "`)";
        } else {
            const txt = String(item.value || item.title || "").trim();
            if (!txt) return;
            line = "- " + txt.split(/\r?\n/).join("\n  ");
        }
        Quickshell.execDetached([
            "python3",
            Quickshell.env("HOME") + "/.config/quickshell/main/notes-helper.py",
            "append-daily",
            "--b64",
            toUtf8Base64(line)
        ]);
    }
    function sendShelfItemToTodo(item) {
        if (!item) return;
        let txt = "";
        if (item.kind === "url") {
            txt = String(item.value || item.title || "").trim();
        } else if ((item.kind === "file" || item.kind === "image") && item.path) {
            txt = String(item.title || item.path) + " (" + shortenHomeDir(item.path) + ")";
        } else {
            txt = String(item.value || item.title || "").replace(/\s+/g, " ").trim();
        }
        if (!txt) return;
        if (txt.length > 200) txt = txt.slice(0, 199) + "…";
        const todo = {
            id: "t_" + Date.now() + "_" + Math.floor(Math.random() * 10000),
            text: txt,
            done: false,
            priority: "normal",
            subs: []
        };
        externalTodoAdded(todo);
    }
    readonly property alias settingsController: settings
    readonly property bool desktopClock: settings.desktopClock
    function setDesktopClock(enabled) { settings.desktopClock = enabled; }
    readonly property bool desktopIcons: settings.desktopIcons
    function setDesktopIcons(enabled) { settings.desktopIcons = enabled; }
    property alias showTray: settings.showTray
    property alias showTaskbar: settings.showTaskbar
    property alias taskbarCurrentMonitorOnly: settings.taskbarCurrentMonitorOnly
    property alias superKeyAction: settings.superKeyAction
    property alias imeCenterOsd: settings.imeCenterOsd
    function setSuperKeyAction(mode) { settings.setSuperKeyAction(mode); }
    readonly property string wallpaperPath: settings.wallpaper
    readonly property bool wallpaperMuted: settings.wallpaperMuted
    readonly property int wallpaperFps: settings.wallpaperFps
    function setWallpaper(path) { settings.setWallpaper(path); }
    function setWallpaperMuted(muted) { settings.setWallpaperMuted(muted); }
    function setWallpaperFps(fps) { settings.setWallpaperFps(fps); }
    function openSettings(screen) { settings.open(screen); }
    function openSettingsPage(screen, pageIndex) { settings.page = pageIndex; settings.open(screen); }
    function openSystemInfo(screen) { openSettingsPage(screen, 5); }

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property int volumePercent: sink && sink.audio ? Math.round(sink.audio.volume * 100) : 0
    readonly property bool volumeMuted: sink && sink.audio ? sink.audio.muted : false
    readonly property bool volumeAvailable: !!(sink && sink.audio)
    readonly property var audioSource: Pipewire.defaultAudioSource
    readonly property bool micMuted: audioSource && audioSource.audio ? audioSource.audio.muted : false
    readonly property bool micAvailable: !!(audioSource && audioSource.audio)
    function toggleMicMute() {
        Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"]);
    }

    // Shared Focus Timer (Pomodoro engine) & Sub-second Stopwatch with Laps
    Settings {
        id: timerSaved
        location: "file://" + Quickshell.env("HOME") + "/.config/quickshell/main/daily-tools.ini"
        category: "Timer"
        property bool autoCycle: false
        property bool soundEnabled: true
        property int completedToday: 0
        property string completedDate: ""
        property int focusMins: 25
        property int shortBreakMins: 5
        property int longBreakMins: 15
    }
    property double focusTimerStarted: 0
    property double focusTimerRemaining: 0
    property double focusTimerTotal: 0
    property string focusTimerLabel: "Focus"
    property string focusTimerMode: "focus" // "focus" | "shortBreak" | "longBreak" | "custom"
    property string focusTimerTask: ""
    property int pomodoroRound: 0 // 0..3 inside 4-round cycle
    property alias pomodoroAutoCycle: timerSaved.autoCycle
    property alias timerSoundEnabled: timerSaved.soundEnabled
    property alias pomodoroCompletedToday: timerSaved.completedToday
    property double focusTimerNow: Date.now()
    readonly property bool focusTimerRunning: focusTimerStarted > 0
    readonly property int focusTimerSeconds: Math.max(0, Math.ceil((focusTimerRemaining + (focusTimerStarted ? focusTimerStarted - focusTimerNow : 0)) / 1000))
    readonly property bool focusTimerActive: focusTimerRunning || focusTimerRemaining > 0
    readonly property real focusTimerProgress: focusTimerTotal > 0
        ? Math.max(0, Math.min(1, (focusTimerRemaining + (focusTimerStarted ? focusTimerStarted - focusTimerNow : 0)) / focusTimerTotal))
        : 0

    property double stopwatchStarted: 0
    property double stopwatchElapsedMs: 0
    property var stopwatchLaps: []
    readonly property bool stopwatchRunning: stopwatchStarted > 0
    readonly property double stopwatchMs: stopwatchElapsedMs + (stopwatchStarted ? Math.max(0, focusTimerNow - stopwatchStarted) : 0)
    readonly property int stopwatchSeconds: Math.floor(stopwatchMs / 1000)

    function syncPomodoroDate() {
        const today = Qt.formatDate(new Date(), "yyyy-MM-dd");
        if (timerSaved.completedDate !== today) {
            timerSaved.completedDate = today;
            timerSaved.completedToday = 0;
            timerSaved.setValue("completedDate", today);
            timerSaved.setValue("completedToday", 0);
            timerSaved.sync();
        }
    }
    function setPomodoroAutoCycle(enabled) {
        timerSaved.autoCycle = !!enabled;
        timerSaved.setValue("autoCycle", timerSaved.autoCycle);
        timerSaved.sync();
    }
    function setTimerSoundEnabled(enabled) {
        timerSaved.soundEnabled = !!enabled;
        timerSaved.setValue("soundEnabled", timerSaved.soundEnabled);
        timerSaved.sync();
    }
    function formatTimerClock(seconds) {
        const s = Math.max(0, Math.floor(Number(seconds) || 0));
        const h = Math.floor(s / 3600);
        const m = Math.floor((s % 3600) / 60);
        const r = s % 60;
        if (h > 0) return h + ":" + String(m).padStart(2, "0") + ":" + String(r).padStart(2, "0");
        return String(m).padStart(2, "0") + ":" + String(r).padStart(2, "0");
    }
    function formatStopwatchMs(ms) {
        const total = Math.max(0, Math.floor(Number(ms) || 0));
        const cs = Math.floor((total % 1000) / 10);
        const s = Math.floor(total / 1000) % 60;
        const m = Math.floor(total / 60000) % 60;
        const h = Math.floor(total / 3600000);
        const core = String(m).padStart(2, "0") + ":" + String(s).padStart(2, "0") + "." + String(cs).padStart(2, "0");
        return h > 0 ? (h + ":" + core) : core;
    }
    function startFocusTimer(minutes, label, mode, taskTitle) {
        const mins = Math.max(0.05, Math.min(240, Number(minutes) || 0));
        const ms = Math.round(mins * 60000);
        focusTimerTotal = ms;
        focusTimerRemaining = ms;
        focusTimerMode = mode || (label === "Break" ? "shortBreak" : (mins <= 10 ? "shortBreak" : "focus"));
        focusTimerLabel = label || (focusTimerMode === "shortBreak" ? "Break" : (focusTimerMode === "longBreak" ? "Long Break" : "Focus"));
        if (taskTitle !== undefined) focusTimerTask = String(taskTitle || "").trim();
        focusTimerNow = Date.now();
        focusTimerStarted = focusTimerNow;
    }
    function startFocusTimerSeconds(totalSeconds, label, mode, taskTitle) {
        const secs = Math.max(5, Math.min(14400, Math.round(Number(totalSeconds) || 0)));
        const ms = secs * 1000;
        focusTimerTotal = ms;
        focusTimerRemaining = ms;
        focusTimerMode = mode || "custom";
        focusTimerLabel = label || "Timer";
        if (taskTitle !== undefined) focusTimerTask = String(taskTitle || "").trim();
        focusTimerNow = Date.now();
        focusTimerStarted = focusTimerNow;
    }
    function pauseFocusTimer() {
        if (!focusTimerRunning) return;
        focusTimerNow = Date.now();
        focusTimerRemaining = Math.max(0, focusTimerRemaining - (focusTimerNow - focusTimerStarted));
        focusTimerStarted = 0;
    }
    function resumeFocusTimer() {
        if (focusTimerRunning || focusTimerRemaining <= 0) return;
        focusTimerNow = Date.now();
        focusTimerStarted = focusTimerNow;
    }
    function toggleFocusTimerPause() {
        if (focusTimerRunning) pauseFocusTimer();
        else if (focusTimerRemaining > 0) resumeFocusTimer();
    }
    function adjustFocusTimer(deltaMinutes) {
        const deltaMs = Math.round((Number(deltaMinutes) || 0) * 60000);
        if (deltaMs === 0) return;
        focusTimerNow = Date.now();
        if (focusTimerRunning) {
            const current = Math.max(0, focusTimerRemaining - (focusTimerNow - focusTimerStarted));
            const next = Math.max(0, current + deltaMs);
            if (next <= 0) { stopFocusTimer(); return; }
            focusTimerRemaining = next;
            focusTimerStarted = focusTimerNow;
            focusTimerTotal = Math.max(focusTimerTotal, next);
        } else if (focusTimerRemaining > 0) {
            const next = Math.max(0, focusTimerRemaining + deltaMs);
            if (next <= 0) { stopFocusTimer(); return; }
            focusTimerRemaining = next;
            focusTimerTotal = Math.max(focusTimerTotal, next);
        } else if (deltaMinutes > 0) {
            startFocusTimer(deltaMinutes, "Timer", "custom");
        }
    }
    function stopFocusTimer() {
        focusTimerStarted = 0;
        focusTimerRemaining = 0;
        focusTimerTotal = 0;
    }
    function handleTimerCompleted() {
        const finishedLabel = focusTimerLabel || "Timer";
        const finishedMode = focusTimerMode;
        const linkedTask = focusTimerTask;
        if (timerSaved.soundEnabled) {
            Quickshell.execDetached(["paplay", "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"]);
        }
        if (finishedMode === "focus") {
            syncPomodoroDate();
            timerSaved.completedToday = (timerSaved.completedToday || 0) + 1;
            timerSaved.setValue("completedToday", timerSaved.completedToday);
            timerSaved.sync();
            const nextRound = (pomodoroRound + 1) % 4;
            const isLong = nextRound === 0;
            pomodoroRound = nextRound;
            const body = (linkedTask ? ("「" + linkedTask + "」完了 · ") : "")
                + (timerSaved.autoCycle
                    ? (isLong ? "長い休憩 (" + timerSaved.longBreakMins + "m) を開始" : "休憩 (" + timerSaved.shortBreakMins + "m) を開始")
                    : "休憩しましょう");
            Quickshell.execDetached(["notify-send", finishedLabel + " finished", body]);
            if (timerSaved.autoCycle) {
                startFocusTimer(
                    isLong ? timerSaved.longBreakMins : timerSaved.shortBreakMins,
                    isLong ? "Long Break" : "Break",
                    isLong ? "longBreak" : "shortBreak",
                    linkedTask
                );
            } else {
                stopFocusTimer();
            }
        } else {
            const body = timerSaved.autoCycle
                ? ("次の Focus (" + timerSaved.focusMins + "m) を開始")
                : (finishedMode === "custom" ? "タイマーが終了しました" : "Back to focus!");
            Quickshell.execDetached(["notify-send", finishedLabel + " finished", body]);
            if (timerSaved.autoCycle && (finishedMode === "shortBreak" || finishedMode === "longBreak")) {
                startFocusTimer(timerSaved.focusMins, "Focus", "focus", linkedTask);
            } else {
                stopFocusTimer();
            }
        }
    }
    function toggleStopwatch() {
        focusTimerNow = Date.now();
        if (stopwatchStarted) {
            stopwatchElapsedMs = stopwatchMs;
            stopwatchStarted = 0;
        } else {
            stopwatchStarted = focusTimerNow;
        }
    }
    function recordStopwatchLap() {
        focusTimerNow = Date.now();
        const total = stopwatchMs;
        if (total <= 0) return;
        const prevTotal = stopwatchLaps.length > 0 ? stopwatchLaps[0].totalMs : 0;
        const split = Math.max(0, total - prevTotal);
        const lap = { num: stopwatchLaps.length + 1, splitMs: split, totalMs: total };
        stopwatchLaps = [lap, ...stopwatchLaps].slice(0, 100);
    }
    function resetStopwatch() {
        stopwatchStarted = 0;
        stopwatchElapsedMs = 0;
        stopwatchLaps = [];
    }
    Timer {
        interval: root.stopwatchRunning ? 33 : 250
        repeat: true
        running: root.focusTimerRunning || root.stopwatchRunning
        onTriggered: {
            root.focusTimerNow = Date.now();
            if (root.focusTimerRunning && root.focusTimerSeconds === 0) {
                root.handleTimerCompleted();
            }
        }
    }

    // Keep Awake (Caffeine via systemd-inhibit — zero extra dependencies)
    property bool caffeineActive: false
    Process {
        id: caffeineProcess
        running: root.caffeineActive
        command: ["systemd-inhibit", "--what=idle:sleep", "--who=HaDE", "--why=Keep Awake (Quick Tools)", "sleep", "infinity"]
        onExited: if (root.caffeineActive) root.caffeineActive = false
    }
    function toggleCaffeine() {
        caffeineActive = !caffeineActive;
    }

    // Night Light (Hyprland built-in screen_shader — zero extra dependencies)
    property bool nightLightActive: false
    readonly property string nightLightShaderPath: Quickshell.env("HOME") + "/.config/quickshell/main/nightlight.frag"
    Process {
        id: nightLightCheck
        command: ["hyprctl", "getoption", "decoration:screen_shader"]
        stdout: StdioCollector {
            onStreamFinished: root.nightLightActive = this.text.includes("nightlight.frag")
        }
    }
    function setNightLight(enabled) {
        const want = !!enabled;
        nightLightActive = want;
        const shader = want ? nightLightShaderPath : "";
        if (Hyprland.usingLua) {
            const escaped = shader.replace(/\\/g, "\\\\").replace(/"/g, "\\\"");
            Quickshell.execDetached(["hyprctl", "eval", "hl.config({decoration={screen_shader=\"" + escaped + "\"}})"]);
        } else {
            Quickshell.execDetached(["hyprctl", "keyword", "decoration:screen_shader", shader || "[[EMPTY]]"]);
        }
    }
    function toggleNightLight() {
        setNightLight(!nightLightActive);
    }
    property string networkLabel: "OFF"
    property string weatherTemp: ""
    property string weatherDescription: ""
    property var weatherDetails: ({ feelsLike: "", humidity: "", windKmph: "", windDir: "", pressure: "", uvIndex: "", visibility: "", cloudcover: "", sunrise: "", sunset: "", sunriseMin: 360, sunsetMin: 1080, maxTemp: "", minTemp: "", rainChance: "", updatedAt: "", hourly: [], daily: [] })
    property var notificationScreen: null
    property bool selectingNotificationScreen: false
    readonly property string weatherIcon: {
        const condition = weatherDescription.toLowerCase();
        if (/thunder|storm/.test(condition)) return "weather-storm-symbolic";
        if (/snow|sleet|blizzard|ice/.test(condition)) return "weather-snow-symbolic";
        if (/rain|drizzle|shower/.test(condition)) return "weather-showers-symbolic";
        if (/fog|mist/.test(condition)) return "weather-fog-symbolic";
        if (/overcast|cloudy/.test(condition)) return "weather-overcast-symbolic";
        if (/cloud/.test(condition)) return "weather-few-clouds-symbolic";
        return "weather-clear-symbolic";
    }

    function refreshWeather() {
        weatherProcess.running = false;
        weatherTemp = "";
        weatherDescription = "";
        if (settings.weatherCity.trim()) weatherProcess.running = true;
    }

    Launcher {
        id: launcher
        taskbarController: sharedTaskbar
        shellState: root
    }


    ClipboardPopup {
        id: clipboardPopup
        shellState: root
    }

    PolkitDialog {
        id: polkitDialog
    }

    CaptureOverlay {
        id: captureOverlay
        shellState: root
    }
    readonly property bool captureOverlayActive: captureOverlay.active
    readonly property bool recordingActive: captureOverlay.recordingActive
    readonly property int recordingSeconds: captureOverlay.recordingSeconds
    function openCapture(mode) { captureOverlay.open(mode); }
    function toggleRecording() { captureOverlay.toggleRecord(); }
    function stopRecording() { captureOverlay.stopRecording(); }

    TaskbarController { id: sharedTaskbar }

    WorkspaceOverview {
        id: workspaceOverview
        shellState: root
        launcherController: launcher
        actionHubController: actionHub
    }

    Win11AltTab {
        id: altTabSwitcher
        shellState: root
    }

    ActionHub {
        id: actionHub
        shellState: root
        launcherController: launcher
        clipboardController: clipboardPopup
        overviewController: workspaceOverview
    }

    IpcHandler {
        target: "superaction"
        function toggle(): void {
            if (workspaceOverview.opened) workspaceOverview.closeOverview();
            if (actionHub.opened) actionHub.closeHub();
            launcher.toggleLauncher(false);
        }
        function overview(): void { workspaceOverview.toggle(); }
        function actionhub(): void { actionHub.toggle(); }
        function mode(): string { return settings.superKeyAction || "start"; }
        function setMode(nextMode: string): void {
            if (nextMode === "overview" || nextMode === "actionhub" || nextMode === "none") {
                settings.setSuperKeyAction(nextMode);
            }
        }
    }

    IpcHandler {
        target: "taskbarStatus"
        function entries(): string { return JSON.stringify(sharedTaskbar.entries.map(e => ({id: e.id, count: e.windows.length}))); }
    }
    SettingsWindow {
        id: settings
        shellState: root
        volumePercent: root.volumePercent
        volumeMuted: root.volumeMuted
        volumeAvailable: root.volumeAvailable
        onWeatherCityChanged: root.refreshWeather()
    }

    IpcHandler {
        target: "wallpaper"
        function status(): string {
            const r = settings.resolvedWallpaper || {};
            return JSON.stringify({ path: settings.wallpaper, kind: r.kind || "none", source: r.source || "", title: r.title || "", muted: settings.wallpaperMuted, fps: settings.wallpaperFps, engineRunning: nativeWeEngine.running });
        }
        function set(path: string): void { settings.setWallpaper(path); }
    }

    // Single-process native OpenGL/EGL/libmpv Wallpaper Engine host (drives ALL monitors in 1 process!)
    property string runningNativeWeKey: ""
    function syncNativeWeEngine() {
        const r = settings.resolvedWallpaper || {};
        const k = r.kind || "";
        const src = r.source || "";
        const want = (k === "scene" || k === "video") && src.length > 0;
        if (!want) {
            runningNativeWeKey = "";
            if (nativeWeEngine.running) nativeWeEngine.running = false;
            return;
        }
        const fps = Math.max(10, Math.min(120, settings.wallpaperFps || 30));
        const muted = !!settings.wallpaperMuted;
        const key = k + "|" + src + "|" + fps + "|" + (muted ? "1" : "0");
        if (key === runningNativeWeKey && nativeWeEngine.running) return;
        runningNativeWeKey = key;

        const args = [
            Quickshell.env("HOME") + "/.config/quickshell/main/hade-we-engine",
            "--mode", k,
            "--source", src,
            "--fps", String(fps),
            muted ? "--muted" : "--audio"
        ];
        if (nativeWeEngine.running) {
            nativeWeRestartTimer.pendingCmd = args;
            nativeWeEngine.running = false;
            nativeWeRestartTimer.restart();
        } else {
            nativeWeEngine.command = args;
            nativeWeEngine.running = true;
        }
    }

    Timer {
        id: nativeWeRestartTimer
        interval: 60
        property var pendingCmd: []
        onTriggered: {
            const r = settings.resolvedWallpaper || {};
            if ((r.kind === "scene" || r.kind === "video") && pendingCmd.length > 0) {
                nativeWeEngine.command = pendingCmd;
                nativeWeEngine.running = true;
            }
        }
    }

    Process {
        id: nativeWeEngine
        stderr: StdioCollector {
            onStreamFinished: if (this.text.trim()) console.warn("[hade-we-engine]", this.text.trim())
        }
    }

    Connections {
        target: settings
        function onResolvedWallpaperChanged() { Qt.callLater(root.syncNativeWeEngine); }
        function onWallpaperMutedChanged() { Qt.callLater(root.syncNativeWeEngine); }
        function onWallpaperFpsChanged() { Qt.callLater(root.syncNativeWeEngine); }
    }

    Variants {
        model: Quickshell.screens
        Wallpaper {
            required property var modelData
            screen: modelData
            imagePath: settings.wallpaper
            resolved: settings.resolvedWallpaper
            muted: settings.wallpaperMuted
            targetFps: settings.wallpaperFps
            showClock: settings.desktopClock
            clockDate: clock.date
        }
    }

    Variants {
        model: Quickshell.screens
        DesktopIcons {
            required property var modelData
            screen: modelData
            shellState: root
            enabled: settings.desktopIcons
            leftDockOffset: root.pinnedToolsWidthFor(modelData)
        }
    }

    Process {
        id: weatherProcess
        command: ["curl", "-fsSL", "--max-time", "10", "https://wttr.in/" + encodeURIComponent(settings.weatherCity.trim()) + "?format=j1"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    const cur = d && d.current_condition && d.current_condition[0] ? d.current_condition[0] : null;
                    const days = d && Array.isArray(d.weather) ? d.weather : [];
                    const parseAmPm = (raw) => {
                        const m = String(raw || "").trim().match(/^(\d{1,2}):(\d{2})\s*(AM|PM)$/i);
                        if (!m) return { text: String(raw || ""), mins: -1 };
                        let h = parseInt(m[1], 10);
                        const min = parseInt(m[2], 10);
                        const ap = m[3].toUpperCase();
                        if (ap === "PM" && h < 12) h += 12;
                        if (ap === "AM" && h === 12) h = 0;
                        return {
                            text: String(h).padStart(2, "0") + ":" + String(min).padStart(2, "0"),
                            mins: h * 60 + min
                        };
                    };
                    const windDirJp = (code) => {
                        const map = {
                            N: "北", NNE: "北北東", NE: "北東", ENE: "東北東",
                            E: "東", ESE: "東南東", SE: "南東", SSE: "南南東",
                            S: "南", SSW: "南南西", SW: "南西", WSW: "西南西",
                            W: "西", WNW: "西北西", NW: "北西", NNW: "北北西"
                        };
                        return map[String(code || "").toUpperCase()] || String(code || "");
                    };
                    const jpDays = ["日", "月", "火", "水", "木", "金", "土"];
                    if (cur) {
                        const tC = cur.temp_C !== undefined ? String(cur.temp_C) : "";
                        root.weatherTemp = tC ? (tC + "°C") : "";
                        root.weatherDescription = (cur.weatherDesc && cur.weatherDesc[0] && cur.weatherDesc[0].value) ? String(cur.weatherDesc[0].value) : "";
                        const now = new Date();
                        const nowHour = now.getHours();
                        const slots = [];
                        for (let di = 0; di < Math.min(2, days.length) && slots.length < 6; ++di) {
                            const hList = days[di] && Array.isArray(days[di].hourly) ? days[di].hourly : [];
                            for (let hi = 0; hi < hList.length && slots.length < 6; ++hi) {
                                const h = hList[hi];
                                const hr = Math.floor((parseInt(h.time, 10) || 0) / 100);
                                if (di === 0 && hr + 2 < nowHour) continue;
                                const tempVal = h.tempC !== undefined ? parseInt(h.tempC, 10) : (parseInt(tC, 10) || 0);
                                slots.push({
                                    label: slots.length === 0 ? "現在" : (hr + "時"),
                                    temp: tempVal + "°",
                                    tempNum: tempVal,
                                    desc: (h.weatherDesc && h.weatherDesc[0] && h.weatherDesc[0].value) ? String(h.weatherDesc[0].value) : root.weatherDescription,
                                    rain: parseInt(h.chanceofrain, 10) || 0,
                                    humidity: h.humidity !== undefined ? String(h.humidity) : "",
                                    windKmph: h.windspeedKmph !== undefined ? String(h.windspeedKmph) : ""
                                });
                            }
                        }
                        const dailyList = [];
                        for (let di = 0; di < Math.min(3, days.length); ++di) {
                            const dayObj = days[di] || {};
                            const hList = Array.isArray(dayObj.hourly) ? dayObj.hourly : [];
                            let maxRain = 0;
                            for (let hi = 0; hi < hList.length; ++hi) {
                                const r = parseInt(hList[hi].chanceofrain, 10) || 0;
                                if (r > maxRain) maxRain = r;
                            }
                            const mid = hList[Math.min(4, Math.max(0, hList.length - 1))] || {};
                            const dayDesc = (mid.weatherDesc && mid.weatherDesc[0] && mid.weatherDesc[0].value) ? String(mid.weatherDesc[0].value) : root.weatherDescription;
                            let dayLabel = di === 0 ? "今日" : (di === 1 ? "明日" : "明後日");
                            if (dayObj.date) {
                                const parts = String(dayObj.date).split("-");
                                if (parts.length === 3) {
                                    const dt = new Date(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, parseInt(parts[2], 10));
                                    if (!isNaN(dt.getTime())) {
                                        const wdName = jpDays[dt.getDay()];
                                        dayLabel = di === 0 ? ("今日 (" + wdName + ")") : (di === 1 ? ("明日 (" + wdName + ")") : (parseInt(parts[1], 10) + "/" + parseInt(parts[2], 10) + " (" + wdName + ")"));
                                    }
                                }
                            }
                            dailyList.push({
                                label: dayLabel,
                                maxNum: parseInt(dayObj.maxtempC, 10) || 0,
                                minNum: parseInt(dayObj.mintempC, 10) || 0,
                                maxTemp: dayObj.maxtempC !== undefined ? String(dayObj.maxtempC) : "",
                                minTemp: dayObj.mintempC !== undefined ? String(dayObj.mintempC) : "",
                                rain: maxRain,
                                desc: dayDesc
                            });
                        }
                        const today = days[0] || {};
                        const astro = (today.astronomy && today.astronomy[0]) ? today.astronomy[0] : {};
                        const sr = parseAmPm(astro.sunrise);
                        const ss = parseAmPm(astro.sunset);
                        root.weatherDetails = {
                            feelsLike: cur.FeelsLikeC !== undefined ? String(cur.FeelsLikeC) : tC,
                            humidity: cur.humidity !== undefined ? String(cur.humidity) : "",
                            windKmph: cur.windspeedKmph !== undefined ? String(cur.windspeedKmph) : "",
                            windDir: windDirJp(cur.winddir16Point),
                            pressure: cur.pressure !== undefined ? String(cur.pressure) : "",
                            uvIndex: cur.uvIndex !== undefined ? String(cur.uvIndex) : "",
                            visibility: cur.visibility !== undefined ? String(cur.visibility) : "",
                            cloudcover: cur.cloudcover !== undefined ? String(cur.cloudcover) : "",
                            sunrise: sr.text,
                            sunset: ss.text,
                            sunriseMin: sr.mins >= 0 ? sr.mins : 360,
                            sunsetMin: ss.mins >= 0 ? ss.mins : 1080,
                            maxTemp: today.maxtempC !== undefined ? String(today.maxtempC) : "",
                            minTemp: today.mintempC !== undefined ? String(today.mintempC) : "",
                            rainChance: slots.length > 0 ? String(slots[0].rain) : "",
                            updatedAt: String(now.getHours()).padStart(2, "0") + ":" + String(now.getMinutes()).padStart(2, "0"),
                            hourly: slots,
                            daily: dailyList
                        };
                    }
                } catch (_) {}
            }
        }
    }
    Component.onCompleted: {
        root.refreshWeather();
        root.hydratePinnedClipboard();
        root.hydrateShelf();
        root.syncPomodoroDate();
        nightLightCheck.running = true;
    }
    Timer { interval: 1800000; repeat: true; running: settings.weatherCity.trim().length > 0; onTriggered: root.refreshWeather() }
    NotificationServer {
        id: notificationServer
        actionsSupported: true
        onNotification: function(notification) {
            root.notificationHistory = [{
                app: notification.appName || "Notification",
                title: notification.summary,
                body: notification.body,
                time: Qt.formatTime(new Date(), "HH:mm")
            }, ...root.notificationHistory].slice(0, 50);
            root.unreadNotifications++;
            if (root.doNotDisturb) {
                notification.tracked = true;
                notification.dismiss();
                return;
            }
            if (trackedNotifications.values.length === 0 && !root.selectingNotificationScreen) {
                root.selectingNotificationScreen = true;
                notificationMonitorProcess.running = true;
            }
            notification.tracked = true;
        }
    }

    Process {
        id: notificationMonitorProcess
        command: ["python3", "-c",
            "import json,subprocess\n"
            + "def get(*a): return json.loads(subprocess.check_output(a, timeout=2))\n"
            + "p=get('hyprctl','cursorpos','-j'); ms=get('hyprctl','monitors','-j')\n"
            + "for m in ms:\n"
            + " w,h=m['width'],m['height']\n"
            + " if m.get('transform',0)%2: w,h=h,w\n"
            + " w/=m['scale']; h/=m['scale']\n"
            + " if m['x']<=p['x']<m['x']+w and m['y']<=p['y']<m['y']+h:\n"
            + "  print(m['name']); break\n"]
        stdout: StdioCollector {
            onStreamFinished: {
                const name = this.text.trim();
                const match = Quickshell.screens.find(screen => screen.name === name);
                if (match) root.notificationScreen = match;
            }
        }
        onExited: root.selectingNotificationScreen = false
    }

    Variants {
        model: Quickshell.screens
        VolumeOsd {
            required property var modelData
            screen: modelData
            percent: root.volumePercent
            muted: root.volumeMuted
            available: root.volumeAvailable
        }
    }

    NotificationPopup {
        notifications: notificationServer.trackedNotifications
        screen: root.notificationScreen || (Quickshell.screens.length ? Quickshell.screens[0] : null)
        selectingScreen: root.selectingNotificationScreen
        suppressed: root.rightFlyoutOpen
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    PwObjectTracker { objects: [root.sink, root.audioSource].filter(Boolean) }
    IpcHandler {
        target: "audioStatus"
        function status(): string {
            return root.volumePercent + "|" + root.volumeMuted + "|" + (root.sink && root.sink.audio ? root.sink.audio.volume : -1);
        }
    }
    IpcHandler {
        target: "displayInfo"
        function screens(): string {
            return JSON.stringify(Quickshell.screens.map(screen => screen.name));
        }
    }

    Process {
        id: networkProcess
        command: ["nmcli", "-t", "-f", "TYPE,STATE", "device", "status"]
        running: true

        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.trim().split(/\r?\n/);
                let connected = "";
                for (let i = 0; i < lines.length; ++i) {
                    if (/^(wifi|ethernet):connected$/.test(lines[i])) {
                        connected = lines[i].split(":")[0];
                        break;
                    }
                }

                root.networkLabel = connected === "wifi"
                    ? "WIFI" : connected === "ethernet" ? "ETH" : "OFF";
            }
        }
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: networkProcess.running = true
    }

    signal win11Command(string monitorName, string cmd)
    function dispatchWin11(cmd) {
        let targetName = "";
        for (let i = 0; i < Quickshell.screens.length; ++i) {
            const sc = Quickshell.screens[i];
            const mon = Hyprland.monitorFor(sc);
            if (mon && mon.focused) { targetName = sc.name; break; }
        }
        if (!targetName && Quickshell.screens.length > 0) targetName = Quickshell.screens[0].name;
        win11Command(targetName, cmd);
    }

    IpcHandler {
        target: "win11"
        function quickSettings(): void { root.dispatchWin11("quickSettings"); }
        function notifications(): void { root.dispatchWin11("notifications"); }
        function widgets(): void { root.dispatchWin11("widgets"); }
        function trayOverflow(): void { root.dispatchWin11("trayOverflow"); }
        function closeAll(): void { root.dispatchWin11("closeAll"); }
    }

    Variants {
        model: Quickshell.screens

        Win11Taskbar {
            required property var modelData

            screen: modelData
            shellState: root
            launcherController: launcher
            taskbarController: sharedTaskbar
            overviewController: workspaceOverview
            panelDate: clock.date
            volumePercent: root.volumePercent
            volumeMuted: root.volumeMuted
            volumeAvailable: root.volumeAvailable
            networkLabel: root.networkLabel
            weatherTemp: root.weatherTemp
            weatherDescription: root.weatherDescription
            weatherIcon: root.weatherIcon
        }
    }

    property var earthquakeHistory: []
    readonly property var earthquakeInfo: earthquakeHistory.length > 0 ? earthquakeHistory[0] : ({})
    property bool earthquakeLoading: false
    property bool earthquakeLive: false
    function refreshEarthquake() {
        if (earthquakeProcess.running) return;
        earthquakeLoading = true;
        earthquakeProcess.running = true;
    }
    Process {
        id: earthquakeWsProcess
        running: settings.islandDisplay === "earthquake" && settings.earthquakeInterval === 0
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/main/earthquake-ws.py"]
        stdout: SplitParser {
            onRead: function(line) {
                try {
                    const msg = JSON.parse(line);
                    if (msg.type === "connected") {
                        root.earthquakeLive = true;
                    } else if (msg.type === "snapshot" && Array.isArray(msg.items)) {
                        root.earthquakeHistory = msg.items;
                        root.earthquakeLoading = false;
                    } else if (msg.type === "event" && msg.item) {
                        const next = [msg.item, ...root.earthquakeHistory.filter(e =>
                            !(e.rawTime === msg.item.rawTime && e.place === msg.item.place))];
                        next.sort((a, b) => b.rawTime.localeCompare(a.rawTime));
                        root.earthquakeHistory = next.slice(0, 8);
                    }
                } catch (_) {}
            }
        }
        onExited: root.earthquakeLive = false
    }
    Process {
        id: earthquakeProcess
        command: ["curl", "-fsSL", "--max-time", "6", "https://api.p2pquake.net/v2/history?codes=551&limit=8"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text.trim());
                    if (Array.isArray(data)) {
                        root.earthquakeHistory = data.filter(item => item && item.earthquake).map(item => {
                            const eq = item.earthquake;
                            const hypo = eq.hypocenter || {};
                            const rawTime = eq.time || "";
                            const hmMatch = rawTime.match(/(\d{2}:\d{2})/);
                            const fullMatch = rawTime.match(/\d{4}\/(\d{2}\/\d{2} \d{2}:\d{2})/);
                            return {
                                place: hypo.name || "震源地不明",
                                maxScale: Number(eq.maxScale ?? -1),
                                magnitude: Number(hypo.magnitude ?? -1),
                                depth: Number(hypo.depth ?? -1),
                                tsunami: eq.domesticTsunami || "Unknown",
                                rawTime: rawTime,
                                time: hmMatch ? hmMatch[1] : rawTime,
                                fullTime: fullMatch ? fullMatch[1] : rawTime
                            };
                        }).sort((a, b) => b.rawTime.localeCompare(a.rawTime));
                    }
                } catch (_) {}
            }
        }
        onExited: root.earthquakeLoading = false
    }
    Timer {
        interval: Math.max(15, settings.earthquakeInterval || 60) * 1000
        repeat: true
        running: settings.islandDisplay === "earthquake" && settings.earthquakeInterval > 0
        triggeredOnStart: true
        onTriggered: root.refreshEarthquake()
    }

    // DynamicIsland replaced by Win11Taskbar in Windows 11 mode
}
