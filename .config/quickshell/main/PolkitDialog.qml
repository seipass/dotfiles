import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Polkit
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import "Theme.js" as Theme

// Authentic Windows 11 "Windows Security" / UAC Credential Prompt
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
            if (monitor !== null && monitor.focused) { screen = candidate; return; }
        }
        if (!screen && Quickshell.screens.length > 0) screen = Quickshell.screens[0];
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
        errorHint = msg || "パスワードが正しくありません。もう一度入力してください。";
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
            root.triggerFailure(root.activeFlow?.supplementaryMessage || "パスワードが正しくありません。");
        }
        function onAuthenticationSucceeded() { root.submitting = false; root.closeAnim(); }
        function onAuthenticationRequestCancelled() { root.submitting = false; root.closeAnim(); }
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
                root.triggerFailure(root.activeFlow?.supplementaryMessage || "認証に失敗しました。");
            }
        }
    }

    Timer {
        id: closeTimer
        interval: Theme.motion.exit + 20
        onTriggered: { root.closing = false; passwordInput.text = ""; }
    }

    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: root; property: "shakeOffset"; to: -8; duration: 40; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "shakeOffset"; to: 8; duration: 65; easing.type: Easing.InOutCubic }
        NumberAnimation { target: root; property: "shakeOffset"; to: -5; duration: 55; easing.type: Easing.InOutCubic }
        NumberAnimation { target: root; property: "shakeOffset"; to: 0; duration: 60; easing.type: Easing.OutCubic }
    }

    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    visible: isOpen || closing
    focusable: isOpen
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "win11-acrylic"
    WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: isOpen ? null : emptyRegion
    Region { id: emptyRegion; width: 0; height: 0 }
    anchors { left: true; right: true; top: true; bottom: true }

    // UAC Secure Desktop Dimmer
    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: root.isOpen ? 0.62 : 0.0
        Behavior on opacity { NumberAnimation { duration: Theme.motion.fast } }
        MouseArea { anchors.fill: parent; enabled: root.isOpen }
    }

    // Windows 11 UAC / Security Dialog Box (456px wide, 8px radius, Win11 blue accent header strip + dark footer)
    Rectangle {
        id: card
        width: Math.min(456, parent.width - 32)
        height: mainCol.implicitHeight
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: root.shakeOffset
        radius: Theme.shape.dialogRadius
        color: "#f2262626"
        border.width: 1
        border.color: Theme.color.outlineStrong
        clip: true
        opacity: root.isOpen ? 1.0 : 0.0
        scale: root.isOpen ? 1.0 : 0.96
        Behavior on opacity {
            NumberAnimation {
                duration: root.isOpen ? 140 : Theme.motion.flyoutExit
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.isOpen ? Theme.motion.enterCurve : Theme.motion.exitCurve
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: root.isOpen ? Theme.motion.flyoutEnter : Theme.motion.flyoutExit
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.isOpen ? Theme.motion.enterCurve : Theme.motion.exitCurve
            }
        }

        ColumnLayout {
            id: mainCol
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 0

            // Top Window Titlebar Strip ("Windows セキュリティ")
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                color: "#1e1e1e"

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 4
                    spacing: 8

                    FluentIcon { implicitWidth: 14; implicitHeight: 14; name: "shield"; tint: Theme.color.primary }
                    Text {
                        text: "Windows セキュリティ"
                        font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurface
                        Layout.fillWidth: true
                    }
                    Rectangle {
                        width: 40; height: 32; radius: Theme.shape.controlRadius
                        color: uacCloseMouse.containsMouse ? Theme.color.errorFill : "transparent"
                        FluentIcon { anchors.centerIn: parent; implicitWidth: 11; implicitHeight: 11; name: "close"; tint: "#ffffff" }
                        MouseArea {
                            id: uacCloseMouse
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.cancelAuth()
                        }
                    }
                }
            }

            // Dialog Body
            ColumnLayout {
                Layout.fillWidth: true
                Layout.margins: 24
                spacing: 14

                Text {
                    Layout.fillWidth: true
                    text: "このアプリがデバイスに変更を加えることを許可しますか?"
                    font.family: Theme.font.ui
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                    color: Theme.color.onSurface
                    wrapMode: Text.Wrap
                }

                // Action & Policy info block
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        width: 40; height: 40; radius: Theme.shape.cardRadius
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#4cc2ff" }
                            GradientStop { position: 1.0; color: "#0067c0" }
                        }
                        FluentIcon { anchors.centerIn: parent; implicitWidth: 22; implicitHeight: 22; name: "shield"; tint: "#ffffff" }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            Layout.fillWidth: true
                            text: (root.activeFlow && root.activeFlow.message) ? root.activeFlow.message : "管理者権限が必要です"
                            font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurface; wrapMode: Text.Wrap
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: !!(root.activeFlow && root.activeFlow.actionId)
                            text: root.activeFlow ? ("確認済み発行元: " + root.activeFlow.actionId) : ""
                            font.family: Theme.font.ui; font.pixelSize: 12; color: Theme.color.onSurfaceMuted; elide: Text.ElideRight
                        }
                    }
                }

                // Identity selector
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
                            height: 28
                            width: idTxt.implicitWidth + 20
                            radius: Theme.shape.controlRadius
                            color: selected ? Theme.color.primaryContainer : Theme.color.surfaceControl
                            border.width: 1
                            border.color: selected ? Theme.color.primary : Theme.color.outlineVariant
                            Text {
                                id: idTxt
                                anchors.centerIn: parent
                                text: modelData.displayName || modelData.string || "Administrator"
                                font.family: Theme.font.ui; font.pixelSize: 12
                                color: selected ? Theme.color.primary : Theme.color.onSurface
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !root.submitting && root.activeFlow && root.activeFlow.identities.length > 1
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: if (root.activeFlow) root.activeFlow.selectedIdentity = idChip.modelData
                            }
                        }
                    }
                }

                // WinUI 3 PasswordBox
                Rectangle {
                    Layout.fillWidth: true
                    visible: !root.activeFlow || root.activeFlow.isResponseRequired
                    implicitHeight: 36
                    radius: Theme.shape.controlRadius
                    color: "#1c1c1c"
                    border.width: 1
                    border.color: (root.errorHint || root.activeFlow?.supplementaryIsError) ? Theme.color.error : Theme.color.outline
                    clip: true

                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: passwordInput.activeFocus ? 2 : 1
                        color: (root.errorHint || root.activeFlow?.supplementaryIsError)
                            ? Theme.color.error
                            : (passwordInput.activeFocus ? Theme.color.primary : Theme.color.outlineStrong)
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 4
                        spacing: 6

                        TextInput {
                            id: passwordInput
                            Layout.fillWidth: true
                            focus: root.isOpen
                            enabled: !root.submitting
                            color: Theme.color.onSurface
                            selectionColor: Theme.color.primaryContainer
                            selectedTextColor: Theme.color.onSurface
                            font.family: Theme.font.ui
                            font.pixelSize: 13
                            echoMode: (root.activeFlow?.responseVisible || root.showPassword) ? TextInput.Normal : TextInput.Password
                            verticalAlignment: TextInput.AlignVCenter
                            clip: true
                            onAccepted: root.submitAuth()
                            Keys.onEscapePressed: root.cancelAuth()

                            Text {
                                anchors.fill: parent
                                verticalAlignment: TextInput.AlignVCenter
                                text: "パスワード"
                                font.family: Theme.font.ui; font.pixelSize: 13; color: Theme.color.onSurfaceMuted
                                visible: parent.text.length === 0
                            }
                        }

                        Rectangle {
                            visible: !(root.activeFlow?.responseVisible)
                            width: 28; height: 28; radius: Theme.shape.controlRadius
                            color: eyeMouse.containsMouse ? Theme.color.surfaceHover : "transparent"
                            FluentIcon {
                                anchors.centerIn: parent; implicitWidth: 15; implicitHeight: 15
                                name: root.showPassword ? "eye-off" : "eye"
                                tint: Theme.color.onSurfaceVariant
                            }
                            MouseArea {
                                id: eyeMouse
                                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.showPassword = !root.showPassword
                            }
                        }
                    }
                }

                // Error Message
                Text {
                    readonly property string msg: root.errorHint || root.activeFlow?.supplementaryMessage || ""
                    visible: msg.length > 0
                    Layout.fillWidth: true
                    text: msg
                    font.family: Theme.font.ui
                    font.pixelSize: 12
                    color: Theme.color.error
                    wrapMode: Text.Wrap
                }
            }

            // Win11 Dialog Button Footer Slab ("はい" / "いいえ")
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 68
                color: Theme.color.surfaceFooter

                Rectangle {
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    height: 1; color: Theme.color.outlineVariant
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 24
                    anchors.rightMargin: 24
                    spacing: 10

                    SettingsActionButton {
                        Layout.fillWidth: true
                        primary: true
                        text: root.submitting ? "確認中..." : "はい"
                        enabled: !root.submitting
                        onClicked: root.submitAuth()
                    }

                    SettingsActionButton {
                        Layout.fillWidth: true
                        text: "いいえ"
                        onClicked: root.cancelAuth()
                    }
                }
            }
        }
    }
}
