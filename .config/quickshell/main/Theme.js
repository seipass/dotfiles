.pragma library

// Authentic Windows 11 (24H2) Fluent Design System 2 / WinUI 3 Dark Mode Tokens
var color = {
    // Translucent Acrylic & Mica surfaces (paired with Hyprland Gaussian blur + noise)
    taskbarBg: "#a61c1c1c",          // Taskbar Acrylic (~65% alpha — wallpaper glows luminously through)
    surface: "#b4202020",            // Base Acrylic Surface (~70% alpha)
    surfaceSolid: "#202020",         // Solid Application Mica Base (Settings window main pane)
    surfaceMicaAlt: "#1c1c1c",       // Deeper Mica Alt (Settings navigation pane / titlebar)
    surfaceContainer: "#b8202020",   // Flyout Acrylic Base (~72% alpha: Start, Quick Settings, Calendar, Widgets, Alt+Tab, Win+V)
    surfaceFlyout: "#c4242424",      // Context Menus & Tooltips Acrylic (~77% alpha)
    surfaceContainerHigh: "#16ffffff", // Translucent elevated glass surface inside Acrylic (NEVER opaque solid!)
    surfaceInput: "#44101010",       // Translucent smoky glass input box on Acrylic surfaces
    surfaceCard: "#0dffffff",        // WinUI 3 CardBackgroundFillColorDefault (5% white over Mica/Acrylic)
    surfaceCardHover: "#15ffffff",   // Card hover overlay
    surfaceControl: "#0fffffff",     // WinUI 3 ControlFillColorDefault (6% white)
    surfaceControlHover: "#18ffffff",// WinUI 3 ControlFillColorSecondary (9.5% white)
    surfaceControlPressed: "#08ffffff",
    surfaceFooter: "#30000000",      // Translucent dark glass footer slab (lets Acrylic blur shine continuously through!)
    surfaceHover: "#12ffffff",       // SubtleFillColorSecondary (~7% white)
    surfacePressed: "#0affffff",     // SubtleFillColorTertiary
    surfaceActive: "#1affffff",      // Active taskbar / menu / button highlight

    // Windows 11 Dark Accent Ramp (Default Windows Blue)
    primary: "#60cdff",              // SystemAccentColorLight2
    primaryHover: "#72d3ff",         // Hover state
    primaryPressed: "#4ec2f7",       // Pressed state
    primaryDark: "#0078d4",          // SystemAccentColor base
    primaryContainer: "#2660cdff",   // Subtle accent tint
    onPrimary: "#000000",            // TextOnAccentFillColorPrimary

    // Typography Hierarchy (WinUI 3 TextFillColor*)
    onSurface: "#ffffff",            // TextFillColorPrimary
    onSurfaceVariant: "#d4d4d4",     // TextFillColorSecondary (~83% white)
    onSurfaceMuted: "#9a9a9a",       // TextFillColorTertiary (~60% white)

    // Elevation Strokes (WinUI 3 ControlStrokeColor* / SurfaceStrokeColor*)
    outline: "#24ffffff",            // Outer Acrylic glass 1px border
    outlineTop: "#30ffffff",         // Top specular bevel edge on controls/cards
    outlineVariant: "#14ffffff",     // Subtle inner divider / card border
    outlineStrong: "#34ffffff",      // Focused input / menu border
    divider: "#16ffffff",            // DividerStrokeColorDefault

    // Semantic
    error: "#ff99a4",
    errorFill: "#c42b1c",            // Win11 caption close-button red
    errorContainer: "#442726",
    warning: "#fce100",
    success: "#6ccb5f",
    scrim: "#66000000"
};

var type = {
    // Exact Japanese Windows 11 WinUI 3 Type Ramp (100% DPI)
    caption: 12,
    body: 14,
    bodyStrong: 14,
    subtitle: 20,
    title: 28,
    display: 40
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

    // Exact Windows 11 WinUI 3 CornerRadius Tokens
    taskbarHeight: 48,
    flyoutRadius: 8,     // OverlayCornerRadius
    windowRadius: 8,     // Top-level window corners
    cardRadius: 4,       // ControlCornerRadius for WinUI 3 SettingsCards
    controlRadius: 4,    // ControlCornerRadius for buttons, inputs, menu items
    dialogRadius: 8,     // ContentDialog
    fullRadius: 9999
};

var spacing = {
    extraSmall: 4,
    small: 8,
    medium: 12,
    large: 16
};

var motion = {
    // Authentic Windows 11 (24H2) Fluent 2 / WinUI 3 motion timings (ms)
    fast: 100,
    standard: 180,
    emphasized: 260,
    exit: 155,
    flyoutEnter: 190,
    flyoutExit: 120,
    sheetEnter: 280,
    sheetExit: 175,
    menuEnter: 185,
    menuExit: 115,

    // Smooth Windows 11 exponential deceleration / crisp acceleration curves for Qt Easing.BezierSpline
    enterCurve: [0.16, 1.0, 0.30, 1.0, 1.0, 1.0],
    exitCurve: [0.55, 0.0, 1.0, 0.45, 1.0, 1.0],
    standardCurve: [0.22, 1.0, 0.36, 1.0, 1.0, 1.0],

    spatialFast: 150,
    spatial: 210,
    spatialSlow: 280,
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
