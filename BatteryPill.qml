import QtQuick

// Battery on the bar: the same pill as the other readings, in the same colours, filled as far as
// the battery is. The front only moves while there is something to see, so that it doesn't use up
// what it measures.
StatPill {
    id: pill

    property int level: 100              // percent
    property bool charging: false
    property bool lively: false          // keep moving, whatever happens

    readonly property real fill: Math.max(0, Math.min(1, shownLevel.value / 100))
    // from the colour of the other pills over yellow to red
    function shaded(good, warn, crit) {
        const mix = (p, q, t) => Qt.rgba(p.r + (q.r - p.r) * t, p.g + (q.g - p.g) * t, p.b + (q.b - p.b) * t, 1), part = (from, to) => Math.max(0, Math.min(1, (fill - from) / (to - from)))
        return fill > 0.25 ? mix(warn, good, part(0.35, 0.5)) : mix(crit, warn, part(0.12, 0.22))
    }
    color: shaded(Qt.color(Theme.colors.pillTeal), Qt.color(Theme.colors.warnYellow), Qt.color(Theme.colors.critRed))
    glow: shaded(Qt.color(Theme.colors.goodGreen), Qt.color(Theme.colors.warnYellow), Qt.color(Theme.colors.critRed))
    glowOpacity: (Theme.colors.barGlowOpacity ?? 0.6) * (low ? pulse : 1)
    text: (charging ? "\uF0E7 " : "") + Math.round(shownLevel.value) + "%"

    Spring { id: shownLevel; omega: 7; zeta: 0.9; target: pill.level; Component.onCompleted: snap() }

    property bool stirred: false
    property bool known: false           // the first reading is just there, it didn't change
    onLevelChanged: { if (!known) { shownLevel.snap(); known = level > 0 } stirred = true; settle.restart() }
    onChargingChanged: { stirred = true; settle.restart() }
    Timer { id: settle; interval: 2500; onTriggered: pill.stirred = false }
    // Charging takes hours, so the bubbles rise in a few small steps a second instead of with every
    // frame of the screen; and a full battery on its charger has nothing to show.
    readonly property bool moving: lively || stirred || hovered
    readonly property bool gaining: charging && level < 99 && !ShellConfig.lite
    property real pace: visible && (moving || gaining) ? 1 : 0
    Behavior on pace { NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
    property real time: 0
    Timer { interval: 100; repeat: true; running: pill.visible && pill.gaining && !pill.moving; onTriggered: pill.time += 0.1 }
    FrameAnimation { running: pill.visible && pill.pace > 0.01 && (pill.moving || !pill.gaining); onTriggered: pill.time += Math.min(frameTime, 0.05) * pill.pace }

    // almost empty: a slow pulse for attention
    readonly property bool low: level <= 10 && !charging
    property real pulse: 1
    SequentialAnimation on pulse {
        running: pill.low && pill.visible
        loops: 6
        NumberAnimation { to: 0.35; duration: 700; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
    }

    fades: false
    bodyOpacity: fill > 0.995 ? 1 : 0.25
    filling: ShaderEffect {
        property size area: Qt.size(width, height)
        property real level: pill.fill
        property real time: pill.time
        property real stir: 0.45 + 0.55 * pill.pace
        property color juice: pill.shade
        fragmentShader: Qt.resolvedUrl("shaders/juice.frag.qsb")
    }
}
