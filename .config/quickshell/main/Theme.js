.pragma library

// Windows 11 Fluent Design (Dark Mica / Acrylic) palette & tokens
var color = {
    // Base Mica / Acrylic dark surfaces
    surface: "#e6202020",
    surfaceSolid: "#202020",
    surfaceContainer: "#eb272727",
    surfaceContainerHigh: "#323232",
    surfaceFooter: "#f21c1c1c",
    surfaceHover: "#14ffffff",
    surfacePressed: "#0affffff",
    surfaceActive: "#1affffff",

    // Windows 11 Dark Accent Blue (SystemAccentColorLight2)
    primary: "#60cdff",
    primaryHover: "#76d4ff",
    primaryPressed: "#4cc2f8",
    primaryContainer: "#2660cdff",
    onPrimary: "#000000",

    // Text & Stroke hierarchy
    onSurface: "#ffffff",
    onSurfaceVariant: "#b8b8b8",
    onSurfaceMuted: "#8a8a8a",
    outline: "#1effffff",
    outlineVariant: "#16ffffff",
    outlineStrong: "#2cffffff",

    // Semantic
    error: "#ff99a4",
    errorContainer: "#442726",
    warning: "#fce100",
    success: "#6ccb5f",
    scrim: "#66000000"
};

var shape = {
    // Legacy compatibility keys kept so auxiliary panels (SidebarTools/Settings) keep working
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

    // Windows 11 Fluent geometry
    taskbarHeight: 48,
    flyoutRadius: 8,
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
    // Fluent Design motion: crisp deceleration, no cartoonish bounce
    fast: 120,
    standard: 180,
    emphasized: 240,
    exit: 150,

    spatialFast: 140,
    spatial: 210,
    spatialSlow: 260,
    overshootFast: 0.0,
    overshootStandard: 0.0,
    overshootGentle: 0.0,

    springLead: 8.5,
    dampingLead: 0.78,
    springTrail: 5.5,
    dampingTrail: 0.82
};

function resolveUiFont() {
    if (typeof Qt === "undefined") return "Noto Sans CJK JP";
    var families = Qt.fontFamilies();
    var candidates = [
        "Segoe UI Variable",
        "Segoe UI",
        "Inter",
        "Google Sans Flex",
        "Noto Sans CJK JP",
        "Adwaita Sans"
    ];
    for (var i = 0; i < candidates.length; ++i) {
        if (families.indexOf(candidates[i]) >= 0) return candidates[i];
    }
    return "Noto Sans CJK JP";
}

function resolveEmojiFont() {
    if (typeof Qt === "undefined") return "emoji";
    var families = Qt.fontFamilies();
    var candidates = ["Segoe UI Emoji", "Noto Color Emoji", "Apple Color Emoji", "Twemoji", "EmojiOne Color", "Noto Emoji"];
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
