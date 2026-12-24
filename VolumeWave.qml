import QtQuick

// Speaker with a live wave of the desktop audio; the dots melt into one line when it's quiet.
// While the volume is changed from here, the wave becomes a line filled to the level.
Item {
    id: wave

    property var levels: []          // 0..1 per bar, from cava
    property bool muted: false
    property int volume: 0           // percent
    property string fontFamily: ""
    property bool adjusting: false   // the volume is being changed on the bar: show the level

    readonly property bool hovered: hover.hovered
    readonly property string hint: muted ? Lang.t("Muted") : volume + "%"

    signal scrolled(int steps)
    signal clicked()        // the speaker: the audio panel
    signal muteClicked()    // the speaker with another button: mute
    signal opened()         // the wave: open the media island

    // under the pointer it swells, like the logo
    scale: hovered ? 1.1 : 1
    Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 } }

    readonly property int bars: 10
    // The theme's colour, lifted so it glows; red while muted, like the mic.
    readonly property color base: Theme.colors.barAccent ?? "#ffffff"
    readonly property color tint: muted ? (Theme.colors.critRed ?? "#d60404")
                                        : Qt.hsla(base.hslHue, Math.min(1, base.hslSaturation * 1.25), Math.max(base.hslLightness, 0.62), 1)
    readonly property real loudness: {
        var sum = 0
        for (var i = 0; i < levels.length; i++) sum += levels[i]
        return levels.length ? sum / levels.length : 0
    }

    // Silent (or muted) for a moment: the dots close ranks into a single line.
    // Sound brings them back at once; the hold rides out gaps between tracks.
    property bool idle: true
    readonly property bool hearing: !muted && loudness > 0
    onHearingChanged: {
        if (hearing) { idleHold.stop(); idle = false }
        else idleHold.restart()
    }
    Timer {
        id: idleHold
        interval: 700
        onTriggered: wave.idle = true
    }
    property real flat: idle ? 1 : 0
    Behavior on flat { NumberAnimation { duration: 260; easing.type: Easing.InOutCubic } }

    property real gauge: adjusting ? 1 : 0       // 0 = wave, 1 = level line
    Behavior on gauge { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
    Spring {
        id: level
        target: Math.max(0, Math.min(1, wave.volume / 100))
        omega: 26
        zeta: 0.85
        Component.onCompleted: snap()
    }

    implicitWidth: 22 + bars * 5 - 2
    implicitHeight: 20

    // Glow that swells with the sound
    Glow {
        anchors.centerIn: line
        width: line.width + 14
        height: 22
        radius: 11
        color: wave.tint
        opacity: wave.muted ? 0.5 : 0.22 + 0.55 * Math.min(1, wave.loudness * 1.6)
        Behavior on color { ColorAnimation { duration: 200 } }
        soft: 22
    }

    VolumeIcon {
        anchors.verticalCenter: parent.verticalCenter
        x: -3
        width: 18
        height: 18
        volume: wave.volume
        muted: wave.muted
        color: wave.tint
        Behavior on color { ColorAnimation { duration: 200 } }
    }

    // Click pop on the wave, same timing as the logo and the workspace dots;
    // it pops again when the bar comes back.
    property real bump: 1
    property bool popOnReturn: false
    SequentialAnimation {
        id: pop
        NumberAnimation { target: wave; property: "bump"; to: 1.35; duration: 90; easing.type: Easing.OutQuad }
        NumberAnimation { target: wave; property: "bump"; to: 1; duration: 340; easing.type: Easing.OutBack; easing.overshoot: 3 }
    }
    onVisibleChanged: if (visible && popOnReturn) {
        popOnReturn = false
        pop.restart()
    }

    Row {
        id: strip
        x: 22
        transform: Scale { origin.x: strip.width / 2; origin.y: strip.height / 2; xScale: wave.bump; yScale: wave.bump }
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        spacing: 2 * (1 - wave.flat)
        opacity: 1 - wave.gauge

        Repeater {
            model: wave.bars
            Rectangle {
                required property int index
                anchors.verticalCenter: parent.verticalCenter
                width: 3 + 2 * wave.flat * (wave.bars - 1) / wave.bars   // closes the gaps, same total width
                height: 3 + 15 * (wave.muted ? 0 : Math.min(1, wave.levels[index] ?? 0))
                radius: 1.5 * (1 - wave.flat)
                visible: wave.flat < 1
                color: wave.tint
                Behavior on color { ColorAnimation { duration: 200 } }
            }
        }
    }

    // The merged line, with rounded caps, once the dots have closed up
    Rectangle {
        id: line
        x: strip.x
        anchors.verticalCenter: parent.verticalCenter
        width: wave.bars * 5 - 2      // the strip's width; it collapses once the dots hide
        height: 3
        radius: 1.5
        color: wave.tint
        visible: wave.flat >= 1
        opacity: 1 - wave.gauge
        transform: Scale { origin.x: line.width / 2; origin.y: line.height / 2; xScale: wave.bump; yScale: wave.bump }
    }

    // The level, over the same stretch as the wave
    Rectangle {
        id: track
        x: strip.x
        anchors.verticalCenter: parent.verticalCenter
        width: wave.bars * 5 - 2
        height: 5
        radius: 2.5
        color: Qt.alpha(wave.tint, 0.28)
        opacity: wave.gauge
        visible: opacity > 0.01

        Rectangle {
            width: Math.max(0, Math.min(1, level.value)) * track.width
            height: parent.height
            radius: Math.min(width, height) / 2
            color: wave.tint
            Behavior on color { ColorAnimation { duration: 200 } }
        }
    }

    HoverHandler { id: hover }
    MouseArea {
        property real travel: 0
        anchors.fill: parent
        anchors.margins: -6
        cursorShape: Qt.PointingHandCursor
        // Left of the wave is the speaker (the area reaches 6px past the item)
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: mouse => {
            if (mouse.button !== Qt.LeftButton) {
                wave.muteClicked()
            } else if (mouse.x - 6 < strip.x - 2) {
                wave.clicked()
            } else {
                wave.popOnReturn = true
                pop.restart()
                wave.opened()
            }
        }
        onWheel: event => {
            travel += event.angleDelta.y
            const steps = travel > 0 ? Math.floor(travel / 120) : Math.ceil(travel / 120)
            travel -= steps * 120
            if (steps) wave.scrolled(steps)
        }
    }
}
