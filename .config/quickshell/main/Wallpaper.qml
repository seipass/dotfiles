import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import "Theme.js" as Theme

PanelWindow {
    id: root
    property string imagePath: ""
    property var resolved: ({ kind: "none", source: "", preview: "", title: "", project: "" })
    property bool muted: true
    property int targetFps: 30
    property bool showClock: false
    property date clockDate: new Date()

    readonly property string mode: {
        const k = resolved && resolved.kind ? resolved.kind : "";
        if (k === "video" || k === "scene" || k === "web" || k === "image") return k;
        return imagePath.length > 0 ? "image" : "none";
    }
    readonly property bool externalBackend: (mode === "scene" || mode === "video" || mode === "web")
    readonly property string activeSource: (resolved && resolved.source) ? resolved.source : imagePath
    readonly property string staticSource: mode === "image" ? activeSource : ""

    property int front: 0
    property real transitionProgress: 1.0
    readonly property var currentImage: front === 0 ? pageA.item : pageB.item
    readonly property var nextImage: front === 0 ? pageB.item : pageA.item

    // When native engine (scene/video) or hade-we-web owns WlrLayer.Background, hide this window
    // unless the desktop clock overlay is enabled (in which case render transparent on WlrLayer.Bottom).
    visible: externalBackend
        ? showClock
        : (mode !== "none" || imagePath.length > 0 || showClock || fadeAnim.running)
    color: externalBackend ? "transparent" : LivePalette.color.surface
    exclusionMode: ExclusionMode.Ignore
    focusable: false
    anchors { top: true; bottom: true; left: true; right: true }
    WlrLayershell.layer: externalBackend ? WlrLayer.Bottom : WlrLayer.Background
    mask: Region { width: 0; height: 0 }

    function preparePage() {
        if (!currentImage || !nextImage || fadeAnim.running
            || (nextImage.source.toString() === staticSource && nextImage.status === Image.Loading)) return;
        if (currentImage.source.toString() === staticSource) {
            nextImage.source = "";
            return;
        }
        nextImage.source = staticSource;
        checkPage();
    }

    function checkPage() {
        if (fadeAnim.running || nextImage.source.toString() !== staticSource
            || (staticSource && nextImage.status !== Image.Ready)) return;
        if (currentImage.status === Image.Ready && staticSource) {
            transitionProgress = 0.0;
            fadeAnim.start();
        } else {
            finishPage();
        }
    }

    function finishPage() {
        front = 1 - front;
        transitionProgress = 1.0;
        nextImage.source = "";
        if (currentImage.source.toString() !== staticSource) preparePage();
    }

    onStaticSourceChanged: Qt.callLater(preparePage)
    Component.onCompleted: {
        Qt.callLater(preparePage);
        Qt.callLater(syncWebRenderer);
    }

    // --- Web Wallpaper Subprocess (Qt6WebEngine + hadewp:// scheme + zwlr_layer_shell_v1) ---
    property string runningWebKey: ""
    function syncWebRenderer() {
        const wantWeb = (mode === "web" && activeSource.length > 0);
        if (!wantWeb) {
            runningWebKey = "";
            if (webProcess.running) webProcess.running = false;
            return;
        }
        const outName = (root.screen && root.screen.name) ? root.screen.name : "";
        const proj = (resolved && resolved.project) ? resolved.project : "";
        const key = activeSource + "|" + outName + "|" + proj + "|" + (muted ? "1" : "0") + "|" + targetFps;
        if (key === runningWebKey && webProcess.running) return;
        runningWebKey = key;

        const args = [
            Quickshell.env("HOME") + "/.config/quickshell/main/hade-we-web",
            "--url", activeSource,
            "--fps", String(Math.max(10, Math.min(120, targetFps)))
        ];
        if (outName) { args.push("--output"); args.push(outName); }
        if (proj) { args.push("--project"); args.push(proj); }
        if (muted) args.push("--muted");

        if (webProcess.running) {
            webRestartTimer.pendingCmd = args;
            webProcess.running = false;
            webRestartTimer.restart();
        } else {
            webProcess.command = args;
            webProcess.running = true;
        }
    }

    Timer {
        id: webRestartTimer
        interval: 80
        property var pendingCmd: []
        onTriggered: {
            if (root.mode === "web" && pendingCmd.length > 0) {
                webProcess.command = pendingCmd;
                webProcess.running = true;
            }
        }
    }

    Process {
        id: webProcess
        stderr: StdioCollector {
            onStreamFinished: if (this.text.trim()) console.warn("[hade-we-web]", this.text.trim())
        }
    }

    onModeChanged: Qt.callLater(syncWebRenderer)
    onActiveSourceChanged: Qt.callLater(syncWebRenderer)
    onMutedChanged: if (mode === "web") Qt.callLater(syncWebRenderer)
    onTargetFpsChanged: if (mode === "web") Qt.callLater(syncWebRenderer)
    Component.onDestruction: {
        if (webProcess.running) webProcess.running = false;
    }

    // --- Static Image Crossfade Engine ---
    NumberAnimation {
        id: fadeAnim
        target: root
        property: "transitionProgress"
        from: 0.0
        to: 1.0
        duration: Theme.motion.spatialSlow + 40
        easing.type: Easing.OutCubic
        onFinished: root.finishPage()
    }

    Component {
        id: wallpaperPage
        Image {
            id: page
            readonly property bool isCurrent: root.currentImage === page
            readonly property bool isIncoming: root.nextImage === page
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            clip: true
            visible: root.mode === "image" && status === Image.Ready && (isCurrent || (isIncoming && fadeAnim.running))
            opacity: isCurrent
                ? (fadeAnim.running ? 1.0 - root.transitionProgress * 0.35 : 1.0)
                : (isIncoming && fadeAnim.running ? root.transitionProgress : 0.0)
            scale: isIncoming && fadeAnim.running ? (1.035 - 0.035 * root.transitionProgress) : 1.0
            onStatusChanged: if (root.nextImage === page && status === Image.Ready) root.checkPage()
        }
    }
    Loader {
        id: pageA
        anchors.fill: parent
        z: root.front === 0 ? 0 : (fadeAnim.running ? 1 : 0)
        sourceComponent: wallpaperPage
        onLoaded: Qt.callLater(root.preparePage)
    }
    Loader {
        id: pageB
        anchors.fill: parent
        z: root.front === 1 ? 0 : (fadeAnim.running ? 1 : 0)
        sourceComponent: wallpaperPage
        onLoaded: Qt.callLater(root.preparePage)
    }

    // --- Desktop Clock Overlay ---
    Rectangle {
        z: 5
        opacity: root.showClock ? 1.0 : 0.0
        scale: root.showClock ? 1.0 : 0.92
        visible: opacity > 0.01
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(parent.height * 0.13)
        width: 296
        height: 122
        radius: 28
        color: Qt.alpha(LivePalette.color.surfaceContainer, 0.88)
        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Theme.motion.spatial; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard } }

        Column {
            anchors.centerIn: parent
            spacing: 2
            RollingClock {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatTime(root.clockDate, "HH:mm")
                fontFamily: Theme.font.display
                fontPixelSize: 52
                textColor: LivePalette.color.onSurface
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatDate(root.clockDate, "dddd, MMMM d")
                font.pixelSize: 15
                font.weight: Font.Medium
                color: LivePalette.color.primary
            }
        }
    }
}
