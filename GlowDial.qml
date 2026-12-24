import QtQuick

// What the big volume and brightness readouts share: a living shader picture in
// a ring that fills to the level, the number under it, and scrolling anywhere.
Item {
    id: dial

    property int value: 0            // percent
    property bool off: false
    property string label: ""        // shown instead of the number
    property url shader
    property color tint: "#ffffff"
    property real loudness: 0
    property var levels: []          // 0..1 per bar, from cava
    property string fontFamily: ""
    readonly property real level: spring.value

    signal scrolled(int steps)
    signal clicked()

    readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"

    implicitWidth: 300
    implicitHeight: 276

    Spring {
        id: spring
        target: Math.max(0, Math.min(1, dial.value / 100))
        omega: 13
        zeta: 1         // glides, no bounce
    }

    // Every change makes the light flare up softly and settle again
    property real flare: 0
    property real kick: 0
    function push() { if (visible) flare = 1 }
    onValueChanged: push()
    onOffChanged: push()

    property real quiet: off ? 1 : 0
    Behavior on quiet { NumberAnimation { duration: 320; easing.type: Easing.InOutQuad } }

    // The sound, evened out so the outline flows instead of twitching: quick up, slow down
    property var evened: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property real loud: 0
    FrameAnimation {
        id: clock
        property real seconds: 0
        running: dial.visible
        onTriggered: {
            const dt = Math.min(frameTime, 0.05)
            seconds = (seconds + dt) % 3600
            const up = 1 - Math.exp(-dt * 14), down = 1 - Math.exp(-dt * 5)
            dial.flare *= Math.exp(-dt * 5)
            dial.kick += (dial.flare - dial.kick) * (1 - Math.exp(-dt * 12))
            const next = []
            for (var i = 0; i < 10; i++) {
                const to = Math.min(1, dial.levels[i] ?? 0)
                next.push(dial.evened[i] + (to - dial.evened[i]) * (to > dial.evened[i] ? up : down))
            }
            dial.evened = next
            const l = Math.min(1, dial.loudness * 1.5)
            dial.loud += (l - dial.loud) * (l > dial.loud ? up : down)
        }
    }

    ShaderEffect {
        id: picture
        anchors.fill: parent
        fragmentShader: dial.shader
        property real time: clock.seconds
        property real level: spring.value
        property real loud: dial.loud
        property real kick: dial.kick
        property real off: dial.quiet
        property real ring: 80
        property vector2d dims: Qt.vector2d(width, height)
        property vector2d centre: Qt.vector2d(width / 2, 122)
        property color tint: dial.tint
        property vector4d s0: Qt.vector4d(dial.evened[0], dial.evened[1], dial.evened[2], dial.evened[3])
        property vector4d s1: Qt.vector4d(dial.evened[4], dial.evened[5], dial.evened[6], dial.evened[7])
        property vector4d s2: Qt.vector4d(dial.evened[8], dial.evened[9], 0, 0)
        Behavior on tint { ColorAnimation { duration: 300 } }
    }

    Row {
        id: number
        anchors.horizontalCenter: parent.horizontalCenter
        y: 226
        spacing: 2
        scale: 1 + 0.08 * dial.kick
        Text {
            id: digits
            text: dial.label !== "" ? dial.label
                : dial.value > 100 ? dial.value     // boosted
                : Math.round(Math.max(0, Math.min(1, spring.value)) * 100)
            color: dial.textColor
            font.pixelSize: 24
            font.weight: Font.DemiBold
            font.features: ({ "tnum": 1 })
        }
        Text {
            visible: dial.label === ""
            anchors.baseline: digits.baseline
            text: "%"
            color: dial.textColor
            opacity: 0.6
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }
    }

    HoverHandler { id: hover }
    readonly property bool hovered: hover.hovered
    MouseArea {
        property real travel: 0
        anchors.fill: parent
        onClicked: dial.clicked()
        onWheel: event => {
            travel += event.angleDelta.y
            const steps = travel > 0 ? Math.floor(travel / 120) : Math.ceil(travel / 120)
            travel -= steps * 120
            if (steps) dial.scrolled(steps)
        }
    }
}
