.pragma library

// Windows 11 (23H2 / 24H2) Fluent Design System 2 / WinUI 3 Dark Theme Tokens
var color = {
    // Translucent Acrylic surfaces (paired with Hyprland layer blur)
    taskbarBg: "#cc202020",          // Taskbar Acrylic (~80% alpha over authentic Win11 #202020)
    surface: "#d6202020",            // Mica / Acrylic Primary Flyout Surface (~84% alpha)
    surfaceSolid: "#202020",         // Solid Application Background (Settings window Mica base)
    surfaceMicaAlt: "#1c1c1c",       // Deeper Mica base / Nav pane / Footer
    surfaceContainer: "#de242424",   // Flyout Acrylic base (Start / Quick Settings / Calendar)
    surfaceContainerHigh: "#2d2d2d", // Card / Control elevated surface
    surfaceCard: "#0dffffff",        // WinUI 3 CardBackgroundFillColorDefault (5% white over Mica)
    surfaceCardHover: "#14ffffff",   // Card hover overlay
    surfaceControl: "#0fffffff",     // WinUI 3 ControlFillColorDefault (6% white)
    surfaceControlHover: "#16ffffff",// WinUI 3 ControlFillColorSecondary (8.6% white)
    surfaceControlPressed: "#08ffffff",
    surfaceFooter: "#e61b1b1b",       // Start / Quick Settings / Calendar darker footer slab
    surfaceHover: "#11ffffff",       // SubtleFillColorSecondary (~6.5% white)
    surfacePressed: "#0affffff",     // SubtleFillColorTertiary
    surfaceActive: "#17ffffff",      // Active taskbar / menu highlight

    // Windows 11 Dark Accent Ramp (Default Windows Blue)
    primary: "#60cdff",              // SystemAccentColorLight2 (Dark mode primary accent)
    primaryHover: "#72d3ff",         // Hover state
    primaryPressed: "#4ec2f7",       // Pressed state
    primaryDark: "#0078d4",          // SystemAccentColor base
    primaryContainer: "#2460cdff",   // Subtle accent tint
    onPrimary: "#000000",            // TextOnAccentFillColorPrimary (Dark theme uses black text on #60cdff)

    // Typography Hierarchy (WinUI 3 TextFillColor*)
    onSurface: "#ffffff",            // TextFillColorPrimary
    onSurfaceVariant: "#cfcfcf",     // TextFillColorSecondary (~80% white)
    onSurfaceMuted: "#8d8d8d",       // TextFillColorTertiary (~55% white)

    // Elevation Strokes (WinUI 3 ControlStrokeColor* / SurfaceStrokeColor*)
    outline: "#1cffffff",            // Outer flyout 1px border
    outlineTop: "#28ffffff",         // Top specular bevel edge on controls/cards
    outlineVariant: "#12ffffff",     // Subtle inner divider / card border
    outlineStrong: "#2effffff",      // Focused input / active menu border
    divider: "#14ffffff",            // DividerStrokeColorDefault

    // Semantic
    error: "#ff99a4",
    errorFill: "#c42b1c",            // Win11 close-button red
    errorContainer: "#442726",
    warning: "#fce100",
    success: "#6ccb5f",
    scrim: "#72000000"
};

var shape = {
    // Legacy compatibility keys kept for auxiliary modules
    railReservation: 0,
    railWidth: 0,
    frameEdge: 0,
    frameOuterRadius: 0,
    frameInnerRadius: 0,
    islandReservation: 0,
    islandInset: 0,
    islandHeight: 0,
    islandRadius: 8,
    islandWidth: 560,

    // Exact Windows 11 CornerRadius Tokens
    taskbarHeight: 48,
    flyoutRadius: 8,
    windowRadius: 8,
    cardRadius: 6,
    controlRadius: 4,
    dialogRadius: 8,
    fullRadius: 9999
};

var spacing = {
    extraSmall: 4,
    small: 8,
    medium: 12,
    large: 16
};

var motion = {
    // Exact Windows 11 WinUI 3 Fluent Motion timing & cubic-bezier control points
    fast: 110,
    standard: 167,
    emphasized: 220,
    exit: 110,
    flyoutEnter: 185,
    flyoutExit: 105,

    // Cubic-bezier curves for QML Easing.BezierSpline: [x1, y1, x2, y2, 1, 1]
    enterCurve: [0.1, 0.9, 0.2, 1.0, 1.0, 1.0],
    exitCurve: [0.7, 0.0, 1.0, 0.5, 1.0, 1.0],
    standardCurve: [0.0, 0.0, 0.0, 1.0, 1.0, 1.0],

    spatialFast: 140,
    spatial: 185,
    spatialSlow: 240,
    overshootFast: 0.0,
    overshootStandard: 0.0,
    overshootGentle: 0.0,

    springLead: 9.0,
    dampingLead: 0.85,
    springTrail: 6.0,
    dampingTrail: 0.88
};

function resolveUiFont() {
    if (typeof Qt === "undefined") return "Yu Gothic UI";
    var families = Qt.fontFamilies();
    var candidates = [
        "Yu Gothic UI",
        "Segoe UI Variable",
        "Segoe UI",
        "Noto Sans CJK JP"
    ];
    for (var i = 0; i < candidates.length; ++i) {
        if (families.indexOf(candidates[i]) >= 0) return candidates[i];
    }
    return "Yu Gothic UI";
}

function resolveEmojiFont() {
    if (typeof Qt === "undefined") return "emoji";
    var families = Qt.fontFamilies();
    var candidates = ["Segoe UI Emoji", "Noto Color Emoji", "Apple Color Emoji", "Twemoji", "Noto Emoji"];
    for (var i = 0; i < candidates.length; ++i) {
        if (families.indexOf(candidates[i]) >= 0) return candidates[i];
    }
    return "emoji";
}

var font = {
    display: resolveUiFont(),
    ui: resolveUiFont(),
    mono: "Noto Sans Mono CJK JP",
    emoji: resolveEmojiFont()
};

function translateWeather(desc) {
    if (!desc) return "";
    var d = String(desc).toLowerCase();
    if (/thunder|storm/.test(d)) return "雷雨";
    if (/heavy rain|torrential/.test(d)) return "大雨";
    if (/light rain|drizzle|patchy rain|shower/.test(d)) return "小雨";
    if (/rain/.test(d)) return "雨";
    if (/snow|sleet|blizzard|ice/.test(d)) return "雪";
    if (/fog|mist|haze/.test(d)) return "霧";
    if (/overcast/.test(d)) return "くもり";
    if (/partly cloudy|few clouds/.test(d)) return "晴れ時々くもり";
    if (/cloud/.test(d)) return "くもり";
    if (/sunny|clear/.test(d)) return "晴れ";
    return desc;
}

function cleanTemp(raw) {
    if (!raw) return "";
    return String(raw).trim().replace(/^\+/, "");
}

function jpWeekday(date) {
    var d = date || new Date();
    var names = ["日曜日", "月曜日", "火曜日", "水曜日", "木曜日", "金曜日", "土曜日"];
    return names[d.getDay()] || "";
}
