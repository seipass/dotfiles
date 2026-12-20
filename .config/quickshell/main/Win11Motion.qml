import QtQuick
import "Theme.js" as Theme

// True per-window VSync-locked Windows 11 Fluent motion engine for Wayland PanelWindows.
// Drives progress directly from Qt 6 FrameAnimation (bound to this PanelWindow's native
// wl_surface.frame callback at 144Hz/100Hz) instead of Qt's multi-window 60Hz QUnifiedTimer,
// eliminating 2-3-2 refresh-rate judder AND Wayland first-frame map teleporting.
Item {
    id: ctrl
    width: 0
    height: 0
    visible: true

    property bool opened: false
    property bool windowVisible: false
    property real progress: 0.0
    property int enterDuration: Theme.motion.sheetEnter
    property int exitDuration: Theme.motion.sheetExit
    property var enterCurve: Theme.motion.enterCurve
    property var exitCurve: Theme.motion.exitCurve

    // Internal animation state
    property int _phase: 0        // 0=idle, 1=warmup(wait for Wayland map+VSync), 2=animating
    property int _warmupTicks: 0
    property real _elapsedMs: 0.0
    property real _durationMs: 280.0
    property real _fromVal: 0.0
    property real _toVal: 1.0
    property bool _entering: true

    signal entered()
    signal exited()

    function _sampleBezier(curve, t) {
        if (t <= 0.0) return 0.0;
        if (t >= 1.0) return 1.0;
        const x1 = curve[0], y1 = curve[1], x2 = curve[2], y2 = curve[3];
        // Solve Bx(u) = t using Newton-Raphson with bisection fallback
        let lo = 0.0, hi = 1.0, u = t;
        for (let i = 0; i < 7; ++i) {
            const inv = 1.0 - u;
            const bx = 3.0 * inv * inv * u * x1 + 3.0 * inv * u * u * x2 + u * u * u;
            const err = bx - t;
            if (Math.abs(err) < 1e-6) break;
            if (err < 0.0) lo = u; else hi = u;
            const d = 3.0 * inv * inv * x1 + 6.0 * inv * u * (x2 - x1) + 3.0 * u * u * (1.0 - x2);
            if (d > 1e-5) {
                const next = u - err / d;
                u = (next > lo && next < hi) ? next : 0.5 * (lo + hi);
            } else {
                u = 0.5 * (lo + hi);
            }
        }
        const inv = 1.0 - u;
        return 3.0 * inv * inv * u * y1 + 3.0 * inv * u * u * y2 + u * u * u;
    }

    function _startRun(entering) {
        _phase = 2;
        _entering = entering;
        _elapsedMs = 0.0;
        _fromVal = progress;
        _toVal = entering ? 1.0 : 0.0;
        const dist = Math.abs(_toVal - _fromVal);
        const baseDur = entering ? enterDuration : exitDuration;
        _durationMs = Math.max(45.0, baseDur * Math.max(0.2, dist));
        vsyncDriver.running = true;
        fallbackTimer.stop();
    }

    FrameAnimation {
        id: vsyncDriver
        running: false
        onTriggered: {
            if (ctrl._phase === 1) {
                ctrl._warmupTicks += 1;
                if (ctrl._warmupTicks >= 2) {
                    if (ctrl.opened) ctrl._startRun(true);
                    else { ctrl._phase = 0; running = false; }
                }
                return;
            }
            if (ctrl._phase !== 2) {
                running = false;
                return;
            }
            // Clamp per-frame delta to prevent single-frame stutter spikes from teleporting the card
            const dtMs = Math.max(1.0, Math.min(25.0, frameTime * 1000.0));
            ctrl._elapsedMs += dtMs;
            const norm = Math.min(1.0, ctrl._elapsedMs / ctrl._durationMs);
            const curve = ctrl._entering ? ctrl.enterCurve : ctrl.exitCurve;
            const eased = ctrl._sampleBezier(curve, norm);
            ctrl.progress = ctrl._fromVal + (ctrl._toVal - ctrl._fromVal) * eased;

            if (norm >= 1.0) {
                ctrl.progress = ctrl._toVal;
                ctrl._phase = 0;
                running = false;
                if (ctrl._entering) {
                    if (ctrl.opened) ctrl.entered();
                } else {
                    if (!ctrl.opened) {
                        ctrl.windowVisible = false;
                        ctrl.exited();
                    }
                }
            }
        }
    }

    // Fallback in case a monitor is asleep / FrameAnimation does not tick within 50ms
    Timer {
        id: fallbackTimer
        interval: 50
        onTriggered: {
            if (ctrl._phase === 1 && ctrl.opened) {
                ctrl._startRun(true);
            }
        }
    }

    function open() {
        if (opened && (_phase !== 0 || progress >= 0.999)) return;
        opened = true;
        if (!windowVisible) {
            progress = 0.0;
            windowVisible = true;
            _phase = 1;
            _warmupTicks = 0;
            vsyncDriver.running = true;
            fallbackTimer.restart();
        } else {
            // Seamlessly interrupt close animation from exact current progress
            _startRun(true);
        }
    }

    function close() {
        if (!opened && !windowVisible) return;
        opened = false;
        fallbackTimer.stop();
        if (!windowVisible || progress <= 0.001) {
            progress = 0.0;
            _phase = 0;
            vsyncDriver.running = false;
            windowVisible = false;
            exited();
            return;
        }
        _startRun(false);
    }

    function snapClosed() {
        opened = false;
        fallbackTimer.stop();
        _phase = 0;
        vsyncDriver.running = false;
        progress = 0.0;
        windowVisible = false;
    }
}
