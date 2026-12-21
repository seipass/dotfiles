import QtQuick
import "Theme.js" as Theme

// Genuine Microsoft Windows 11 Segoe Fluent Icons renderer
Item {
    id: root
    property string name: "info"
    property color tint: Theme.color.onSurface
    property bool flipX: false
    implicitWidth: 16
    implicitHeight: 16

    readonly property var glyphMap: ({
        "search":        "\uE721",
        "wifi-4":        "\uE701",
        "wifi-off":      "\uF384",
        "ethernet":      "\uE839",
        "globe-off":     "\uE774",
        "globe":         "\uE774",
        "volume-mute":   "\uE74F",
        "volume-1":      "\uE993",
        "volume-2":      "\uE994",
        "volume-3":      "\uE767",
        "sound-output":  "\uE7F5",
        "mic":           "\uE720",
        "mic-off":       "\uEC54",
        "bluetooth":     "\uE702",
        "brightness":    "\uE706",
        "night-light":   "\uE708",
        "bell":          "\uEA8F",
        "bell-off":      "\uE7ED",
        "caffeine":      "\uEC32",
        "settings":      "\uE713",
        "power":         "\uE7E8",
        "restart":       "\uE777",
        "signout":       "\uF3B1",
        "close":         "\uE8BB",
        "minimize":      "\uE921",
        "maximize":      "\uE922",
        "chevron-up":    "\uE70E",
        "chevron-down":  "\uE70D",
        "chevron-left":  "\uE76B",
        "chevron-right": "\uE76C",
        "triangle-up":   "\uEDDB",
        "triangle-down": "\uEDDC",
        "pin":           "\uE718",
        "unpin":         "\uE77A",
        "end-task":      "\uF140",
        "copy":          "\uE8C8",
        "cut":           "\uE8C6",
        "delete":        "\uE74D",
        "rename":        "\uE8AC",
        "edit":          "\uE70F",
        "clipboard":     "\uE77F",
        "emoji":         "\uE76E",
        "folder":        "\uE8B7",
        "display":       "\uE7F4",
        "personalize":   "\uE771",
        "info":          "\uE946",
        "refresh":       "\uE72C",
        "add":           "\uE710",
        "check":         "\uE73E",
        "more":          "\uE712",
        "play":          "\uE768",
        "pause":         "\uE769",
        "stop":          "\uE71A",
        "prev":          "\uE892",
        "next":          "\uE893",
        "music":         "\uE8D6",
        "timer":         "\uE823",
        "camera":        "\uE722",
        "record":        "\uE7C8",
        "snip":          "\uF407",
        "snip-rect":     "\uF407",
        "snip-window":   "\uE737",
        "snip-full":     "\uE740",
        "window-new":    "\uE8A7",
        "shield":        "\uEA18",
        "eye":           "\uE7B3",
        "eye-off":       "\uED1A",
        "warning":       "\uE7BA",
        "keyboard":      "\uE765",
        "save":          "\uE74E",
        "system":        "\uE770",
        "taskmgr":       "\uE9D9",
        "update":        "\uE895",
        "battery":       "\uE83F",
        "airplane":      "\uE709"
    })

    readonly property string glyph: glyphMap[root.name] || ""

    Text {
        visible: root.name !== "" && root.glyph !== ""
        anchors.centerIn: parent
        text: root.glyph
        font.family: "Segoe Fluent Icons"
        font.pixelSize: Math.max(8, Math.round(Math.min(root.width > 0 ? root.width : root.implicitWidth, root.height > 0 ? root.height : root.implicitHeight)))
        color: root.tint
        renderType: Text.QtRendering
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        transform: Scale {
            origin.x: width / 2
            xScale: root.flipX ? -1 : 1
        }
    }
}
