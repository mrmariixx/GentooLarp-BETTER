//@ pragma Env QSG_RENDER_LOOP=threaded

import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Polkit
import QtQuick
import QtQuick.Effects

// Polkit authentication agent. Runs as its own process
// (qs -p ~/.config/quickshell/polkit.qml) so bar reloads never drop a pending
// request. A small shield pill drops out of the bar on the focused monitor and
// widens into password dots, like the lock screen's prompt. Enter submits,
// Esc cancels.
ShellRoot {
    id: shell

    // Editing files must not re-register the agent mid-request.
    Component.onCompleted: Quickshell.watchFiles = false

    // Registering fails while polkitd isn't up yet or an old agent is still leaving, and
    // the agent never tries again by itself: make a new one a few times.
    LazyLoader { id: slot; active: true; PolkitAgent {} }
    readonly property var agent: slot.item
    Timer {
        property int tries: 0
        interval: slot.active ? 5000 : 100
        repeat: true
        running: !slot.active || (tries < 12 && !(shell.agent?.isRegistered ?? false))
        // in two steps: the old one is only gone after this, and until then a new one does nothing
        onTriggered: {
            if (slot.active) tries++
            slot.active = !slot.active
        }
    }

    readonly property var flow: agent?.flow ?? null
    onFlowChanged: if (flow) prompt.active = true

    // Asked for already, so that the prompt opens on the right monitor in the right colours
    readonly property var monitor: Hyprland.focusedMonitor
    readonly property var colors: Theme.colors

    // Made for the first request; the idle agent goes without it and its fonts
    LazyLoader {
        id: prompt

        Scope {
            id: root

            // Set once all of this is there, so that a request goes the same way whether it built the prompt or found it
            property var flow: null
            Component.onCompleted: flow = Qt.binding(() => shell.flow)

            readonly property bool pending: (shell.agent?.isActive ?? false) && flow !== null && !flow.isCompleted
            property bool checking: false
            property bool succeeded: false     // latched so the open shield shows on the way out

            readonly property string fontFamily: "JetBrainsMono Nerd Font"
            readonly property color base: Theme.colors.barAccent ?? "#ffffff"
            readonly property color accent: Qt.hsla(base.hslHue, base.hslSaturation, Math.max(base.hslLightness, 0.62), 1)
            readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"
            readonly property color failColor: Theme.colors.critRed ?? "#ff4f64"
            readonly property color tint: mix(accent, failColor, fail)
            // The lock screen clock's shades, turning red after a wrong password
            readonly property color accentLight: mix(accent, Qt.rgba(1, 1, 1, 1), 0.36)
            readonly property color accentDeep: Qt.hsla(accent.hslHue, accent.hslSaturation, accent.hslLightness * 0.78, 1)
            readonly property color tintLight: mix(accentLight, mix(failColor, Qt.rgba(1, 1, 1, 1), 0.36), fail)
            readonly property color tintDeep: mix(accentDeep, Qt.hsla(failColor.hslHue, failColor.hslSaturation, failColor.hslLightness * 0.78, 1), fail)

            // Leaving: the pill spins up and shrinks away where it is (0 → 1).
            property bool leaving: false
            property real outro: 0
            // Pop curves, shared by the entrance and the exit. The spin is tied to the
            // pop: it lands exactly as the overshoot peaks, and leaving it starts as the
            // swell peaks.
            function clamp(t) { return Math.max(0, Math.min(1, t)) }
            function popIn(t) { return 1 + 2.70158 * Math.pow(t - 1, 3) + 1.70158 * Math.pow(t - 1, 2) }   // peaks at t ≈ 0.58
            function spinIn(t) { return -360 * Math.pow(1 - clamp(t / 0.58), 3) }
            function popOut(t) { return (1 - t) * (1 - t) * (1 + 3 * t) }   // a pop-in played backwards, swell peaks at t ≈ 0.11
            function spinOut(t) { const q = clamp((t - 0.11) / 0.89); return 360 * q * q }
            property real pop: 0        // entrance, 0 → 1
            NumberAnimation { id: popAnimation; target: root; property: "pop"; from: 0; to: 1; duration: 420 }

            onPendingChanged: {
                if (pending) {
                    outroAnimation.stop()
                    leaving = false
                    outro = 0
                    popAnimation.restart()
                } else if (pop > 0.01) {
                    input.text = ""     // narrow back to a circle while it spins
                    leaving = true
                    outroAnimation.restart()
                }
            }
            NumberAnimation {
                id: outroAnimation
                target: root; property: "outro"; from: 0; to: 1; duration: 440
                onFinished: {
                    root.leaving = false
                    root.pop = 0
                }
            }

            property real shake: 1      // 0 → 1 while the pill shakes
            property real fail: 0       // red tint after a wrong password
            property real wave: 0

            function mix(a, b, t) {
                return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
            }
            function submit() {
                if (!flow || !flow.isResponseRequired || checking || input.text === "") return
                checking = true
                flow.submit(input.text)
            }
            function cancel() {
                checking = false
                flow?.cancelAuthenticationRequest()
            }

            onFlowChanged: {
                checking = false
                if (flow) {
                    succeeded = false
                    input.text = ""
                }
            }
            Connections {
                target: root.flow
                ignoreUnknownSignals: true
                function onAuthenticationSucceeded() {
                    root.checking = false
                    root.succeeded = true
                    input.text = ""
                }
                function onAuthenticationFailed() {
                    root.checking = false
                    input.text = ""
                    failAnimation.restart()
                }
                function onIsResponseRequiredChanged() {
                    if (!root.flow.isResponseRequired || !root.checking) return
                    root.checking = false
                    input.text = ""     // a second question (a code, say) starts empty
                }
            }

            ParallelAnimation {
                id: failAnimation
                NumberAnimation { target: root; property: "shake"; from: 0; to: 1; duration: 460 }
                SequentialAnimation {
                    PropertyAction { target: root; property: "fail"; value: 1 }
                    PauseAnimation { duration: 750 }
                    NumberAnimation { target: root; property: "fail"; to: 0; duration: 320; easing.type: Easing.OutCubic }
                }
            }
            NumberAnimation on wave {
                running: root.checking
                from: 0; to: 2 * Math.PI
                duration: 900
                loops: Animation.Infinite
            }

            Spring { id: typing; target: input.text.length > 0 || root.checking ? 1 : 0; omega: 22; zeta: 0.75 }
            Spring { id: checkMix; target: root.checking ? 1 : 0; omega: 14; zeta: 1 }
            // Dots on screen: grows with each key at once, but lags on delete so the
            // removed dots can shrink away before the Repeater drops them.
            readonly property int dotCount: Math.max(0, Math.min(input.text.length, Math.floor((win.width - 140) / 16)))
            // A ListModel rather than a number, so the Repeater only adds or drops the
            // dots that changed instead of rebuilding them all.
            ListModel { id: dotModel }
            onDotCountChanged: {
                while (dotModel.count < dotCount) dotModel.append({})
                if (dotModel.count > dotCount) trim.restart()
            }
            Timer {
                id: trim
                interval: 320
                onTriggered: if (dotModel.count > root.dotCount) dotModel.remove(root.dotCount, dotModel.count - root.dotCount)
            }

            Spring {
                id: pillWidth
                target: typing.target === 0 ? 64
                      : Math.min(win.width - 80, Math.max(220 + 6 * Math.min(input.text.length, 16), 16 * input.text.length + 72))
                omega: 26
                zeta: 0.6
            }

            PanelWindow {
                id: win

                // Stay mapped until the pill has spun away.
                visible: root.pending || root.leaving
                screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
                anchors { top: true; bottom: true; left: true; right: true }
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.namespace: "quickshell-polkit"
                WlrLayershell.keyboardFocus: root.pending ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
                color: "transparent"

                // Dim; the layer rule blurs the desktop under it.
                Rectangle {
                    anchors.fill: parent
                    color: "black"
                    opacity: 0.35 * root.clamp(root.pop * 2.5) * (1 - root.outro)
                    MouseArea { anchors.fill: parent }  // swallow clicks outside the pill
                }

                // Catches the keys; nothing of it is drawn.
                TextInput {
                    id: input
                    width: 0
                    height: 0
                    opacity: 0
                    focus: true
                    readOnly: root.checking     // not disabled, or Esc would be dead too
                    echoMode: TextInput.Password
                    Keys.onReturnPressed: root.submit()
                    Keys.onEnterPressed: root.submit()
                    Keys.onEscapePressed: root.cancel()
                }

                Item {
                    id: pill
                    readonly property real restY: win.height * 0.5
                    width: pillWidth.value
                    height: 64
                    x: (parent.width - width) / 2 + Math.sin(root.shake * Math.PI * 6) * 14 * (1 - root.shake)
                    y: restY - height / 2
                    scale: root.leaving ? root.popOut(root.outro) : root.popIn(root.pop)
                    rotation: root.leaving ? root.spinOut(root.outro) : root.spinIn(root.pop)
                    opacity: root.leaving ? 1 - root.clamp((root.outro - 0.6) / 0.4) : root.clamp(root.pop * 4)

                    // A faint wash of colour under the pill, flaring on a wrong password
                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: root.tint
                        opacity: 0.18 + 0.3 * root.fail
                        layer.enabled: true
                        layer.effect: MultiEffect {
                            blurEnabled: true
                            blur: 1.0
                            blurMax: 40
                        }
                    }

                    // Built like the lock screen's clock: badge glass, and the shield and
                    // dots cut out of the same gradient with a tight glow, all under a
                    // wide soft bloom.
                    Item {
                        id: pillBody
                        anchors.fill: parent
                        readonly property real margin: 14

                        layer.enabled: true
                        layer.effect: MultiEffect {
                            shadowEnabled: true
                            shadowColor: root.tint
                            shadowBlur: 1.0
                            shadowOpacity: 0.75 + 0.25 * root.fail
                            shadowScale: 1.04
                            shadowHorizontalOffset: 0
                            shadowVerticalOffset: 0
                            blurMax: 48
                        }

                        // Glass like the date badge: a faint wash, brighter at the top,
                        // with a lit rim. Darker underneath than on the lock screen, since
                        // it sits over whatever is open; Hyprland blurs what is behind it.
                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            color: Qt.rgba(0, 0, 0, 0.3)
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            gradient: Gradient {
                                GradientStop { position: 0; color: Qt.rgba(root.tint.r, root.tint.g, root.tint.b, 0.26) }
                                GradientStop { position: 1; color: Qt.rgba(root.tint.r, root.tint.g, root.tint.b, 0.08) }
                            }
                            border.width: 1.5
                            border.color: Qt.rgba(root.tintLight.r, root.tintLight.g, root.tintLight.b, 0.45 + 0.4 * root.fail)
                        }

                        // The shield and dots only as a shape: it masks the gradient below.
                        Item {
                            id: pillInk
                            x: -pillBody.margin
                            y: -pillBody.margin
                            width: pillBody.width + 2 * pillBody.margin
                            height: pillBody.height + 2 * pillBody.margin
                            visible: false
                            layer.enabled: true

                            Item {
                                x: pillBody.margin
                                y: pillBody.margin
                                width: pillBody.width
                                height: pillBody.height

                                // Shield: slides up and out when typing starts, opens on success
                                Text {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: -18 * typing.value
                                    opacity: 1 - Math.max(0, Math.min(1, typing.value * 1.6))
                                    text: String.fromCodePoint(root.succeeded ? 0xF1990 : 0xF099D)   // nf-md-shield_lock(_open)
                                    color: "white"
                                    font.family: root.fontFamily
                                    font.pixelSize: 26
                                }

                                // Password dots: each glides to its slot, new ones slide in from the right
                                // and grow, deleted ones shrink away; they ripple while polkit checks.
                                Item {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: 18 * (1 - Math.min(1, typing.value))
                                    opacity: Math.max(0, Math.min(1, typing.value))

                                    Repeater {
                                        model: dotModel

                                        Item {
                                            id: dot
                                            required property int index
                                            readonly property bool live: index < root.dotCount
                                            readonly property real ripple: Math.sin(root.wave - index * 0.7)
                                            x: slide.value - 8
                                            y: -8
                                            width: 16
                                            height: 16

                                            Spring { id: slide; target: (dot.index - (root.dotCount - 1) / 2) * 16; omega: 24; zeta: 0.85 }
                                            Spring { id: grow; target: dot.live ? 1 : 0; omega: dot.live ? 24 : 30; zeta: dot.live ? 0.62 : 1 }
                                            Component.onCompleted: slide.value = slide.target + 12

                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: 9
                                                height: 9
                                                radius: 4.5
                                                color: "white"
                                                scale: Math.max(0, grow.value) * (1 + 0.45 * dot.ripple * checkMix.value)
                                                opacity: Math.min(1, Math.max(0, grow.value) * 1.5) * (1 - (0.3 - 0.3 * dot.ripple) * checkMix.value)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // The clock's gradient: light at the top, the accent through the middle, deeper at the foot
                        Rectangle {
                            id: pillShade
                            anchors.fill: pillInk
                            visible: false
                            layer.enabled: true
                            gradient: Gradient {
                                GradientStop { position: (pillBody.margin + 16) / pillShade.height; color: root.tintLight }
                                GradientStop { position: (pillBody.margin + 32) / pillShade.height; color: root.tint }
                                GradientStop { position: (pillBody.margin + 48) / pillShade.height; color: root.tintDeep }
                            }
                        }

                        // The gradient cut to the shield and dots, with a tight bright glow of its own
                        Item {
                            anchors.fill: pillInk
                            layer.enabled: true
                            layer.effect: MultiEffect {
                                shadowEnabled: true
                                shadowColor: root.tintLight
                                shadowBlur: 0.35
                                shadowOpacity: 0.7
                                shadowHorizontalOffset: 0
                                shadowVerticalOffset: 0
                                blurMax: 16
                            }

                            MultiEffect {
                                anchors.fill: parent
                                source: pillShade
                                maskEnabled: true
                                maskSource: pillInk
                                maskThresholdMin: 0.5
                                maskSpreadAtMin: 1.0
                            }
                        }
                    }
                }
            }
        }
    }
}
