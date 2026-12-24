import QtQuick
import QtQuick.Effects
import Quickshell.Widgets

// Media island the bar morphs into (Super+I, or a click on the volume wave):
// a wide, short pill with a round cover, the title over the artist, a small
// "playing" line with an equalizer, and round glowing prev / play / next.
// The progress is the lock screen's: the glass fills with the accent from the
// left, brightening toward a soft column of light at the playhead. Drag across
// the island to scrub, scroll for volume.
Item {
    id: island

    required property var media          // a MediaState
    property var levels: []              // 0..1 per bar of desktop audio, from cava
    property int volume: 0
    property bool muted: false
    property real reveal: 1              // 0..1, the parts pop in one after another
    property string fontFamily: ""

    signal scrolled(int steps)
    signal dismissed()

    readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"
    readonly property color base: Theme.colors.barAccent ?? "#ffffff"
    readonly property color accent: Qt.hsla(base.hslHue, base.hslSaturation, Math.max(base.hslLightness, 0.62), 1)
    readonly property color accentLight: Qt.rgba(accent.r + (1 - accent.r) * 0.4, accent.g + (1 - accent.g) * 0.4, accent.b + (1 - accent.b) * 0.4, 1)
    property real radius: 32             // follows the bar's animated corner

    implicitWidth: 600
    implicitHeight: 84

    function reset() {
        scrubbing = false
        forceActiveFocus()
    }
    function appear(delay) {
        return Math.max(0, Math.min(1, (reveal - 0.3 - delay) / 0.45))
    }

    // Where the fill has got to. The position only updates once a second, so
    // while playing it glides linearly from one update to the next; seeks, new
    // tracks and pauses ease over quickly (same as LockMedia).
    property real played: 0
    readonly property real progress: media.progress
    property bool scrubbing: false
    property real scrub: 0
    readonly property real shownPlayed: scrubbing ? scrub : played
    readonly property real playhead: width * shownPlayed
    Component.onCompleted: sync()
    // Shown again: the fill starts where it would have been by now.
    function sync() {
        if (!visible) return
        media.refresh()
        glide.stop()
        played = media.playing && media.length > 0 ? Math.max(0, progress - 1 / media.length) : progress
        if (played === progress) return
        glide.to = progress
        glide.duration = 1000
        glide.easing.type = Easing.Linear
        glide.start()
    }
    onProgressChanged: {
        if (!visible) return
        const ahead = progress - played
        const steady = media.playing && ahead >= 0 && ahead < 0.05
        glide.stop()
        glide.to = progress
        glide.duration = steady ? 1000 : 400
        glide.easing.type = steady ? Easing.Linear : Easing.OutCubic
        glide.start()
    }
    NumberAnimation { id: glide; target: island; property: "played" }

    // The cover turns slowly while playing, like a record, and holds its angle
    // when paused.
    property real spin: 0
    FrameAnimation {
        running: island.visible && island.media.playing
        onTriggered: island.spin = (island.spin + 18 * Math.min(frameTime, 0.05)) % 360
    }

    property real sway: 0       // the note's rocking while music plays
    NumberAnimation on sway {
        running: island.media.playing && island.visible
        from: 0; to: 2 * Math.PI
        duration: 2400
        loops: Animation.Infinite
    }

    // A volume change shows in the status line for a moment.
    property bool showVolume: false
    onVolumeChanged: volumeFlash()
    onMutedChanged: volumeFlash()
    function volumeFlash() {
        if (!visible) return
        showVolume = true
        volumeHold.restart()
    }
    Timer {
        id: volumeHold
        interval: 1400
        onTriggered: island.showVolume = false
    }

    // A new track slides its text in, like the notification toast.
    readonly property string trackKey: media.title + "\n" + media.artist
    onTrackKeyChanged: if (visible) change.restart()
    SequentialAnimation {
        id: change
        ParallelAnimation {
            NumberAnimation { target: info; property: "opacity"; to: 0; duration: 110; easing.type: Easing.InCubic }
            NumberAnimation { target: info; property: "slide"; to: -8; duration: 110; easing.type: Easing.InCubic }
        }
        ScriptAction { script: info.slide = 10 }
        ParallelAnimation {
            NumberAnimation { target: info; property: "opacity"; to: 1; duration: 240; easing.type: Easing.OutCubic }
            NumberAnimation { target: info; property: "slide"; to: 0; duration: 240; easing.type: Easing.OutCubic }
        }
    }
    onVisibleChanged: if (visible) sync()
    else {
        glide.stop()
        change.stop()
        info.opacity = 1
        info.slide = 0
    }

    focus: true
    Keys.onPressed: event => {
        event.accepted = true
        if (event.isAutoRepeat && [Qt.Key_Space, Qt.Key_K, Qt.Key_Return, Qt.Key_Enter].includes(event.key)) return
        switch (event.key) {
        case Qt.Key_Escape: island.dismissed(); break
        case Qt.Key_Space: case Qt.Key_K: case Qt.Key_Return: case Qt.Key_Enter: media.toggle(); break
        case Qt.Key_Left: case Qt.Key_H: media.seekBy(-5); break
        case Qt.Key_Right: case Qt.Key_L: media.seekBy(5); break
        case Qt.Key_Up: island.scrolled(1); break
        case Qt.Key_Down: island.scrolled(-1); break
        case Qt.Key_N: media.next(); break
        case Qt.Key_P: case Qt.Key_B: media.prev(); break
        default: event.accepted = false
        }
    }

    // Progress wash, clipped to the island's glass
    ClippingRectangle {
        anchors.fill: parent
        radius: island.radius
        color: "transparent"
        opacity: island.media.active ? island.appear(0) : 0
        Behavior on opacity { NumberAnimation { duration: 250 } }

        Rectangle {
            width: island.playhead
            height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(island.accent, 0.05) }
                GradientStop { position: 0.6; color: Qt.alpha(island.accent, 0.12) }
                GradientStop { position: 1; color: Qt.alpha(island.accent, 0.28) }
            }
        }
        Rectangle {
            x: island.playhead
            width: 40
            height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(island.accent, 0.28) }
                GradientStop { position: 1; color: Qt.alpha(island.accent, 0) }
            }
        }
        // (padded, so the blur is not cut to the column's own box)
        Item {
            x: island.playhead - width / 2
            y: -40
            width: 200
            height: parent.height + 80
            opacity: island.shownPlayed > 0 ? 1 : 0
            layer.enabled: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1.0
                blurMax: 48
            }

            Rectangle {
                anchors.centerIn: parent
                width: 40
                height: island.height
                radius: width / 2
                color: Qt.alpha(island.accentLight, island.scrubbing ? 0.5 : 0.32)
                Behavior on color { ColorAnimation { duration: 150 } }
            }
        }
    }

    // Scrub and volume, under everything clickable
    MouseArea {
        id: scrubArea
        property real pressX: 0
        property real travel: 0
        anchors.fill: parent
        cursorShape: island.scrubbing ? Qt.SizeHorCursor : Qt.ArrowCursor
        onPressed: mouse => pressX = mouse.x
        onPositionChanged: mouse => {
            if (!pressed || !island.media.canSeek) return
            if (!island.scrubbing && Math.abs(mouse.x - pressX) < 6) return
            island.scrubbing = true
            island.scrub = Math.max(0, Math.min(1, mouse.x / island.width))
        }
        onReleased: {
            if (!island.scrubbing) return
            glide.stop()
            island.played = island.scrub
            island.media.seekTo(island.scrub)
            island.scrubbing = false
        }
        onCanceled: island.scrubbing = false
        onWheel: event => {
            travel += event.angleDelta.y !== 0 ? event.angleDelta.y : -event.angleDelta.x
            const steps = travel > 0 ? Math.floor(travel / 120) : Math.ceil(travel / 120)
            travel -= steps * 120
            if (steps) island.scrolled(steps)
        }
    }

    // Round cover with a soft glow
    Item {
        id: cover
        x: 14
        anchors.verticalCenter: parent.verticalCenter
        width: 56
        height: 56
        opacity: island.appear(0)
        scale: 0.6 + 0.4 * island.appear(0)

        // Soft accent halo, like the buttons' (padded, so the blur is not cut)
        Item {
            anchors.centerIn: parent
            width: 120
            height: 120
            opacity: island.media.playing ? 0.42 : 0.28
            Behavior on opacity { NumberAnimation { duration: 250 } }
            layer.enabled: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1.0
                blurMax: 32
            }
            Rectangle {
                anchors.centerIn: parent
                width: 62
                height: 62
                radius: 31
                color: island.accent
            }
        }

        ClippingRectangle {
            anchors.fill: parent
            radius: width / 2
            color: Qt.alpha(island.accent, 0.25)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.12)

            Text {
                anchors.centerIn: parent
                visible: art.status !== Image.Ready
                text: String.fromCodePoint(0xF075A)
                color: island.textColor
                opacity: island.media.active ? 0.8 : 0.45
                font.family: island.fontFamily
                font.pixelSize: 24
                rotation: island.media.playing ? 10 * Math.sin(island.sway) : 0
            }
            Image {
                id: art
                anchors.fill: parent
                source: island.media.art
                rotation: island.spin
                smooth: true
                sourceSize.width: 160
                sourceSize.height: 160
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
        }
    }

    // Title, artist and the status line
    Item {
        id: info
        property real slide: 0
        anchors.left: cover.right
        anchors.leftMargin: 16
        anchors.right: buttons.left
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: slide
        height: lines.height

        Column {
            id: lines
            width: parent.width
            opacity: island.appear(0.06)
            transform: Translate { x: 10 * (1 - island.appear(0.06)) }
            spacing: 2

            Text {
                width: parent.width
                text: island.media.active ? island.media.title : "Nothing playing"
                textFormat: Text.PlainText
                color: island.textColor
                opacity: island.media.active ? 1 : 0.6
                font.pixelSize: 14
                font.bold: true
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: island.media.active && text !== ""
                text: island.media.artist
                textFormat: Text.PlainText
                color: island.textColor
                opacity: 0.62
                font.pixelSize: 11
                elide: Text.ElideRight
            }
            Item {
                width: parent.width
                height: 18
                visible: island.media.active

                // Playing / paused / volume as a single glyph; the old one spins and
                // shrinks away while the new one pops in with a little overshoot.
                Item {
                    id: indicator
                    readonly property string mode: island.showVolume ? (island.muted ? "muted" : "volume")
                                                   : island.media.playing ? "playing" : "paused"
                    anchors.verticalCenter: parent.verticalCenter
                    width: 14
                    height: 14

                    component Glyph: Text {
                        id: glyph
                        property string when
                        property int code
                        Spring {
                            id: presence
                            target: indicator.mode === glyph.when ? 1 : 0
                            omega: target ? 18 : 24
                            zeta: target ? 0.5 : 1
                            Component.onCompleted: snap()
                        }
                        anchors.centerIn: parent
                        text: String.fromCodePoint(code)
                        color: when === "muted" ? (Theme.colors.critRed ?? "#ff5555") : island.accentLight
                        font.family: island.fontFamily
                        font.pixelSize: 12
                        opacity: Math.max(0, Math.min(1, presence.value))
                        scale: 0.3 + 0.7 * presence.value
                        rotation: -90 * (1 - presence.value)
                        visible: presence.value > 0.01
                    }

                    Glyph { when: "playing"; code: 0xF075A }
                    Glyph { when: "paused"; code: 0xF03E4 }
                    Glyph { when: "volume"; code: 0xF057E }
                    Glyph { when: "muted"; code: 0xF075F }
                }

                // The volume while it is being changed, else the time
                Text {
                    id: readout
                    anchors.left: indicator.right
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    visible: island.showVolume || island.media.length > 0
                    text: island.showVolume
                          ? (island.muted ? "muted" : island.volume + "%")
                          : island.media.clock(island.scrubbing ? island.scrub * island.media.length : island.media.position)
                            + " / " + island.media.clock(island.media.length)
                    color: island.showVolume ? (island.muted ? (Theme.colors.critRed ?? "#ff5555") : island.accentLight) : island.textColor
                    opacity: island.showVolume ? 1 : 0.5
                    font.family: island.fontFamily
                    font.pixelSize: 10
                    font.bold: island.showVolume
                }

                // Small equalizer; merges into a line when it goes quiet
                MiniWave {
                    anchors.left: readout.visible ? readout.right : indicator.right
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    levels: island.levels
                    muted: island.muted
                    playing: island.media.playing && !island.media.stopping
                    color: island.accentLight
                    glow: island.accent
                }
            }
        }
    }

    component RoundButton: Item {
        id: button
        property int code
        property real glyph: 15
        property real glow: 0.28
        property real delay: 0
        signal pressed()

        width: 36
        height: width
        opacity: (island.media.active ? 1 : 0.35) * island.appear(button.delay)
        scale: 0.5 + 0.5 * island.appear(button.delay)

        Spring { id: press; target: area.pressed ? 0.82 : area.containsMouse ? 1.12 : 1; omega: 30; zeta: 0.5; value: 1 }

        // Soft accent halo
        Rectangle {
            anchors.centerIn: parent
            width: parent.width + 10
            height: width
            radius: width / 2
            color: island.accent
            opacity: button.glow * (area.containsMouse ? 1.6 : 1)
            Behavior on opacity { NumberAnimation { duration: 150 } }
            layer.enabled: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1.0
                blurMax: 24
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            scale: press.value
            color: Qt.rgba(1, 1, 1, area.containsMouse ? 0.14 : 0.07)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.14)
            Behavior on color { ColorAnimation { duration: 140 } }
        }
        Text {
            anchors.centerIn: parent
            text: String.fromCodePoint(button.code)
            color: island.textColor
            font.family: island.fontFamily
            font.pixelSize: button.glyph
            scale: press.value
        }
        MouseArea {
            id: area
            anchors.fill: parent
            enabled: island.media.active
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.pressed()
        }
    }

    Row {
        id: buttons
        anchors.right: parent.right
        anchors.rightMargin: 22
        anchors.verticalCenter: parent.verticalCenter
        spacing: 12

        RoundButton {
            anchors.verticalCenter: parent.verticalCenter
            code: 0xF04AE
            delay: 0.1
            onPressed: island.media.prev()
        }
        RoundButton {
            anchors.verticalCenter: parent.verticalCenter
            width: 44
            code: island.media.playing ? 0xF03E4 : 0xF040A
            glyph: 20
            glow: 0.45
            delay: 0.14
            onPressed: island.media.toggle()
        }
        RoundButton {
            anchors.verticalCenter: parent.verticalCenter
            code: 0xF04AD
            delay: 0.18
            onPressed: island.media.next()
        }
    }
}
