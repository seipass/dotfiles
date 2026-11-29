import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Polkit
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

PanelWindow {
    id: root

    property bool showPassword: false
    property bool submitting: false
    property bool closing: false
    property string errorHint: ""
    property real shakeOffset: 0

    readonly property var activeFlow: agent.flow
    readonly property bool isOpen: agent.isActive && !!activeFlow && !activeFlow.isCompleted && !activeFlow.isCancelled

    function focusMonitor() {
        for (let i = 0; i < Quickshell.screens.length; ++i) {
            const candidate = Quickshell.screens[i];
            const monitor = Hyprland.monitorFor(candidate);
            if (monitor !== null && monitor.focused) {
                screen = candidate;
                return;
            }
        }
        if (!screen && Quickshell.screens.length > 0)
            screen = Quickshell.screens[0];
    }

    function submitAuth() {
        if (!activeFlow || submitting) return;
        submitting = true;
        errorHint = "";
        activeFlow.submit(passwordInput.text);
    }

    function cancelAuth() {
        if (activeFlow) activeFlow.cancelAuthenticationRequest();
        closeAnim();
    }

    function openAnim() {
        closeTimer.stop();
        focusMonitor();
        showPassword = false;
        submitting = false;
        errorHint = "";
        passwordInput.text = "";
        closing = false;
        Qt.callLater(() => passwordInput.forceActiveFocus());
    }

    function closeAnim() {
        submitting = false;
        closing = true;
        closeTimer.restart();
    }

    function triggerFailure(msg) {
        submitting = false;
        errorHint = msg || "Authentication failed. Please try again.";
        passwordInput.text = "";
        shakeAnim.restart();
        Qt.callLater(() => passwordInput.forceActiveFocus());
    }

    PolkitAgent {
        id: agent
        onAuthenticationRequestStarted: root.openAnim()
        onIsActiveChanged: {
            if (isActive) root.openAnim();
            else root.closeAnim();
        }
    }

    Connections {
        target: root.activeFlow
        function onAuthenticationFailed() {
            root.triggerFailure(root.activeFlow?.supplementaryMessage || "Incorrect password or authentication failed.");
        }
        function onAuthenticationSucceeded() {
            root.submitting = false;
            root.closeAnim();
        }
        function onAuthenticationRequestCancelled() {
            root.submitting = false;
            root.closeAnim();
        }
        function onIsResponseRequiredChanged() {
            if (root.activeFlow && root.activeFlow.isResponseRequired) {
                root.submitting = false;
                Qt.callLater(() => passwordInput.forceActiveFocus());
            }
        }
        function onSupplementaryMessageChanged() {
            if (root.activeFlow?.supplementaryIsError && root.activeFlow?.supplementaryMessage) {
                root.triggerFailure(root.activeFlow.supplementaryMessage);
            }
        }
        function onFailedChanged() {
            if (root.activeFlow?.failed) {
                root.triggerFailure(root.activeFlow?.supplementaryMessage || "Authentication failed.");
            }
        }
    }

    Timer {
        id: closeTimer
        interval: Theme.motion.exit + 20
        onTriggered: {
            root.closing = false;
            passwordInput.text = "";
        }
    }

    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: root; property: "shakeOffset"; to: -10; duration: 45; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "shakeOffset"; to: 10; duration: 75; easing.type: Easing.InOutCubic }
        NumberAnimation { target: root; property: "shakeOffset"; to: -6; duration: 65; easing.type: Easing.InOutCubic }
        NumberAnimation { target: root; property: "shakeOffset"; to: 0; duration: 85; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootStandard }
    }

    FontLoader { id: uiFont; source: "fonts/GoogleSansFlex.ttf" }
    readonly property string fontName: uiFont.status === FontLoader.Ready ? uiFont.name : Qt.application.font.family

    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    visible: isOpen || closing
    focusable: isOpen
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: isOpen ? null : emptyRegion
    Region { id: emptyRegion; width: 0; height: 0 }

    anchors { left: true; right: true; top: true; bottom: true }

    // Dimmed modal scrim
    Rectangle {
        anchors.fill: parent
        color: LivePalette.color.scrim
        opacity: root.isOpen ? 0.56 : 0.0
        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast; easing.type: Easing.OutCubic } }

        MouseArea {
            anchors.fill: parent
            enabled: root.isOpen
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        }
    }

    // M3 Extra-Large Polkit Dialog Card
    Rectangle {
        id: card
        width: Math.min(430, parent.width - 32)
        implicitHeight: cardCol.implicitHeight + 44
        height: implicitHeight
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: root.shakeOffset
        radius: 28
        color: LivePalette.color.surfaceContainer
        opacity: root.isOpen ? 1.0 : 0.0
        scale: root.isOpen ? 1.0 : 0.90

        Behavior on opacity { NumberAnimation { duration: root.isOpen ? Theme.motion.fast : Theme.motion.exit; easing.type: Easing.OutCubic } }
        Behavior on scale {
            NumberAnimation {
                duration: root.isOpen ? Theme.motion.spatial : Theme.motion.exit
                easing.type: root.isOpen ? Easing.OutBack : Easing.OutCubic
                easing.overshoot: root.isOpen ? Theme.motion.overshootStandard : 0
            }
        }

        ColumnLayout {
            id: cardCol
            anchors.fill: parent
            anchors.margins: 22
            spacing: 16

            // Header
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    Layout.preferredWidth: 44
                    Layout.preferredHeight: 44
                    radius: 22
                    color: LivePalette.color.primaryContainer
                    SymbolIcon {
                        anchors.centerIn: parent
                        implicitWidth: 20
                        implicitHeight: 20
                        iconName: (root.activeFlow && root.activeFlow.iconName) ? root.activeFlow.iconName : "dialog-password-symbolic"
                        tint: LivePalette.color.primary
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        text: "Authentication Required"
                        font.family: Theme.font.display
                        font.pixelSize: 19
                        color: LivePalette.color.onSurface
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: !!(root.activeFlow && root.activeFlow.actionId)
                        text: root.activeFlow ? root.activeFlow.actionId : ""
                        font.family: Theme.font.mono
                        font.pixelSize: 10
                        color: LivePalette.color.onSurfaceVariant
                        elide: Text.ElideRight
                    }
                }

                HeaderIconButton {
                    iconName: "window-close-symbolic"
                    label: "Cancel authentication"
                    onClicked: root.cancelAuth()
                }
            }

            // Policy message
            Text {
                Layout.fillWidth: true
                visible: !!(root.activeFlow && root.activeFlow.message)
                text: root.activeFlow ? root.activeFlow.message : ""
                font.family: root.fontName
                font.pixelSize: 13
                color: LivePalette.color.onSurface
                wrapMode: Text.Wrap
                lineHeight: 1.35
            }

            // Identity chips (single or selector)
            Flow {
                Layout.fillWidth: true
                spacing: 6
                visible: !!(root.activeFlow && root.activeFlow.identities && root.activeFlow.identities.length > 0)

                Repeater {
                    model: root.activeFlow ? root.activeFlow.identities : []
                    delegate: Rectangle {
                        id: idChip
                        required property var modelData
                        readonly property bool selected: root.activeFlow && root.activeFlow.selectedIdentity === modelData
                        readonly property bool clickable: !!(root.activeFlow && root.activeFlow.identities.length > 1)
                        height: 28
                        width: idRow.implicitWidth + 18
                        radius: idMouse.pressed ? 8 : (selected ? 10 : 14)
                        color: selected ? LivePalette.color.primaryContainer : LivePalette.color.surfaceContainerHigh
                        scale: idMouse.pressed ? 0.94 : 1.0
                        Behavior on radius { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }
                        Behavior on scale { NumberAnimation { duration: Theme.motion.spatialFast; easing.type: Easing.OutBack; easing.overshoot: Theme.motion.overshootFast } }

                        Row {
                            id: idRow
                            anchors.centerIn: parent
                            spacing: 6
                            SymbolIcon {
                                width: 13
                                height: 13
                                anchors.verticalCenter: parent.verticalCenter
                                iconName: modelData.isGroup ? "system-users-symbolic" : "avatar-default-symbolic"
                                tint: idChip.selected ? LivePalette.color.primary : LivePalette.color.onSurfaceVariant
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.displayName || modelData.string || "Administrator"
                                font.family: root.fontName
                                font.pixelSize: 11
                                font.weight: idChip.selected ? Font.DemiBold : Font.Medium
                                color: idChip.selected ? LivePalette.color.primary : LivePalette.color.onSurface
                            }
                        }

                        MouseArea {
                            id: idMouse
                            anchors.fill: parent
                            enabled: idChip.clickable && !root.submitting
                            cursorShape: idChip.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: if (root.activeFlow) root.activeFlow.selectedIdentity = idChip.modelData
                        }
                    }
                }
            }

            // Password / Response Input Pill
            Rectangle {
                Layout.fillWidth: true
                visible: !root.activeFlow || root.activeFlow.isResponseRequired
                implicitHeight: 48
                radius: 16
                color: LivePalette.color.surfaceContainerHigh
                border.width: passwordInput.activeFocus ? 2 : 0
                border.color: (root.errorHint || root.activeFlow?.supplementaryIsError)
                    ? LivePalette.color.error : LivePalette.color.primary

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 8
                    spacing: 8

                    TextInput {
                        id: passwordInput
                        Layout.fillWidth: true
                        focus: root.isOpen
                        enabled: !root.submitting
                        color: LivePalette.color.onSurface
                        selectionColor: LivePalette.color.primaryContainer
                        selectedTextColor: LivePalette.color.onSurface
                        font.family: root.fontName
                        font.pixelSize: 14
                        echoMode: (root.activeFlow?.responseVisible || root.showPassword) ? TextInput.Normal : TextInput.Password
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        onAccepted: root.submitAuth()
                        Keys.onEscapePressed: root.cancelAuth()

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            text: (root.activeFlow && root.activeFlow.inputPrompt)
                                ? root.activeFlow.inputPrompt.replace(/:\s*$/, "") : "Password"
                            font.family: root.fontName
                            font.pixelSize: 13
                            color: LivePalette.color.onSurfaceVariant
                            visible: parent.text.length === 0
                        }
                    }

                    HeaderIconButton {
                        visible: !(root.activeFlow?.responseVisible)
                        implicitWidth: 32
                        implicitHeight: 32
                        radius: 16
                        iconName: root.showPassword ? "view-conceal-symbolic" : "view-reveal-symbolic"
                        label: root.showPassword ? "Hide password" : "Show password"
                        onClicked: root.showPassword = !root.showPassword
                    }
                }
            }

            // Error / Supplementary Info Banner
            Rectangle {
                readonly property string msg: root.errorHint || root.activeFlow?.supplementaryMessage || ""
                readonly property bool isErr: !!(root.errorHint || root.activeFlow?.supplementaryIsError)
                visible: msg.length > 0
                Layout.fillWidth: true
                radius: 14
                color: isErr ? LivePalette.color.errorContainer : LivePalette.color.surfaceContainerHigh
                implicitHeight: bannerTxt.implicitHeight + 16

                Text {
                    id: bannerTxt
                    anchors.fill: parent
                    anchors.margins: 10
                    text: parent.msg
                    font.family: root.fontName
                    font.pixelSize: 12
                    color: parent.isErr ? LivePalette.color.error : LivePalette.color.onSurfaceVariant
                    wrapMode: Text.Wrap
                }
            }

            // Action Buttons
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                SettingsActionButton {
                    Layout.fillWidth: true
                    text: "Cancel"
                    onClicked: root.cancelAuth()
                }

                SettingsActionButton {
                    Layout.fillWidth: true
                    primary: true
                    text: root.submitting ? "Verifying…" : "Authenticate"
                    enabled: !root.submitting
                    onClicked: root.submitAuth()
                }
            }
        }
    }
}
