import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "Theme.js" as Theme

Item {
    id: vault
    property var shellState

    readonly property string helperPath: Quickshell.env("HOME") + "/.config/quickshell/main/notes-helper.py"
    property string vaultDir: ""
    property var notes: []
    property var allTags: []
    property string activeTag: ""
    property string searchQuery: ""

    property bool showList: true
    property bool previewMode: false
    property string activeFilename: ""
    property string activeName: ""
    property string activeContent: ""
    property var activeMeta: null
    property bool dirty: false
    property bool loadingNote: false
    property bool noteCopied: false
    property bool renaming: false
    property bool backlinksOpen: true
    property string copiedCodeBlock: ""

    readonly property var filteredNotes: {
        const q = searchQuery.trim().toLowerCase();
        const tag = activeTag.toLowerCase();
        return notes.filter(n => {
            if (!n) return false;
            if (tag && !(n.tags || []).some(t => String(t).toLowerCase() === tag)) return false;
            if (!q) return true;
            if ((n.name || "").toLowerCase().includes(q)) return true;
            if ((n.excerpt || "").toLowerCase().includes(q)) return true;
            if ((n.tags || []).some(t => String(t).toLowerCase().includes(q))) return true;
            return false;
        });
    }

    // Inline [[wikilink]] autocomplete suggestions while editing
    readonly property string activeWikiPrefix: {
        if (previewMode || showList || !editorArea.activeFocus) return "";
        const pos = editorArea.cursorPosition;
        const before = editorArea.text.slice(Math.max(0, pos - 48), pos);
        const m = before.match(/\[\[([^\]\[\n]{0,32})$/);
        return m ? m[1] : "__NONE__";
    }
    readonly property var wikiSuggestions: {
        if (activeWikiPrefix === "__NONE__") return [];
        const q = activeWikiPrefix.trim().toLowerCase();
        return notes
            .filter(n => n && n.filename !== activeFilename && (!q || n.name.toLowerCase().includes(q)))
            .slice(0, 5);
    }

    // Parse Markdown into interactive block objects for Reading/Preview mode
    readonly property var previewBlocks: {
        const lines = (activeContent || "").split(/\r?\n/);
        const blocks = [];
        let inCode = false;
        let codeLang = "";
        let codeBuf = [];
        for (let i = 0; i < lines.length; ++i) {
            const raw = lines[i];
            if (raw.trim().startsWith("```")) {
                if (!inCode) {
                    inCode = true;
                    codeLang = raw.trim().slice(3).trim();
                    codeBuf = [];
                } else {
                    blocks.push({ kind: "code", lang: codeLang, text: codeBuf.join("\n"), line: i });
                    inCode = false;
                    codeLang = "";
                    codeBuf = [];
                }
                continue;
            }
            if (inCode) {
                codeBuf.push(raw);
                continue;
            }
            if (!raw.trim()) {
                blocks.push({ kind: "spacer", line: i });
                continue;
            }
            if (/^\s*([-*_])\1\1+\s*$/.test(raw)) {
                blocks.push({ kind: "hr", line: i });
                continue;
            }
            const hm = raw.match(/^(#{1,4})\s+(.*)$/);
            if (hm) {
                blocks.push({ kind: "heading", level: hm[1].length, text: hm[2], line: i });
                continue;
            }
            const tm = raw.match(/^(\s*)[-*]\s+\[([ xX])\]\s*(.*)$/);
            if (tm) {
                blocks.push({
                    kind: "task",
                    indent: Math.min(3, Math.floor(tm[1].length / 2)),
                    done: tm[2].toLowerCase() === "x",
                    text: tm[3],
                    line: i
                });
                continue;
            }
            const bm = raw.match(/^(\s*)[-*+]\s+(.*)$/);
            if (bm) {
                blocks.push({
                    kind: "bullet",
                    indent: Math.min(3, Math.floor(bm[1].length / 2)),
                    text: bm[2],
                    line: i
                });
                continue;
            }
            const nm = raw.match(/^(\s*)(\d+)\.\s+(.*)$/);
            if (nm) {
                blocks.push({
                    kind: "numbered",
                    indent: Math.min(3, Math.floor(nm[1].length / 2)),
                    num: nm[2],
                    text: nm[3],
                    line: i
                });
                continue;
            }
            const qm = raw.match(/^>\s?(.*)$/);
            if (qm) {
                blocks.push({ kind: "quote", text: qm[1], line: i });
                continue;
            }
            blocks.push({ kind: "para", text: raw, line: i });
        }
        if (inCode && codeBuf.length > 0) {
            blocks.push({ kind: "code", lang: codeLang, text: codeBuf.join("\n"), line: lines.length });
        }
        return blocks;
    }

    function escapeHtml(str) {
        return String(str || "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;");
    }

    function renderInline(raw) {
        const primary = LivePalette.color.primary;
        const surface = LivePalette.color.surface;
        const muted = LivePalette.color.onSurfaceVariant;
        let s = escapeHtml(raw);
        // Protect inline code spans first
        const codes = [];
        s = s.replace(/`([^`\n]+)`/g, (_, code) => {
            const idx = codes.length;
            codes.push("<span style=\"font-family:'Ioskeley Mono Term',monospace;background-color:" + surface + ";color:" + primary + ";\">&nbsp;" + code + "&nbsp;</span>");
            return "\x00CODE" + idx + "\x00";
        });
        // [[wikilinks]]
        s = s.replace(/\[\[([^\]|#]+?)(?:#[^\]|]+)?(?:\|([^\]]+))?\]\]/g, (_, target, alias) => {
            const label = (alias || target).trim();
            const cleanTarget = target.trim();
            return "<a href=\"wiki:" + encodeURIComponent(cleanTarget) + "\" style=\"color:" + primary + ";text-decoration:none;font-weight:600;\">" + label + "</a>";
        });
        // Markdown links [label](https://...)
        s = s.replace(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/g, (_, label, url) => {
            return "<a href=\"" + url + "\" style=\"color:" + primary + ";text-decoration:underline;\">" + label + "</a>";
        });
        // Bold, italic, strikethrough
        s = s.replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>");
        s = s.replace(/__([^_]+)__/g, "<b>$1</b>");
        s = s.replace(/(^|[\s(（\[])\*([^*\n]+)\*/g, "$1<i>$2</i>");
        s = s.replace(/~~([^~]+)~~/g, "<span style=\"text-decoration:line-through;color:" + muted + ";\">$1</span>");
        // #tags
        s = s.replace(/(^|[\s,(（\[【])#([^\s#.,;:!?()\[\]{}「」『』、。&<]+)/g, (_, pre, tag) => {
            if (/^\d+$/.test(tag)) return pre + "#" + tag;
            return pre + "<a href=\"tag:" + encodeURIComponent(tag) + "\" style=\"color:" + primary + ";text-decoration:none;font-weight:600;\">#" + tag + "</a>";
        });
        // Restore inline code
        s = s.replace(/\x00CODE(\d+)\x00/g, (_, idx) => codes[Number(idx)] || "");
        return s;
    }

    function applyIndex(idx) {
        if (!idx) return;
        if (idx.vaultDir) vaultDir = idx.vaultDir;
        if (Array.isArray(idx.notes)) notes = idx.notes;
        if (Array.isArray(idx.tags)) allTags = idx.tags;
        if (activeFilename) {
            const found = notes.find(n => n.filename === activeFilename);
            if (found) activeMeta = found;
        }
    }

    function toUtf8Base64(str) {
        const encoded = encodeURIComponent(String(str || "")).replace(/%([0-9A-F]{2})/g, (_, h) => String.fromCharCode(parseInt(h, 16)));
        return Qt.btoa(encoded);
    }

    function runAction(args, stdinText, onDone) {
        if (cmdProc.running) {
            queuedCmd = { args: args, stdinText: stdinText, onDone: onDone || null };
            return;
        }
        pendingCallback = onDone || null;
        let finalArgs = args.slice();
        if (args[0] === "save" && stdinText !== undefined && stdinText !== null) {
            finalArgs = ["save", args[1], "--b64", toUtf8Base64(stdinText)];
        }
        cmdProc.stdinEnabled = false;
        cmdProc.command = ["python3", helperPath, ...finalArgs];
        cmdProc.running = true;
    }

    property var pendingCallback: null
    property string pendingStdin: ""
    property var queuedCmd: null

    Process {
        id: cmdProc
        stdout: StdioCollector {
            onStreamFinished: {
                let data = null;
                try { data = JSON.parse(this.text.trim()); } catch (_) {}
                const cb = vault.pendingCallback;
                vault.pendingCallback = null;
                if (data && data.index) vault.applyIndex(data.index);
                else if (data && Array.isArray(data.notes)) vault.applyIndex(data);
                if (cb) cb(data);
            }
        }
        onExited: {
            if (vault.queuedCmd) {
                const next = vault.queuedCmd;
                vault.queuedCmd = null;
                vault.runAction(next.args, next.stdinText, next.onDone);
            }
        }
    }

    function flushSave(thenFn) {
        saveDebounce.stop();
        if (dirty && activeFilename) {
            const fn = activeFilename;
            const textToSave = activeContent;
            dirty = false;
            runAction(["save", fn], textToSave, function(data) {
                if (data && data.meta) activeMeta = data.meta;
                if (thenFn) thenFn();
            });
        } else if (thenFn) {
            thenFn();
        }
    }

    function refreshList() {
        runAction(["list"], null, null);
    }

    function openNote(filename, openInPreview) {
        flushSave(() => {
            loadingNote = true;
            runAction(["read", filename], null, function(data) {
                if (data && !data.error) {
                    activeFilename = data.filename;
                    activeName = data.name;
                    activeContent = data.content || "";
                    activeMeta = data.meta || null;
                    dirty = false;
                    renaming = false;
                    if (openInPreview !== undefined) previewMode = !!openInPreview;
                    showList = false;
                    viewSlideAnim.goingBack = false;
                    viewSlideAnim.restart();
                    editorArea.text = activeContent;
                }
                loadingNote = false;
            });
        });
    }

    function openOrCreateWikilink(targetName) {
        const clean = String(targetName || "").trim();
        if (!clean) return;
        const match = notes.find(n => (n.name || "").toLowerCase() === clean.toLowerCase());
        if (match) {
            openNote(match.filename);
            return;
        }
        flushSave(() => {
            runAction(["create", clean, "--open-existing"], null, function(data) {
                if (data && data.filename) {
                    activeFilename = data.filename;
                    activeName = data.name;
                    activeContent = data.content || "";
                    activeMeta = data.meta || null;
                    dirty = false;
                    previewMode = false;
                    showList = false;
                    editorArea.text = activeContent;
                    Qt.callLater(() => {
                        editorArea.cursorPosition = editorArea.text.length;
                        editorArea.forceActiveFocus();
                    });
                }
            });
        });
    }

    function createNote(title) {
        flushSave(() => {
            runAction(["create", title || ""], null, function(data) {
                if (data && data.filename) {
                    activeFilename = data.filename;
                    activeName = data.name;
                    activeContent = data.content || "";
                    activeMeta = data.meta || null;
                    dirty = false;
                    renaming = false;
                    previewMode = false;
                    showList = false;
                    viewSlideAnim.goingBack = false;
                    viewSlideAnim.restart();
                    editorArea.text = activeContent;
                    Qt.callLater(() => {
                        editorArea.cursorPosition = editorArea.text.length;
                        editorArea.forceActiveFocus();
                    });
                }
            });
        });
    }

    function openDailyNote() {
        flushSave(() => {
            runAction(["daily"], null, function(data) {
                if (data && data.filename) {
                    activeFilename = data.filename;
                    activeName = data.name;
                    activeContent = data.content || "";
                    activeMeta = data.meta || null;
                    dirty = false;
                    renaming = false;
                    previewMode = false;
                    showList = false;
                    viewSlideAnim.goingBack = false;
                    viewSlideAnim.restart();
                    editorArea.text = activeContent;
                    Qt.callLater(() => {
                        editorArea.cursorPosition = editorArea.text.length;
                        editorArea.forceActiveFocus();
                    });
                }
            });
        });
    }

    function renameActiveNote(newTitle) {
        const clean = String(newTitle || "").trim();
        renaming = false;
        if (!clean || !activeFilename || clean === activeName) return;
        flushSave(() => {
            runAction(["rename", activeFilename, clean], null, function(data) {
                if (data && data.filename) {
                    activeFilename = data.filename;
                    activeName = data.name;
                    if (data.meta) activeMeta = data.meta;
                }
            });
        });
    }

    function deleteNote(filename) {
        if (!filename) return;
        const deletingActive = filename === activeFilename;
        if (deletingActive) {
            saveDebounce.stop();
            dirty = false;
        }
        runAction(["delete", filename], null, function() {
            if (deletingActive) {
                activeFilename = "";
                activeName = "";
                activeContent = "";
                activeMeta = null;
                showList = true;
            }
        });
    }

    function togglePin(filename) {
        if (!filename) return;
        runAction(["pin", filename], null, null);
    }

    function togglePreviewTask(lineIdx) {
        if (!activeFilename) return;
        flushSave(() => {
            runAction(["toggle-task", activeFilename, String(lineIdx)], null, function(data) {
                if (data && typeof data.content === "string") {
                    loadingNote = true;
                    activeContent = data.content;
                    editorArea.text = data.content;
                    if (data.meta) activeMeta = data.meta;
                    loadingNote = false;
                }
            });
        });
    }

    function wrapSelection(prefix, suffix, placeholder) {
        if (previewMode) previewMode = false;
        const start = editorArea.selectionStart;
        const end = editorArea.selectionEnd;
        const full = editorArea.text;
        const selected = full.slice(start, end);
        const body = selected || (placeholder || "");
        const replacement = prefix + body + suffix;
        editorArea.text = full.slice(0, start) + replacement + full.slice(end);
        editorArea.forceActiveFocus();
        if (selected) {
            editorArea.select(start + prefix.length, start + prefix.length + body.length);
        } else {
            editorArea.cursorPosition = start + prefix.length + body.length;
        }
    }

    function insertLinePrefix(prefix) {
        if (previewMode) previewMode = false;
        const pos = editorArea.cursorPosition;
        const full = editorArea.text;
        const lineStart = full.lastIndexOf("\n", Math.max(0, pos - 1)) + 1;
        editorArea.text = full.slice(0, lineStart) + prefix + full.slice(lineStart);
        editorArea.cursorPosition = pos + prefix.length;
        editorArea.forceActiveFocus();
    }

    function insertWikiSuggestion(noteName) {
        const pos = editorArea.cursorPosition;
        const full = editorArea.text;
        const startIdx = full.lastIndexOf("[[", pos);
        if (startIdx < 0) return;
        const insertion = "[[" + noteName + "]]";
        editorArea.text = full.slice(0, startIdx) + insertion + full.slice(pos);
        editorArea.cursorPosition = startIdx + insertion.length;
        editorArea.forceActiveFocus();
    }

    function handleLinkClick(link) {
        if (link.startsWith("wiki:")) {
            const target = decodeURIComponent(link.slice(5));
            openOrCreateWikilink(target);
        } else if (link.startsWith("tag:")) {
            activeTag = decodeURIComponent(link.slice(4));
            flushSave(() => {
                viewSlideAnim.goingBack = true;
                showList = true;
                viewSlideAnim.restart();
            });
        } else if (link.startsWith("http://") || link.startsWith("https://")) {
            Quickshell.execDetached(["xdg-open", link]);
        }
    }

    Timer {
        id: saveDebounce
        interval: 420
        onTriggered: vault.flushSave(null)
    }

    Timer {
        id: copyToastReset
        interval: 1200
        onTriggered: { vault.noteCopied = false; vault.copiedCodeBlock = ""; }
    }

    Component.onCompleted: refreshList()
    Component.onDestruction: flushSave(null)

    // Keyboard shortcuts (Obsidian-style!)
    Shortcut {
        enabled: vault.visible
        sequence: "Ctrl+N"
        onActivated: vault.createNote("")
    }
    Shortcut {
        enabled: vault.visible
        sequence: "Ctrl+Shift+D"
        onActivated: vault.openDailyNote()
    }
    Shortcut {
        enabled: vault.visible
        sequence: "Ctrl+K"
        onActivated: {
            vault.flushSave(() => {
                viewSlideAnim.goingBack = true;
                vault.showList = true;
                viewSlideAnim.restart();
                Qt.callLater(() => noteSearch.forceActiveFocus());
            });
        }
    }
    Shortcut {
        enabled: vault.visible && !vault.showList
        sequence: "Ctrl+E"
        onActivated: vault.previewMode = !vault.previewMode
    }
    Shortcut {
        enabled: vault.visible && !vault.showList && !vault.previewMode
        sequence: "Ctrl+B"
        onActivated: vault.wrapSelection("**", "**", "")
    }
    Shortcut {
        enabled: vault.visible && !vault.showList && !vault.previewMode
        sequence: "Ctrl+I"
        onActivated: vault.wrapSelection("*", "*", "")
    }

    Item {
        id: slideContainer
        anchors.fill: parent
        transform: Translate { id: slideTx }

        ParallelAnimation {
            id: viewSlideAnim
            property bool goingBack: false
            NumberAnimation {
                target: slideContainer; property: "opacity"
                from: 0.35; to: 1.0
                duration: Theme.motion.fast; easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: slideTx; property: "x"
                from: viewSlideAnim.goingBack ? -18 : 22; to: 0
                duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle
            }
        }

        // ================= VAULT NOTE LIST =================
        ColumnLayout {
            anchors.fill: parent
            visible: vault.showList
            spacing: 8

            // Quick Action Header: Daily Note + New Note + Open Folder
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 34
                    radius: dailyBtnMouse.pressed ? 9 : 17
                    color: LivePalette.color.primaryContainer
                    scale: dailyBtnMouse.pressed ? 0.94 : (dailyBtnMouse.containsMouse ? 1.02 : 1.0)
                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Row {
                        anchors.centerIn: parent
                        spacing: 5
                        SymbolIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: 13; implicitHeight: 13
                            iconName: "x-office-calendar-symbolic"
                            tint: LivePalette.color.primary
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Today"
                            font.pixelSize: 12; font.weight: Font.DemiBold
                            color: LivePalette.color.primary
                        }
                    }
                    MouseArea {
                        id: dailyBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: vault.openDailyNote()
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 34
                    radius: newBtnMouse.pressed ? 9 : 17
                    color: LivePalette.color.primary
                    scale: newBtnMouse.pressed ? 0.94 : (newBtnMouse.containsMouse ? 1.02 : 1.0)
                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Row {
                        anchors.centerIn: parent
                        spacing: 5
                        SymbolIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: 13; implicitHeight: 13
                            iconName: "document-new-symbolic"
                            tint: LivePalette.color.onPrimary
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "New Note"
                            font.pixelSize: 12; font.weight: Font.DemiBold
                            color: LivePalette.color.onPrimary
                        }
                    }
                    MouseArea {
                        id: newBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: vault.createNote(vault.searchQuery.trim())
                    }
                }

                Rectangle {
                    Layout.preferredWidth: 34; implicitHeight: 34
                    radius: dirMouse.pressed ? 9 : 17
                    color: dirMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer
                    scale: dirMouse.pressed ? 0.90 : 1.0
                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    SymbolIcon {
                        anchors.centerIn: parent
                        implicitWidth: 14; implicitHeight: 14
                        iconName: "folder-open-symbolic"
                        tint: dirMouse.containsMouse ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                    }
                    MouseArea {
                        id: dirMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (vault.vaultDir) Quickshell.execDetached(["xdg-open", vault.vaultDir])
                    }
                }
            }

            // Search / Quick Switcher Bar
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 38
                radius: noteSearch.activeFocus ? 13 : 19
                color: noteSearch.activeFocus ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer
                Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12; anchors.rightMargin: 8
                    spacing: 7

                    SymbolIcon {
                        implicitWidth: 14; implicitHeight: 14
                        iconName: "edit-find-symbolic"
                        tint: noteSearch.activeFocus ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                    }

                    TextField {
                        id: noteSearch
                        Layout.fillWidth: true
                        text: vault.searchQuery
                        onTextChanged: vault.searchQuery = text
                        placeholderText: "ノート検索・Enter で作成 (Ctrl+K)"
                        font.pixelSize: 12
                        leftPadding: 0; rightPadding: 0
                        color: LivePalette.color.onSurface
                        placeholderTextColor: LivePalette.color.onSurfaceVariant
                        background: Item {}
                        onAccepted: {
                            if (vault.filteredNotes.length > 0) vault.openNote(vault.filteredNotes[0].filename);
                            else if (text.trim()) vault.createNote(text.trim());
                        }
                    }

                    Rectangle {
                        visible: noteSearch.text.length > 0
                        Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11
                        color: clearNSMouse.containsMouse ? LivePalette.color.surface : "transparent"
                        SymbolIcon { anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11; iconName: "window-close-symbolic"; tint: LivePalette.color.onSurfaceVariant }
                        MouseArea { id: clearNSMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: noteSearch.text = "" }
                    }
                }
            }

            // Horizontal #tag Filter Chips
            Flickable {
                visible: vault.allTags.length > 0
                Layout.fillWidth: true
                implicitHeight: 28
                contentWidth: tagChipRow.implicitWidth
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Row {
                    id: tagChipRow
                    spacing: 5
                    Rectangle {
                        height: 26; radius: vault.activeTag === "" ? 9 : 13
                        width: allTagTxt.implicitWidth + 16
                        color: vault.activeTag === "" ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                        Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                        Text {
                            id: allTagTxt; anchors.centerIn: parent
                            text: "All " + vault.notes.length
                            font.pixelSize: 10; font.weight: vault.activeTag === "" ? Font.DemiBold : Font.Medium
                            color: vault.activeTag === "" ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: vault.activeTag = "" }
                    }
                    Repeater {
                        model: vault.allTags
                        delegate: Rectangle {
                            id: tChip
                            required property var modelData
                            readonly property bool sel: vault.activeTag.toLowerCase() === modelData.tag.toLowerCase()
                            height: 26; radius: sel ? 9 : 13
                            width: tChipTxt.implicitWidth + 16
                            color: sel ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                            Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                            Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                            Text {
                                id: tChipTxt; anchors.centerIn: parent
                                text: "#" + tChip.modelData.tag + " " + tChip.modelData.count
                                font.pixelSize: 10; font.weight: tChip.sel ? Font.DemiBold : Font.Medium
                                color: tChip.sel ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: vault.activeTag = tChip.sel ? "" : tChip.modelData.tag
                            }
                        }
                    }
                }
            }

            // Notes List
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                model: vault.filteredNotes
                ScrollBar.vertical: ScrollBar {}
                add: Transition {
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.motion.fast; easing.type: Easing.OutCubic }
                    NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast }
                }
                displaced: Transition {
                    NumberAnimation { properties: "y"; duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootGentle }
                }

                delegate: Rectangle {
                    id: nCard
                    required property var modelData
                    readonly property bool hovered: nCardMouse.containsMouse || nPinMouse.containsMouse || nDelMouse.containsMouse
                    width: ListView.view.width - 2
                    implicitHeight: nCardCol.implicitHeight + 18
                    radius: nCardMouse.pressed ? 12 : (hovered ? 20 : 17)
                    color: modelData.pinned ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer
                    scale: nCardMouse.pressed ? 0.965 : 1.0
                    Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                    Rectangle {
                        anchors.fill: parent; radius: parent.radius; color: LivePalette.color.onSurface
                        opacity: nCardMouse.pressed ? 0.13 : (nCardMouse.containsMouse ? 0.06 : 0)
                        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                    }

                    MouseArea {
                        id: nCardMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: vault.openNote(nCard.modelData.filename)
                    }

                    ColumnLayout {
                        id: nCardCol
                        anchors.fill: parent
                        anchors.leftMargin: 12; anchors.rightMargin: 8; anchors.topMargin: 9; anchors.bottomMargin: 9
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            SymbolIcon {
                                implicitWidth: 13; implicitHeight: 13
                                iconName: nCard.modelData.pinned ? "starred-symbolic" : "text-x-generic-symbolic"
                                tint: nCard.modelData.pinned ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                            }
                            Text {
                                Layout.fillWidth: true
                                text: nCard.modelData.name
                                textFormat: Text.PlainText
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: LivePalette.color.onSurface
                                elide: Text.ElideRight
                            }
                            Text {
                                text: nCard.modelData.mtimeLabel || ""
                                font.family: Theme.font.mono
                                font.pixelSize: 10
                                color: LivePalette.color.onSurfaceVariant
                            }
                            Rectangle {
                                width: 22; height: 22; radius: 11
                                opacity: nCard.hovered || nCard.modelData.pinned ? 1 : 0.25
                                color: nPinMouse.containsMouse ? LivePalette.color.primaryContainer : "transparent"
                                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                                SymbolIcon {
                                    anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11
                                    iconName: "view-pin-symbolic"
                                    rotation: nCard.modelData.pinned ? 0 : 40
                                    tint: nCard.modelData.pinned ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                    Behavior on rotation { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                }
                                MouseArea {
                                    id: nPinMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: vault.togglePin(nCard.modelData.filename)
                                }
                            }
                            Rectangle {
                                width: 22; height: 22; radius: 11
                                opacity: nCard.hovered ? 1 : 0.0
                                color: nDelMouse.containsMouse ? LivePalette.color.errorContainer : "transparent"
                                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
                                SymbolIcon {
                                    anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11
                                    iconName: "edit-delete-symbolic"
                                    tint: nDelMouse.containsMouse ? LivePalette.color.error : LivePalette.color.onSurfaceVariant
                                }
                                MouseArea {
                                    id: nDelMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: vault.deleteNote(nCard.modelData.filename)
                                }
                            }
                        }

                        Text {
                            visible: !!nCard.modelData.excerpt
                            Layout.fillWidth: true
                            text: nCard.modelData.excerpt || ""
                            textFormat: Text.PlainText
                            font.pixelSize: 11
                            color: LivePalette.color.onSurfaceVariant
                            elide: Text.ElideRight
                        }

                        RowLayout {
                            visible: (nCard.modelData.tags?.length ?? 0) > 0 || (nCard.modelData.todoTotal ?? 0) > 0 || (nCard.modelData.backlinks?.length ?? 0) > 0
                            Layout.fillWidth: true
                            spacing: 5

                            Repeater {
                                model: (nCard.modelData.tags || []).slice(0, 3)
                                delegate: Rectangle {
                                    required property string modelData
                                    radius: 6; implicitHeight: 17; implicitWidth: tgLbl.implicitWidth + 8
                                    color: Qt.alpha(LivePalette.color.primary, 0.14)
                                    Text {
                                        id: tgLbl; anchors.centerIn: parent
                                        text: "#" + modelData
                                        font.pixelSize: 9; font.weight: Font.Medium
                                        color: LivePalette.color.primary
                                    }
                                }
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                visible: (nCard.modelData.todoTotal ?? 0) > 0
                                text: "☑ " + nCard.modelData.todoDone + "/" + nCard.modelData.todoTotal
                                font.family: Theme.font.mono; font.pixelSize: 9
                                color: nCard.modelData.todoDone === nCard.modelData.todoTotal ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                            }
                            Text {
                                visible: (nCard.modelData.backlinks?.length ?? 0) > 0
                                text: "↩ " + nCard.modelData.backlinks.length
                                font.family: Theme.font.mono; font.pixelSize: 9
                                color: LivePalette.color.onSurfaceVariant
                            }
                        }
                    }
                }

                Label {
                    anchors.centerIn: parent
                    visible: parent.count === 0
                    text: vault.searchQuery.trim()
                        ? "一致なし — Enter で「" + vault.searchQuery.trim() + "」を作成"
                        : "ノートがありません"
                    font.pixelSize: 12
                    color: LivePalette.color.onSurfaceVariant
                }
            }

            Text {
                Layout.fillWidth: true
                text: "Vault: ~/.local/share/hade-notes (.md · Obsidian 互換)"
                font.family: Theme.font.mono
                font.pixelSize: 9
                color: LivePalette.color.onSurfaceVariant
                opacity: 0.65
                elide: Text.ElideMiddle
            }
        }

        // ================= NOTE EDITOR & MARKDOWN PREVIEW =================
        ColumnLayout {
            anchors.fill: parent
            visible: !vault.showList
            spacing: 7

            // Top bar: Back | Title (click to rename) | Edit/Preview | Copy
            RowLayout {
                Layout.fillWidth: true
                spacing: 5

                Rectangle {
                    Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: backNMouse.pressed ? 8 : 14
                    color: backNMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer
                    scale: backNMouse.pressed ? 0.88 : 1.0
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    SymbolIcon { anchors.centerIn: parent; implicitWidth: 14; implicitHeight: 14; iconName: "go-previous-symbolic"; tint: LivePalette.color.onSurface }
                    MouseArea {
                        id: backNMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: vault.flushSave(() => {
                            viewSlideAnim.goingBack = true;
                            vault.showList = true;
                            viewSlideAnim.restart();
                        })
                    }
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: 28

                    Text {
                        visible: !vault.renaming
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        text: vault.activeName || "Untitled"
                        textFormat: Text.PlainText
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: LivePalette.color.onSurface
                        elide: Text.ElideRight
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.IBeamCursor
                            onClicked: {
                                renameInput.text = vault.activeName;
                                vault.renaming = true;
                                Qt.callLater(() => { renameInput.forceActiveFocus(); renameInput.selectAll(); });
                            }
                        }
                    }

                    TextField {
                        id: renameInput
                        visible: vault.renaming
                        anchors.fill: parent
                        font.pixelSize: 12; font.weight: Font.DemiBold
                        leftPadding: 8; rightPadding: 8
                        color: LivePalette.color.onSurface
                        background: Rectangle { radius: 9; color: LivePalette.color.surfaceContainerHigh }
                        onAccepted: vault.renameActiveNote(text)
                        Keys.onEscapePressed: vault.renaming = false
                        onActiveFocusChanged: if (!activeFocus && vault.renaming) vault.renameActiveNote(text)
                    }
                }

                // Edit / Preview segmented pill (with smooth animated thumb)
                Rectangle {
                    Layout.preferredWidth: 64; Layout.preferredHeight: 28; radius: 14
                    color: LivePalette.color.surfaceContainer

                    Rectangle {
                        x: vault.previewMode ? 33 : 3
                        y: 3; width: 28; height: 22; radius: 11
                        color: LivePalette.color.primary
                        Behavior on x { SpringAnimation { spring: 6.4; damping: 0.54; epsilon: 0.2 } }
                    }
                    Row {
                        anchors.fill: parent
                        Item {
                            width: 32; height: 28
                            SymbolIcon {
                                anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13
                                iconName: "document-edit-symbolic"
                                tint: !vault.previewMode ? LivePalette.color.onPrimary : LivePalette.color.onSurfaceVariant
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: vault.previewMode = false }
                        }
                        Item {
                            width: 32; height: 28
                            SymbolIcon {
                                anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13
                                iconName: "view-reveal-symbolic"
                                tint: vault.previewMode ? LivePalette.color.onPrimary : LivePalette.color.onSurfaceVariant
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: vault.previewMode = true }
                        }
                    }
                }

                // Copy Markdown
                Rectangle {
                    Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14
                    color: vault.noteCopied ? LivePalette.color.primaryContainer : (cpNMouse.containsMouse ? LivePalette.color.surfaceContainerHigh : LivePalette.color.surfaceContainer)
                    scale: cpNMouse.pressed ? 0.88 : 1.0
                    Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                    SymbolIcon {
                        anchors.centerIn: parent; implicitWidth: 13; implicitHeight: 13
                        iconName: vault.noteCopied ? "object-select-symbolic" : "edit-copy-symbolic"
                        tint: vault.noteCopied ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                    }
                    MouseArea {
                        id: cpNMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (vault.shellState) vault.shellState.copyToClipboard(vault.activeContent);
                            else Quickshell.clipboardText = vault.activeContent;
                            vault.noteCopied = true;
                            copyToastReset.restart();
                        }
                    }
                }
            }

            // Markdown Formatting Toolbar (animated collapse when in Preview mode)
            Item {
                Layout.fillWidth: true
                implicitHeight: vault.previewMode ? 0 : 28
                opacity: vault.previewMode ? 0 : 1
                clip: true
                visible: implicitHeight > 1
                Behavior on implicitHeight { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }

                Flickable {
                    anchors.fill: parent
                    contentWidth: fmtRow.implicitWidth
                    boundsBehavior: Flickable.StopAtBounds
                    Row {
                        id: fmtRow
                        spacing: 4
                        Repeater {
                            model: [
                                { lbl: "H1", act: "line", p: "# " },
                                { lbl: "H2", act: "line", p: "## " },
                                { lbl: "B",  act: "wrap", p: "**", s: "**" },
                                { lbl: "I",  act: "wrap", p: "*",  s: "*" },
                                { lbl: "</>", act: "wrap", p: "`", s: "`" },
                                { lbl: "☑",  act: "line", p: "- [ ] " },
                                { lbl: "•",  act: "line", p: "- " },
                                { lbl: "❝",  act: "line", p: "> " },
                                { lbl: "[[]]", act: "wrap", p: "[[", s: "]]" },
                                { lbl: "#",  act: "wrap", p: "#", s: "" }
                            ]
                            delegate: Rectangle {
                                id: fBtn
                                required property var modelData
                                height: 26; width: Math.max(28, fBtnTxt.implicitWidth + 12)
                                radius: fBtnMouse.pressed ? 7 : 10
                                color: fBtnMouse.containsMouse ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainer
                                scale: fBtnMouse.pressed ? 0.90 : 1.0
                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                                Text {
                                    id: fBtnTxt; anchors.centerIn: parent
                                    text: fBtn.modelData.lbl
                                    font.family: Theme.font.mono; font.pixelSize: 10; font.weight: Font.Bold
                                    color: fBtnMouse.containsMouse ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                                }
                                MouseArea {
                                    id: fBtnMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (fBtn.modelData.act === "line") vault.insertLinePrefix(fBtn.modelData.p);
                                        else vault.wrapSelection(fBtn.modelData.p, fBtn.modelData.s || "", "");
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // [[wikilink]] inline autocomplete bar
            Row {
                visible: vault.wikiSuggestions.length > 0
                Layout.fillWidth: true
                spacing: 4
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Link:"
                    font.pixelSize: 10; color: LivePalette.color.onSurfaceVariant
                }
                Repeater {
                    model: vault.wikiSuggestions
                    delegate: Rectangle {
                        id: wlChip
                        required property var modelData
                        height: 22; radius: 11; width: wlTxt.implicitWidth + 12
                        color: LivePalette.color.primaryContainer
                        Text { id: wlTxt; anchors.centerIn: parent; text: wlChip.modelData.name; font.pixelSize: 10; font.weight: Font.DemiBold; color: LivePalette.color.primary }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: vault.insertWikiSuggestion(wlChip.modelData.name) }
                    }
                }
            }

            // Editor / Preview surface
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 20
                color: (!vault.previewMode && editorArea.activeFocus)
                    ? LivePalette.color.surfaceContainerHigh
                    : LivePalette.color.surfaceContainer
                clip: true
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }

                // Edit Mode
                ScrollView {
                    anchors.fill: parent
                    anchors.margins: 8
                    visible: !vault.previewMode
                    contentWidth: availableWidth
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                    TextArea {
                        id: editorArea
                        wrapMode: TextEdit.Wrap
                        font.family: "Google Sans Flex"
                        font.pixelSize: 13
                        color: LivePalette.color.onSurface
                        placeholderText: "# タイトル\n\nMarkdown で自由に書けます…\n- [ ] チェックリスト\n- [[別ノート]] でリンク\n- #タグ で整理"
                        placeholderTextColor: LivePalette.color.onSurfaceVariant
                        selectByMouse: true
                        background: Item {}
                        onTextChanged: {
                            if (vault.loadingNote) return;
                            if (text !== vault.activeContent) {
                                vault.activeContent = text;
                                vault.dirty = true;
                                saveDebounce.restart();
                            }
                        }
                    }
                }

                // Interactive Reading / Preview Mode
                ScrollView {
                    anchors.fill: parent
                    anchors.margins: 12
                    visible: vault.previewMode
                    contentWidth: availableWidth
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                    ColumnLayout {
                        width: parent.width
                        spacing: 5

                        Repeater {
                            model: vault.previewMode ? vault.previewBlocks : []
                            delegate: Loader {
                                id: blkLoader
                                required property var modelData
                                Layout.fillWidth: true
                                sourceComponent: {
                                    switch (modelData.kind) {
                                    case "heading": return compHeading;
                                    case "task": return compTask;
                                    case "bullet": return compBullet;
                                    case "numbered": return compNumbered;
                                    case "quote": return compQuote;
                                    case "code": return compCode;
                                    case "hr": return compHr;
                                    case "spacer": return compSpacer;
                                    default: return compPara;
                                    }
                                }
                                onLoaded: if (item) item.blk = Qt.binding(() => blkLoader.modelData)
                            }
                        }

                        Item { implicitHeight: 8 }
                    }
                }
            }

            // Backlinks Card (Obsidian-style reverse link index)
            Rectangle {
                readonly property var bls: vault.activeMeta?.backlinks ?? []
                visible: bls.length > 0
                Layout.fillWidth: true
                radius: 16
                color: LivePalette.color.surfaceContainer
                implicitHeight: blCol.implicitHeight + 14

                ColumnLayout {
                    id: blCol
                    anchors.fill: parent
                    anchors.margins: 7
                    anchors.leftMargin: 10; anchors.rightMargin: 10
                    spacing: 5

                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 20

                        RowLayout {
                            anchors.fill: parent
                            Text {
                                text: "Backlinks (" + (vault.activeMeta?.backlinks?.length ?? 0) + ")"
                                font.pixelSize: 11; font.weight: Font.DemiBold
                                color: LivePalette.color.onSurfaceVariant
                            }
                            Item { Layout.fillWidth: true }
                            SymbolIcon {
                                implicitWidth: 11; implicitHeight: 11
                                iconName: "go-down-symbolic"
                                rotation: vault.backlinksOpen ? 180 : 0
                                tint: LivePalette.color.onSurfaceVariant
                                Behavior on rotation { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                            }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: vault.backlinksOpen = !vault.backlinksOpen }
                    }

                    Flow {
                        visible: vault.backlinksOpen
                        Layout.fillWidth: true
                        spacing: 5
                        Repeater {
                            model: vault.activeMeta?.backlinks ?? []
                            delegate: Rectangle {
                                id: blChip
                                required property var modelData
                                height: 22; radius: 11; width: blTxt.implicitWidth + 14
                                color: blCMouse.containsMouse ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainerHigh
                                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                                Text { id: blTxt; anchors.centerIn: parent; text: "↩ " + blChip.modelData.name; font.pixelSize: 10; color: LivePalette.color.primary }
                                MouseArea { id: blCMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: vault.openNote(blChip.modelData.filename) }
                            }
                        }
                    }
                }
            }

            // Status Bar
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: vault.dirty ? "Saving…" : "Saved"
                    font.pixelSize: 10
                    color: vault.dirty ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                    opacity: vault.dirty ? 1.0 : 0.7
                }
                Text {
                    visible: (vault.activeMeta?.todoTotal ?? 0) > 0
                    text: "☑ " + (vault.activeMeta?.todoDone ?? 0) + "/" + (vault.activeMeta?.todoTotal ?? 0)
                    font.family: Theme.font.mono; font.pixelSize: 10
                    color: LivePalette.color.primary
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: (vault.activeContent.length) + " chars · Ctrl+E preview"
                    font.family: Theme.font.mono; font.pixelSize: 10
                    color: LivePalette.color.onSurfaceVariant
                    opacity: 0.7
                }
            }
        }
    }

    // ================= Markdown Preview Block Components =================
    Component {
        id: compSpacer
        Item { property var blk; implicitHeight: 6 }
    }
    Component {
        id: compHr
        Rectangle { property var blk; implicitHeight: 1; color: Qt.alpha(LivePalette.color.outlineVariant, 0.55) }
    }
    Component {
        id: compHeading
        Text {
            property var blk
            text: vault.renderInline(blk ? blk.text : "")
            textFormat: Text.RichText
            wrapMode: Text.Wrap
            font.family: (blk && blk.level === 1) ? Theme.font.display : "Google Sans Flex"
            font.pixelSize: blk ? (blk.level === 1 ? 19 : blk.level === 2 ? 15 : 13) : 14
            font.weight: Font.Bold
            color: (blk && blk.level <= 2) ? LivePalette.color.primary : LivePalette.color.onSurface
            topPadding: blk && blk.level === 1 ? 4 : 6
            onLinkActivated: link => vault.handleLinkClick(link)
        }
    }
    Component {
        id: compPara
        Text {
            property var blk
            text: vault.renderInline(blk ? blk.text : "")
            textFormat: Text.RichText
            wrapMode: Text.Wrap
            font.pixelSize: 12
            lineHeight: 1.35
            color: LivePalette.color.onSurface
            onLinkActivated: link => vault.handleLinkClick(link)
        }
    }
    Component {
        id: compTask
        RowLayout {
            property var blk
            spacing: 8
            Item { Layout.preferredWidth: blk ? blk.indent * 12 : 0; visible: blk && blk.indent > 0 }
            Rectangle {
                Layout.preferredWidth: 18; Layout.preferredHeight: 18
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: 2
                radius: (blk && blk.done) ? 9 : 5
                color: (blk && blk.done) ? LivePalette.color.primary : LivePalette.color.surfaceContainerHigh
                scale: cbMouse.pressed ? 0.84 : 1.0
                Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                Behavior on color { ColorAnimation { duration: Theme.motion.fast } }
                Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                SymbolIcon {
                    anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11
                    visible: scale > 0.05
                    scale: (blk && blk.done) ? 1.0 : 0.0
                    iconName: "object-select-symbolic"
                    tint: LivePalette.color.onPrimary
                    Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }
                }
                MouseArea {
                    id: cbMouse; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: if (blk) vault.togglePreviewTask(blk.line)
                }
            }
            Text {
                Layout.fillWidth: true
                text: vault.renderInline(blk ? blk.text : "")
                textFormat: Text.RichText
                wrapMode: Text.Wrap
                font.pixelSize: 12
                font.strikeout: !!(blk && blk.done)
                color: (blk && blk.done) ? LivePalette.color.onSurfaceVariant : LivePalette.color.onSurface
                opacity: (blk && blk.done) ? 0.65 : 1.0
                onLinkActivated: link => vault.handleLinkClick(link)
            }
        }
    }
    Component {
        id: compBullet
        RowLayout {
            property var blk
            spacing: 7
            Item { Layout.preferredWidth: blk ? blk.indent * 12 : 0; visible: blk && blk.indent > 0 }
            Rectangle {
                Layout.preferredWidth: 5; Layout.preferredHeight: 5; radius: 2.5
                Layout.alignment: Qt.AlignTop; Layout.topMargin: 7
                color: LivePalette.color.primary
            }
            Text {
                Layout.fillWidth: true
                text: vault.renderInline(blk ? blk.text : "")
                textFormat: Text.RichText
                wrapMode: Text.Wrap
                font.pixelSize: 12; lineHeight: 1.3
                color: LivePalette.color.onSurface
                onLinkActivated: link => vault.handleLinkClick(link)
            }
        }
    }
    Component {
        id: compNumbered
        RowLayout {
            property var blk
            spacing: 6
            Item { Layout.preferredWidth: blk ? blk.indent * 12 : 0; visible: blk && blk.indent > 0 }
            Text {
                Layout.alignment: Qt.AlignTop
                text: (blk ? blk.num : "1") + "."
                font.family: Theme.font.mono; font.pixelSize: 11; font.weight: Font.DemiBold
                color: LivePalette.color.primary
            }
            Text {
                Layout.fillWidth: true
                text: vault.renderInline(blk ? blk.text : "")
                textFormat: Text.RichText
                wrapMode: Text.Wrap
                font.pixelSize: 12; lineHeight: 1.3
                color: LivePalette.color.onSurface
                onLinkActivated: link => vault.handleLinkClick(link)
            }
        }
    }
    Component {
        id: compQuote
        Rectangle {
            property var blk
            radius: 10
            color: Qt.alpha(LivePalette.color.primary, 0.08)
            implicitHeight: qTxt.implicitHeight + 12
            Rectangle {
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 4 }
                width: 3; radius: 1.5
                color: LivePalette.color.primary
            }
            Text {
                id: qTxt
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 10 }
                text: vault.renderInline(blk ? blk.text : "")
                textFormat: Text.RichText
                wrapMode: Text.Wrap
                font.pixelSize: 12; font.italic: true
                color: LivePalette.color.onSurfaceVariant
                onLinkActivated: link => vault.handleLinkClick(link)
            }
        }
    }
    Component {
        id: compCode
        Rectangle {
            property var blk
            readonly property string codeKey: blk ? (blk.line + ":" + blk.text.length) : ""
            readonly property bool copied: vault.copiedCodeBlock !== "" && vault.copiedCodeBlock === codeKey
            radius: 12
            color: LivePalette.color.surface
            implicitHeight: codeCol.implicitHeight + 14

            ColumnLayout {
                id: codeCol
                anchors.fill: parent; anchors.margins: 7; anchors.leftMargin: 10; anchors.rightMargin: 10
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: (blk && blk.lang) ? blk.lang : "Code"
                        font.family: Theme.font.mono; font.pixelSize: 10; font.weight: Font.DemiBold
                        color: LivePalette.color.onSurfaceVariant
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: copied ? "Copied" : "Copy"
                        font.pixelSize: 9; font.weight: Font.DemiBold
                        color: LivePalette.color.primary
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!blk) return;
                                if (vault.shellState) vault.shellState.copyToClipboard(blk.text);
                                else Quickshell.clipboardText = blk.text;
                                vault.copiedCodeBlock = codeKey;
                                copyToastReset.restart();
                            }
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: blk ? blk.text : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAnywhere
                    font.family: Theme.font.mono; font.pixelSize: 11
                    color: LivePalette.color.onSurface
                }
            }
        }
    }
}
