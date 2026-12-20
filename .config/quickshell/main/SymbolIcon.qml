import Quickshell
import QtQuick
import QtQuick.Effects
import "Theme.js" as Theme

Item {
    id: symbol
    property string iconName
    property color tint: LivePalette.color.onSurface
    implicitWidth: 16
    implicitHeight: 16

    readonly property var fluentMap: ({
        "system-search-symbolic": "search",
        "edit-find-symbolic": "search",
        "window-close-symbolic": "close",
        "emblem-system-symbolic": "personalize",
        "preferences-system-symbolic": "settings",
        "system-shutdown-symbolic": "power",
        "system-reboot-symbolic": "restart",
        "system-log-out-symbolic": "signout",
        "weather-clear-night-symbolic": "night-light",
        "night-light-symbolic": "night-light",
        "preferences-system-notifications-symbolic": "bell",
        "notifications-disabled-symbolic": "bell-off",
        "network-wireless-signal-excellent-symbolic": "wifi-4",
        "network-wireless-signal-good-symbolic": "wifi-4",
        "network-wireless-signal-weak-symbolic": "wifi-4",
        "network-wireless-symbolic": "wifi-4",
        "network-wireless-offline-symbolic": "globe-off",
        "network-wired-symbolic": "ethernet",
        "bluetooth-active-symbolic": "bluetooth",
        "bluetooth-symbolic": "bluetooth",
        "audio-volume-high-symbolic": "volume-3",
        "audio-volume-medium-symbolic": "volume-2",
        "audio-volume-low-symbolic": "volume-1",
        "audio-volume-muted-symbolic": "volume-mute",
        "audio-input-microphone-symbolic": "mic",
        "microphone-sensitivity-muted-symbolic": "mic-off",
        "display-brightness-symbolic": "brightness",
        "pan-up-symbolic": "chevron-up",
        "pan-down-symbolic": "chevron-down",
        "pan-end-symbolic": "chevron-right",
        "pan-start-symbolic": "chevron-left",
        "go-next-symbolic": "chevron-right",
        "go-previous-symbolic": "chevron-left",
        "go-up-symbolic": "chevron-up",
        "go-down-symbolic": "chevron-down",
        "media-playback-start-symbolic": "play",
        "media-playback-pause-symbolic": "pause",
        "media-playback-stop-symbolic": "stop",
        "media-skip-backward-symbolic": "prev",
        "media-skip-forward-symbolic": "next",
        "audio-x-generic-symbolic": "music",
        "view-pin-symbolic": "pin",
        "user-trash-symbolic": "delete",
        "edit-delete-symbolic": "delete",
        "edit-clear-symbolic": "delete",
        "edit-paste-symbolic": "clipboard",
        "edit-copy-symbolic": "copy",
        "window-new-symbolic": "window-new",
        "folder-symbolic": "folder",
        "folder-open-symbolic": "folder",
        "folder-new-symbolic": "folder",
        "view-refresh-symbolic": "refresh",
        "list-add-symbolic": "add",
        "view-more-symbolic": "more",
        "document-edit-symbolic": "edit",
        "document-save-symbolic": "save",
        "document-open-symbolic": "folder",
        "document-new-symbolic": "add",
        "applets-screenshooter-symbolic": "snip",
        "camera-photo-symbolic": "camera",
        "media-record-symbolic": "record",
        "object-select-symbolic": "check",
        "emblem-default-symbolic": "check",
        "preferences-desktop-screensaver-symbolic": "caffeine",
        "caffeine-cup-full": "caffeine",
        "security-high-symbolic": "shield",
        "dialog-information-symbolic": "info",
        "dialog-warning-symbolic": "warning",
        "utilities-system-monitor-symbolic": "taskmgr",
        "computer-symbolic": "system",
        "preferences-system-network-symbolic": "ethernet",
        "multimedia-volume-control-symbolic": "sound-output",
        "software-update-available-symbolic": "update",
        "input-keyboard-symbolic": "keyboard",
        "preferences-desktop-locale-symbolic": "globe",
        "preferences-system-time-symbolic": "timer",
        "alarm-symbolic": "timer",
        "applications-graphics-symbolic": "personalize",
        "view-grid-symbolic": "snip-window",
        "view-app-grid-symbolic": "snip-window",
        "focus-windows-symbolic": "snip-window",
        "insert-link-symbolic": "globe",
        "image-x-generic-symbolic": "camera",
        "video-x-generic-symbolic": "record",
        "text-x-generic-symbolic": "edit",
        "accessories-text-editor-symbolic": "edit",
        "package-x-generic-symbolic": "folder"
    })

    readonly property string mappedFluent: fluentMap[symbol.iconName] || ""

    FluentIcon {
        visible: symbol.mappedFluent !== ""
        anchors.fill: parent
        name: symbol.mappedFluent
        tint: symbol.tint
    }

    Image {
        visible: symbol.mappedFluent === "" && symbol.iconName !== ""
        anchors.fill: parent
        source: visible ? Quickshell.iconPath(symbol.iconName) : ""
        sourceSize.width: 32
        sourceSize.height: 32
        smooth: true
        mipmap: true
        layer.enabled: true
        layer.effect: MultiEffect {
            brightness: 1
            colorization: 1
            colorizationColor: symbol.tint
        }
    }
}
