import QtQuick
import QtQuick.Effects

// The small equalizer in the media island and the lock screen's player: five
// bars from the desktop audio with a soft halo that swells a little with the
// sound; when playback stops the bars fall under gravity. Like the bar's
// VolumeWave, after a moment of silence (or while muted) the bars close ranks
// into a single line, and sound brings them back at once.
Item {
    id: wave

    property var levels: []          // 0..1 per cava bar (10); pairs are merged
    property bool muted: false
    property bool playing: true      // while playing the bars follow cava exactly
    property color color: "white"    // the bars
    property color glow: "white"     // the halo

    readonly property int bars: 5
    readonly property real loudness: {
        var sum = 0
        for (var i = 0; i < levels.length; i++) sum += levels[i]
        return muted || !levels.length ? 0 : sum / levels.length
    }
    function level(i) {
        return muted ? 0 : Math.min(1, Math.max(levels[i * 2] ?? 0, levels[i * 2 + 1] ?? 0))
    }

    // What the bars show. While playing they follow cava exactly; once playback
    // stops they fall under gravity instead, so they drop smoothly rather than
    // cutting to nothing (the levels vanish within a frame or two then).
    property var shown: [0, 0, 0, 0, 0]
    property var fall: [0, 0, 0, 0, 0]       // each bar's falling speed
    readonly property real gravity: 7        // bar heights per second²
    readonly property real peak: Math.max(...shown)
    FrameAnimation {
        running: wave.visible && (wave.loudness > 0 || wave.peak > 0)
        onTriggered: {
            const dt = Math.min(frameTime, 0.05)
            const next = []
            const speeds = []
            for (var i = 0; i < wave.bars; i++) {
                const target = wave.level(i)
                var h = wave.shown[i]
                var v = wave.fall[i]
                if (wave.playing) {
                    h = target
                    v = 0
                } else if (target >= h) {
                    h += (target - h) * Math.min(1, dt * 40)
                    v = 0
                } else {
                    v += wave.gravity * dt
                    h = Math.max(target, h - v * dt)
                }
                if (h < 0.002 && target === 0) h = 0
                next.push(h)
                speeds.push(v)
            }
            wave.fall = speeds
            wave.shown = next
        }
    }
    // Hidden, nothing animates: start from the current sound next time.
    onVisibleChanged: if (!visible) {
        shown = [0, 0, 0, 0, 0]
        fall = [0, 0, 0, 0, 0]
    }

    // Silent for a moment (and the bars have landed): the dots merge into one
    // line. The hold rides out gaps between tracks.
    property bool idle: true
    readonly property bool hearing: loudness > 0 || peak > 0
    onHearingChanged: {
        if (hearing) { idleHold.stop(); idle = false }
        else idleHold.restart()
    }
    Component.onCompleted: if (hearing) idle = false
    Timer {
        id: idleHold
        interval: 700
        onTriggered: wave.idle = true
    }
    property real flat: idle ? 1 : 0
    Behavior on flat { NumberAnimation { duration: 260; easing.type: Easing.InOutCubic } }

    implicitWidth: bars * 2.5 + (bars - 1) * 2
    implicitHeight: 14

    Rectangle {
        anchors.centerIn: parent
        width: wave.implicitWidth + 22
        height: 26
        radius: 13
        color: wave.glow
        opacity: 0.16 + 0.3 * Math.min(1, wave.loudness * 1.6)
        layer.enabled: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: 1.0
            blurMax: 24
        }
    }

    Row {
        id: strip
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2 * (1 - wave.flat)

        Repeater {
            model: wave.bars
            Rectangle {
                required property int index
                anchors.verticalCenter: parent.verticalCenter
                width: 2.5 + 2 * wave.flat * (wave.bars - 1) / wave.bars   // closes the gaps, same total width
                height: 3 + 11 * (wave.shown[index] ?? 0)
                radius: 1.25 * (1 - wave.flat)
                visible: wave.flat < 1
                color: wave.color
            }
        }
    }

    // The merged line, with rounded caps, once the dots have closed up
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: wave.implicitWidth
        height: 3
        radius: 1.5
        color: wave.color
        visible: wave.flat >= 1
    }
}
