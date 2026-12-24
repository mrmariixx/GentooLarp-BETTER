import QtQuick
import QtQuick.Effects

// What one monitor shows while locked: a dimmed view of the desktop, a clock
// with the date under it, the password pill, and under it the notifications that
// arrived since locking, headed by the media controller. All state lives in
// `context`, so every monitor mirrors the same typing.
Item {
    id: surface

    // See LockContext.qml (lock-test.qml fakes the same interface).
    required property var context

    property string fontFamily: "JetBrainsMono Nerd Font"
    property string clockFamily: "Noto Sans ExtraCondensed"
    readonly property color base: Theme.colors.barAccent ?? "#ffffff"
    readonly property color accent: Qt.hsla(base.hslHue, base.hslSaturation, Math.max(base.hslLightness, 0.62), 1)
    readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"
    readonly property color failColor: Theme.colors.critRed ?? "#ff4f64"
    readonly property color tint: mix(accent, failColor, fail)
    readonly property color accentLight: mix(accent, Qt.rgba(1, 1, 1, 1), 0.36)
    readonly property color accentDeep: Qt.hsla(accent.hslHue, accent.hslSaturation, accent.hslLightness * 0.78, 1)
    // The clock's shades, turning red with the pill after a wrong password
    readonly property color tintLight: mix(accentLight, mix(failColor, Qt.rgba(1, 1, 1, 1), 0.36), fail)
    readonly property color tintDeep: mix(accentDeep, Qt.hsla(failColor.hslHue, failColor.hslSaturation, failColor.hslLightness * 0.78, 1), fail)

    readonly property real clockSize: Math.round(Math.min(184, Math.max(130, height * 0.13)))
    // The clock sits a fixed gap above the pill, which is a little below
    // mid-screen so the whole stack (clock to notifications) reads as centred.
    readonly property real pillCentre: Math.round(height * 0.57)
    readonly property real clockGap: Math.round(clockSize * 0.4)
    readonly property real clockY: Math.max(80, pillCentre - 32 - clockGap - clock.height)   // top of the digits
    // Under the pill (and the lockout notice when it shows): the notifications,
    // headed by a strip with the count, the media player and the trash.
    readonly property real notesTop: pill.restY + 66 + 46 * lockoutShown.value
    readonly property int dotCount: context.text.length
    readonly property bool typingNow: dotCount > 0 || context.checking

    property bool shown: false
    property date now: new Date()
    property real shake: 1      // 0 → 1 while the pill shakes
    property real fail: 0       // red tint after a wrong password
    property real wave: 0

    // The clock and the pill pop in spinning as the lock appears and spin away as it unlocks.
    property real outro: 0
    property real pop: 0        // the entrance, 0 → 1

    readonly property real entered: Math.max(0, Math.min(1, enter.value))

    function mix(a, b, t) {
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
    }
    function glyph(code) { return String.fromCodePoint(code) }
    function clamp(t) { return Math.max(0, Math.min(1, t)) }
    // Pop curves, shared by the entrance and the exit. The spin is tied to the
    // pop: it lands exactly as the overshoot peaks, and leaving it starts as the
    // swell peaks.
    function popIn(t) { return 1 + 2.70158 * Math.pow(t - 1, 3) + 1.70158 * Math.pow(t - 1, 2) }   // peaks at t ≈ 0.58
    function spinIn(t) { return -360 * Math.pow(1 - clamp(t / 0.58), 3) }
    function popOut(t) { return (1 - t) * (1 - t) * (1 + 3 * t) }   // a pop-in played backwards, swell peaks at t ≈ 0.11
    function spinOut(t) { const q = clamp((t - 0.11) / 0.89); return 360 * q * q }

    focus: true
    Component.onCompleted: {
        shown = true
        pillWidth.snap()
        popAnimation.start()
        forceActiveFocus()
    }

    Keys.onPressed: event => {
        event.accepted = true
        if (context.leaving || context.checking) return
        const ctrl = event.modifiers & Qt.ControlModifier
        if (event.key === Qt.Key_Escape || (ctrl && event.key === Qt.Key_U)) {
            context.text = ""
        } else if (event.key === Qt.Key_Backspace) {
            context.text = ctrl ? "" : context.text.slice(0, -1)
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            context.submit()
        } else if (!ctrl && event.text.length > 0 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127) {
            context.text += event.text
        }
    }

    // Dots are kept in a model so adding one does not rebuild (and re-pop) the rest.
    // Deleted ones stay a moment so they can shrink away before they are dropped.
    ListModel { id: dots }
    onDotCountChanged: {
        while (dots.count < dotCount) dots.append({})
        if (dots.count > dotCount) trimDots.restart()
    }
    Timer {
        id: trimDots
        interval: 320
        onTriggered: if (dots.count > surface.dotCount) dots.remove(surface.dotCount, dots.count - surface.dotCount)
    }

    Connections {
        target: surface.context
        function onFailed() { failAnimation.restart() }
        function onLeavingChanged() {
            if (surface.context.leaving) {
                outroAnimation.restart()
            } else {
                // lock-test comes back after an unlock; play the entrance again.
                outroAnimation.stop()
                surface.outro = 0
                popAnimation.restart()
            }
        }
    }

    NumberAnimation { id: popAnimation; target: surface; property: "pop"; from: 0; to: 1; duration: 420 }
    NumberAnimation { id: outroAnimation; target: surface; property: "outro"; from: 0; to: 1; duration: 440 }

    ParallelAnimation {
        id: failAnimation
        NumberAnimation { target: surface; property: "shake"; from: 0; to: 1; duration: 460 }
        SequentialAnimation {
            PropertyAction { target: surface; property: "fail"; value: 1 }
            PauseAnimation { duration: 750 }
            NumberAnimation { target: surface; property: "fail"; to: 0; duration: 320; easing.type: Easing.OutCubic }
        }
    }

    NumberAnimation on wave {
        running: surface.context.checking
        from: 0; to: 2 * Math.PI
        duration: 900
        loops: Animation.Infinite
    }

    Timer {
        interval: 200
        running: true
        repeat: true
        onTriggered: {
            const t = new Date()
            if (t.getSeconds() !== surface.now.getSeconds()) surface.now = t
        }
    }

    // Drop in with a small overshoot; leave quicker and without one.
    Spring {
        id: enter
        target: surface.context.leaving ? 0 : 1
        omega: surface.context.leaving ? 17 : 16
        zeta: surface.context.leaving ? 1 : 0.7
    }
    Spring { id: typing; target: surface.typingNow ? 1 : 0; omega: 22; zeta: 0.75 }
    Spring { id: checkMix; target: surface.context.checking ? 1 : 0; omega: 14; zeta: 1 }
    Spring {
        id: pillWidth
        target: !surface.typingNow ? 64
              : Math.min(surface.width - 80, Math.max(220 + 6 * Math.min(surface.dotCount, 16), 16 * surface.dotCount + 72))
        omega: 26
        zeta: 0.6
    }

    // Dim over the desktop, which Hyprland blurs underneath the lock surface
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: surface.shown && !surface.context.leaving ? 0.36 : 0
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    }

    // One character of the clock; a new value rolls in from below as the old one leaves.
    component Roll: Item {
        id: roll
        property string value
        property real size: 100
        property int weight: Font.Normal
        property color color: "white"
        property string current: value
        property string old: ""

        implicitWidth: face.implicitWidth
        implicitHeight: face.implicitHeight
        onValueChanged: {
            old = current
            current = value
            turn.value = 0
            turn.velocity = 0
        }

        Spring { id: turn; target: 1; value: 1; omega: 11; zeta: 0.62 }

        Text {
            id: face
            color: roll.color
            font.family: surface.clockFamily
            font.pixelSize: roll.size
            font.weight: roll.weight
            font.features: { "tnum": 1 }
            // Distance-field text goes faceted this big; draw the real curves.
            renderType: Text.CurveRendering
            text: roll.current
            y: (1 - turn.value) * roll.size * 0.3
            opacity: Math.max(0, Math.min(1, turn.value))
        }
        Text {
            color: roll.color
            font: face.font
            renderType: face.renderType
            text: roll.old
            y: -turn.value * roll.size * 0.3
            opacity: 1 - Math.max(0, Math.min(1, turn.value * 1.6))
        }
    }

    // Where the digits' ink sits inside a Roll, so the minutes and the date
    // badge can line up with the edges of the hours.
    TextMetrics {
        id: hourInk
        font.family: surface.clockFamily
        font.pixelSize: clock.hourSize
        font.weight: Font.Bold
        text: "0"
    }
    TextMetrics {
        id: minuteInk
        font.family: surface.clockFamily
        font.pixelSize: clock.minuteSize
        font.weight: Font.Bold
        text: "0"
    }
    // The first hour digit's blank left edge, so the clock centres on its ink
    TextMetrics { id: leadInk; font: hourInk.font; text: clock.hh[0] }
    FontMetrics { id: hourFont; font: hourInk.font }
    FontMetrics { id: minuteFont; font: minuteInk.font }

    // ---- Clock: fat hours, the minutes stacked small beside them, and under
    // the minutes a badge with the weekday and date, filling out the hours'
    // height. 24h, no seconds and nothing moving at rest but a changing digit.
    // It pops in and spins away together with the pill, on the same curves.
    Item {
        id: clock
        readonly property real hourSize: Math.round(surface.clockSize * 2.1)
        readonly property real minuteSize: Math.round(hourSize * 0.5)
        readonly property real gap: Math.round(hourSize * 0.04)
        // Ink boxes: digits sit on the baseline and are all the same height.
        readonly property real hourTop: hourFont.ascent + hourInk.tightBoundingRect.y
        readonly property real hourHeight: hourInk.tightBoundingRect.height
        readonly property real minuteTop: minuteFont.ascent + minuteInk.tightBoundingRect.y
        readonly property real minuteHeight: minuteInk.tightBoundingRect.height
        readonly property string hh: ShellConfig.clock24h ? Qt.formatDateTime(surface.now, "HH") : String(surface.now.getHours() % 12 || 12)
        readonly property string mm: Qt.formatDateTime(surface.now, "mm")

        width: hours.width + gap + minutes.width
        height: hourHeight
        // Centred on what is drawn: the badge fills out the right edge.
        x: Math.round((parent.width - width - leadInk.tightBoundingRect.x) / 2)
        y: surface.clockY
        scale: surface.context.leaving ? surface.popOut(surface.outro) : surface.popIn(surface.pop)
        rotation: surface.context.leaving ? surface.spinOut(surface.outro) : surface.spinIn(surface.pop)
        opacity: surface.context.leaving ? 1 - surface.clamp((surface.outro - 0.6) / 0.4) : surface.clamp(surface.pop * 4)

        // Room around the digits so a rolling digit is not cut off by the layers
        readonly property real margin: Math.round(hourSize * 0.35)

        // A wide, soft bloom behind everything
        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: surface.accent
            shadowBlur: 1.0
            shadowOpacity: 0.75
            shadowScale: 1.04
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 0
            blurMax: 64
        }

        // The digits only as a shape: it masks the gradient below.
        Item {
            id: ink
            x: -clock.margin
            y: -clock.margin
            width: clock.width + 2 * clock.margin
            height: clock.height + 2 * clock.margin
            visible: false
            layer.enabled: true

            Row {
                id: hours
                x: clock.margin
                y: clock.margin - clock.hourTop
                spacing: -clock.hourSize * 0.02
                Roll { value: clock.hh.length > 1 ? clock.hh[0] : ""; size: clock.hourSize; weight: Font.Bold; color: "white" }
                Roll { value: clock.hh[clock.hh.length - 1]; size: clock.hourSize; weight: Font.Bold; color: "white" }
            }
            Row {
                id: minutes
                x: clock.margin + hours.width + clock.gap
                y: clock.margin - clock.minuteTop
                spacing: -clock.minuteSize * 0.02
                Roll { value: clock.mm[0]; size: clock.minuteSize; weight: Font.Bold; color: "white" }
                Roll { value: clock.mm[1]; size: clock.minuteSize; weight: Font.Bold; color: "white" }
            }
            // The badge's text
            Column {
                x: clock.margin + badge.x + (badge.width - width) / 2
                y: clock.margin + badge.y + (badge.height - height) / 2
                spacing: Math.round(badge.height * 0.02)

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDateTime(surface.now, "ddd").toUpperCase()
                    color: "white"
                    font.family: surface.clockFamily
                    font.weight: Font.Bold
                    font.pixelSize: Math.round(badge.height * 0.34)
                    font.letterSpacing: badge.height * 0.34 * 0.08
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDateTime(surface.now, "d MMM").toUpperCase()
                    color: "white"
                    font.family: surface.clockFamily
                    font.weight: Font.DemiBold
                    font.pixelSize: Math.round(badge.height * 0.22)
                    font.letterSpacing: badge.height * 0.22 * 0.1
                }
            }
        }

        // Light at the top of the digits, the accent through the middle, a
        // deeper shade at the foot.
        Rectangle {
            id: shade
            anchors.fill: ink
            visible: false
            layer.enabled: true
            gradient: Gradient {
                GradientStop { position: clock.margin / shade.height; color: surface.accentLight }
                GradientStop { position: (clock.margin + clock.hourHeight * 0.55) / shade.height; color: surface.accent }
                GradientStop { position: (clock.margin + clock.hourHeight) / shade.height; color: surface.accentDeep }
            }
        }

        // Where a phone would put AM/PM: the weekday over the date. Only its
        // glass is drawn here; the text is in `ink`, so it takes the gradient.
        Rectangle {
            id: badge
            x: minutes.x - clock.margin
            y: clock.minuteHeight + clock.gap
            width: minutes.width
            height: clock.hourHeight - y
            radius: Math.round(height * 0.18)
            // Glassy: a faint accent wash, brighter at the top, with a lit rim
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(surface.accent.r, surface.accent.g, surface.accent.b, 0.26) }
                GradientStop { position: 1; color: Qt.rgba(surface.accent.r, surface.accent.g, surface.accent.b, 0.08) }
            }
            border.width: 1.5
            border.color: Qt.rgba(surface.accentLight.r, surface.accentLight.g, surface.accentLight.b, 0.45)
        }

        // The gradient cut to the digits and the date, with a tight bright glow of its own
        Item {
            anchors.fill: ink
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: surface.accentLight
                shadowBlur: 0.35
                shadowOpacity: 0.55
                shadowHorizontalOffset: 0
                shadowVerticalOffset: 0
                blurMax: 24
            }

            MultiEffect {
                anchors.fill: parent
                source: shade
                maskEnabled: true
                maskSource: ink
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }
        }
    }

    // ---- Password pill: a small lock that widens into the dots
    Item {
        id: pill
        width: pillWidth.value
        height: 64
        // Just below mid-screen, well clear of the clock
        readonly property real restY: Math.max(clock.y + clock.height + surface.clockGap + height / 2, surface.pillCentre)
        x: (parent.width - width) / 2 + Math.sin(surface.shake * Math.PI * 6) * 14 * (1 - surface.shake)
        // Pops in spinning; on unlock it spins up and shrinks away. Both in place.
        y: restY - height / 2
        scale: surface.context.leaving ? surface.popOut(surface.outro) : surface.popIn(surface.pop)
        rotation: surface.context.leaving ? surface.spinOut(surface.outro) : surface.spinIn(surface.pop)
        opacity: surface.context.leaving ? 1 - surface.clamp((surface.outro - 0.6) / 0.4) : surface.clamp(surface.pop * 4)

        // A faint wash of colour under the pill, flaring on a wrong password
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: surface.tint
            opacity: 0.18 + 0.3 * surface.fail
            layer.enabled: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1.0
                blurMax: 40
            }
        }

        // Built like the clock: badge glass, and the lock and dots cut out of
        // the same gradient with a tight glow, all under a wide soft bloom.
        Item {
            id: pillBody
            anchors.fill: parent
            readonly property real margin: 14

            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: surface.tint
                shadowBlur: 1.0
                shadowOpacity: 0.75 + 0.25 * surface.fail
                shadowScale: 1.04
                shadowHorizontalOffset: 0
                shadowVerticalOffset: 0
                blurMax: 48
            }

            // Glass like the date badge: a faint wash, brighter at the top, with a lit rim
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: Qt.rgba(0, 0, 0, 0.18)
            }
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.rgba(surface.tint.r, surface.tint.g, surface.tint.b, 0.26) }
                    GradientStop { position: 1; color: Qt.rgba(surface.tint.r, surface.tint.g, surface.tint.b, 0.08) }
                }
                border.width: 1.5
                border.color: Qt.rgba(surface.tintLight.r, surface.tintLight.g, surface.tintLight.b, 0.45 + 0.4 * surface.fail)
            }

            // The lock and dots only as a shape: it masks the gradient below.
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

                    // Lock: slides up and out when typing starts, opens on the way out
                    Text {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -18 * typing.value
                        opacity: 1 - Math.max(0, Math.min(1, typing.value * 1.6))
                        text: surface.glyph(surface.context.leaving ? 0xF033F : 0xF033E)
                        color: "white"
                        font.family: surface.fontFamily
                        font.pixelSize: 26
                    }

                    // Password dots: each glides to its slot, new ones slide in from the right
                    // and grow, deleted ones shrink away; they ripple while PAM checks.
                    Item {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: 18 * (1 - Math.min(1, typing.value))
                        opacity: Math.max(0, Math.min(1, typing.value))

                        Repeater {
                            model: dots

                            Item {
                                id: dot
                                required property int index
                                readonly property bool live: index < surface.dotCount
                                readonly property real ripple: Math.sin(surface.wave - index * 0.7)
                                x: slide.value - 8
                                y: -8
                                width: 16
                                height: 16

                                Spring { id: slide; target: (dot.index - (surface.dotCount - 1) / 2) * 16; omega: 24; zeta: 0.85 }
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
                    GradientStop { position: (pillBody.margin + 16) / pillShade.height; color: surface.tintLight }
                    GradientStop { position: (pillBody.margin + 32) / pillShade.height; color: surface.tint }
                    GradientStop { position: (pillBody.margin + 48) / pillShade.height; color: surface.tintDeep }
                }
            }

            // The gradient cut to the lock and dots, with a tight bright glow of its own
            Item {
                anchors.fill: pillInk
                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: surface.tintLight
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

    // Too many wrong passwords: say so, and when the next try will count
    Spring { id: lockoutShown; target: surface.context.lockoutLeft > 0 ? 1 : 0; omega: 16; zeta: 0.7 }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: pill.restY + 50 - 10 * (1 - lockoutShown.value)
        width: notice.implicitWidth + 36
        height: 34
        radius: 17
        visible: lockoutShown.value > 0.01
        opacity: Math.max(0, Math.min(1, lockoutShown.value)) * surface.entered
        scale: 0.9 + 0.1 * lockoutShown.value
        color: Qt.rgba(0, 0, 0, 0.3)
        border.width: 1
        border.color: Qt.alpha(surface.failColor, 0.7)

        Text {
            id: notice
            anchors.centerIn: parent
            text: "try again in "
                  + Math.floor(surface.context.lockoutLeft / 60) + ":"
                  + String(surface.context.lockoutLeft % 60).padStart(2, "0")
            color: surface.textColor
            font.family: surface.fontFamily
            font.pixelSize: 12
        }
    }

    // ---- Notifications from the bar's history, with the media pill in their header
    LockNotifications {
        x: 0
        y: surface.notesTop + 30 * (1 - surface.entered)
        width: parent.width
        height: parent.height - 40 - surface.notesTop
        context: surface.context
        textColor: surface.textColor
        accent: surface.accent
        failColor: surface.failColor
        fontFamily: surface.fontFamily
        now: surface.now
        reveal: surface.entered
    }
}
