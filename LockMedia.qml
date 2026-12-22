import QtQuick
import QtQuick.Effects
import Quickshell.Widgets

// The lock screen's media controller in the notification header. Between the
// bell and the trash it is a small pill: a round cover, the title over the
// artist, and prev / play / next. With no notifications around it it morphs
// into the full-size player (`big`), and back when one arrives; the big one
// matches the bar's media island (MediaPanel): a glowing cover, a status line
// (animated play/pause glyph, time, equalizer) and glass buttons with halos.
// The progress fills the glass from the left as an accent wash glowing at the
// playhead; drag across it to scrub. The cover turns slowly while playing.
Item {
    id: media

    required property var context
    property color textColor: "white"
    property color accent: "white"
    readonly property color accentLight: Qt.rgba(accent.r + (1 - accent.r) * 0.4, accent.g + (1 - accent.g) * 0.4, accent.b + (1 - accent.b) * 0.4, 1)
    property string fontFamily: ""
    property bool big: false    // the full-size player, or the small pill

    // How far each part has grown, 0 the pill → 1 the full player. The shape
    // itself is sized from outside (LockNotifications); inside it the cover
    // leads, the text follows and the buttons come last, each landing with a
    // little pop, so the morph flows instead of scaling as one block.
    readonly property real shapeT: (height - 36) / (88 - 36)
    readonly property real artT: artMix.value
    readonly property real textT: textMix.value
    readonly property real buttonT: buttonMix.value
    Spring { id: artMix; target: media.big ? 1 : 0; omega: media.big ? 19 : 22; zeta: media.big ? 0.6 : 0.85 }
    Spring { id: textMix; target: media.big ? 1 : 0; omega: media.big ? 15 : 20; zeta: media.big ? 0.72 : 0.9 }
    Spring { id: buttonMix; target: media.big ? 1 : 0; omega: media.big ? 13 : 18; zeta: media.big ? 0.58 : 0.85 }

    function lerp(small, big, t) { return small + (big - small) * t }

    property real sway: 0       // the note's rocking while music plays
    // Where the fill has got to. The position only updates once a second, so
    // while playing it glides linearly from one update to the next and never
    // stops in between; seeks, new tracks and pauses ease over quickly. It
    // glides as a fraction, so the pill can change width under it.
    property real played: 0
    property bool scrubbing: false
    property real scrub: 0
    readonly property real shownPlayed: scrubbing ? scrub : played
    readonly property real playhead: width * shownPlayed
    readonly property real progress: context.mediaProgress
    Component.onCompleted: {
        played = progress
        artMix.snap()
        textMix.snap()
        buttonMix.snap()
    }
    onProgressChanged: {
        const ahead = progress - played
        const steady = context.mediaPlaying && ahead >= 0 && ahead < 0.05
        glide.stop()
        glide.to = progress
        glide.duration = steady ? 1000 : 400
        glide.easing.type = steady ? Easing.Linear : Easing.OutCubic
        glide.start()
    }
    NumberAnimation { id: glide; target: media; property: "played" }

    Spring { id: shown; target: media.context.mediaActive ? 1 : 0; omega: 20; zeta: 0.75 }

    visible: shown.value > 0.01
    opacity: Math.max(0, Math.min(1, shown.value))
    scale: 0.85 + 0.15 * shown.value

    // The cover turns like a record while playing and holds its angle on pause.
    property real spin: 0
    FrameAnimation {
        running: media.visible && media.context.mediaPlaying
        onTriggered: media.spin = (media.spin + 18 * Math.min(frameTime, 0.05)) % 360
    }

    NumberAnimation on sway {
        running: media.context.mediaPlaying
        from: 0; to: 2 * Math.PI
        duration: 2400
        loops: Animation.Infinite
    }

    component MediaButton: Item {
        id: button
        property int code
        property real size: 14          // the glyph in the small pill
        property real bigSize: 20       // and in the full-size player
        signal pressed()
        width: media.lerp(28, 36, media.buttonT)
        height: width

        property real glow: 0.28        // the accent halo in the full-size player
        Spring { id: press; target: area.pressed ? 0.82 : area.containsMouse ? 1.15 : 1; omega: 30; zeta: 0.5; value: 1 }

        // Soft accent halo, only in the full-size player (it would spill out of the pill)
        Rectangle {
            anchors.centerIn: parent
            width: parent.width + 10
            height: width
            radius: width / 2
            color: media.accent
            opacity: button.glow * (area.containsMouse ? 1.6 : 1) * Math.max(0, media.buttonT)
            visible: opacity > 0.005
            Behavior on opacity { NumberAnimation { duration: 150 } }
            layer.enabled: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1.0
                blurMax: 24
            }
        }
        // Glass ring in the full-size player; just a hover wash in the pill
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            scale: media.lerp(1, press.value, Math.max(0, Math.min(1, media.buttonT)))
            color: Qt.rgba(1, 1, 1, (area.containsMouse ? 0.12 : 0) + 0.07 * Math.max(0, Math.min(1, media.buttonT)))
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.14 * Math.max(0, Math.min(1, media.buttonT)))
            Behavior on color { ColorAnimation { duration: 140 } }
        }
        Text {
            anchors.centerIn: parent
            text: String.fromCodePoint(button.code)
            color: media.textColor
            font.family: media.fontFamily
            // Drawn at the big size and scaled, so it shrinks smoothly
            font.pixelSize: button.bigSize
            scale: press.value * media.lerp(button.size / button.bigSize, 1, media.buttonT)
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.pressed()
        }
    }

    component StatusGlyph: Text {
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
        color: media.accentLight
        font.family: media.fontFamily
        font.pixelSize: 12
        opacity: Math.max(0, Math.min(1, presence.value))
        scale: 0.3 + 0.7 * presence.value
        rotation: -90 * (1 - presence.value)
        visible: presence.value > 0.01
    }

    // Same glass as the bell and the trash
    ClippingRectangle {
        anchors.fill: parent
        radius: media.lerp(18, 28, Math.max(0, Math.min(1, media.shapeT)))
        color: Qt.rgba(0, 0, 0, 0.28)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.1)

        // Progress: the glass fills up with the accent, brightening toward the
        // playhead, where a soft column of light glows. The fill and its
        // feather are separate rects with fixed stops (a stop bound to the
        // width draws a hard edge); it stays dim on the left, under the text.
        Rectangle {
            width: media.playhead
            height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(media.accent, 0.06) }
                GradientStop { position: 0.6; color: Qt.alpha(media.accent, 0.14) }
                GradientStop { position: 1; color: Qt.alpha(media.accent, 0.3) }
            }
        }
        Rectangle {
            x: media.playhead
            width: 32
            height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(media.accent, 0.3) }
                GradientStop { position: 1; color: Qt.alpha(media.accent, 0) }
            }
        }
        // (padded, so the blur is not cut to the column's own box)
        Item {
            x: media.playhead - width / 2
            y: -40
            width: 180
            height: parent.height + 80
            opacity: media.shownPlayed > 0 ? 1 : 0
            layer.enabled: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1.0
                blurMax: 48
            }

            Rectangle {
                anchors.centerIn: parent
                width: 36
                height: media.height
                radius: width / 2
                color: Qt.alpha(media.accentLight, media.scrubbing ? 0.5 : 0.32)
                Behavior on color { ColorAnimation { duration: 150 } }
            }
        }
    }

    // Drag across the player to scrub; under the buttons
    MouseArea {
        property real pressX: 0
        anchors.fill: parent
        cursorShape: media.scrubbing ? Qt.SizeHorCursor : Qt.ArrowCursor
        onPressed: mouse => pressX = mouse.x
        onPositionChanged: mouse => {
            if (!pressed || !media.context.mediaCanSeek) return
            if (!media.scrubbing && Math.abs(mouse.x - pressX) < 6) return
            media.scrubbing = true
            media.scrub = Math.max(0, Math.min(1, mouse.x / media.width))
        }
        onReleased: {
            if (!media.scrubbing) return
            glide.stop()
            media.played = media.scrub
            media.context.mediaSeekTo(media.scrub)
            media.scrubbing = false
        }
        onCanceled: media.scrubbing = false
    }

    // The cover's accent halo, growing in with the full-size player
    Item {
        x: art.x + art.width / 2 - width / 2
        y: art.y + art.height / 2 - height / 2
        width: art.width + 64
        height: width
        opacity: (media.context.mediaPlaying ? 0.42 : 0.28) * Math.max(0, Math.min(1, media.artT))
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: 250 } }
        layer.enabled: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: 1.0
            blurMax: 32
        }
        Rectangle {
            anchors.centerIn: parent
            width: art.width + 6
            height: width
            radius: width / 2
            color: media.accent
        }
    }

    ClippingRectangle {
        id: art
        x: media.lerp(4, 14, media.artT)
        anchors.verticalCenter: parent.verticalCenter
        // Leads the morph, but never past the glass while the height catches up
        width: Math.min(media.lerp(28, 60, media.artT), media.height - 8)
        height: width
        radius: width / 2
        color: Qt.alpha(media.accent, 0.25)

        Text {
            anchors.centerIn: parent
            visible: cover.status !== Image.Ready
            text: String.fromCodePoint(0xF075A)
            color: media.textColor
            opacity: 0.8
            font.family: media.fontFamily
            font.pixelSize: 26
            scale: media.lerp(0.5, 1, media.artT)
            rotation: media.context.mediaPlaying ? 10 * Math.sin(media.sway) : 0
        }
        Image {
            id: cover
            anchors.fill: parent
            source: media.context.mediaArt
            rotation: media.spin
            smooth: true
            sourceSize.width: 180
            sourceSize.height: 180
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
    }

    // Title over artist, drawn at the big size and scaled down in the pill
    Item {
        id: info
        anchors.left: art.right
        anchors.leftMargin: media.lerp(10, 14, media.textT)
        anchors.right: buttons.left
        anchors.rightMargin: media.lerp(4, 10, media.textT)
        anchors.verticalCenter: parent.verticalCenter
        height: lines.height * lines.scale

        Column {
            id: lines
            width: info.width / scale
            scale: media.lerp(11 / 13, 1, media.textT)
            transformOrigin: Item.TopLeft
            spacing: media.lerp(0, 4, media.textT)

            Text {
                width: parent.width
                text: media.context.mediaTitle
                textFormat: Text.PlainText
                color: media.textColor
                font.pixelSize: 13
                font.bold: true
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text !== ""
                text: media.context.mediaArtist
                textFormat: Text.PlainText
                color: media.textColor
                opacity: 0.62
                font.pixelSize: 11
                elide: Text.ElideRight
            }
            // Status line, only in the full-size player: it opens up as the
            // text grows and folds away in the pill.
            Item {
                width: parent.width
                height: 16 * Math.max(0, Math.min(1, media.textT))
                opacity: Math.max(0, Math.min(1, (media.textT - 0.4) / 0.6))
                visible: opacity > 0.01

                // Play / pause glyph; the old one spins and shrinks away while
                // the new one pops in with a little overshoot.
                Item {
                    id: indicator
                    readonly property string mode: media.context.mediaPlaying ? "playing" : "paused"
                    anchors.verticalCenter: parent.verticalCenter
                    width: 14
                    height: 14

                    StatusGlyph { when: "playing"; code: 0xF075A }
                    StatusGlyph { when: "paused"; code: 0xF03E4 }
                }
                Text {
                    id: readout
                    anchors.left: indicator.right
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    visible: (media.context.mediaLength ?? 0) > 0
                    text: visible ? media.context.mediaClock(media.scrubbing ? media.scrub * media.context.mediaLength : media.context.mediaPosition)
                                    + " / " + media.context.mediaClock(media.context.mediaLength) : ""
                    color: media.textColor
                    opacity: 0.5
                    font.family: media.fontFamily
                    font.pixelSize: 10
                }
                // Equalizer; merges into a line when it goes quiet
                MiniWave {
                    anchors.left: readout.visible ? readout.right : indicator.right
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    levels: media.context.audioLevels ?? []
                    playing: media.context.mediaPlaying && !(media.context.mediaStopping ?? false)
                    color: media.accentLight
                    glow: media.accent
                }
            }
        }
    }

    Row {
        id: buttons
        anchors.right: parent.right
        anchors.rightMargin: media.lerp(4, 14, media.buttonT)
        anchors.verticalCenter: parent.verticalCenter
        spacing: media.lerp(0, 10, media.buttonT)

        MediaButton { anchors.verticalCenter: parent.verticalCenter; code: 0xF04AE; onPressed: media.context.mediaPrev() }
        MediaButton {
            anchors.verticalCenter: parent.verticalCenter
            width: media.lerp(28, 46, media.buttonT)
            code: media.context.mediaPlaying ? 0xF03E4 : 0xF040A
            size: 17
            bigSize: 24
            glow: 0.45
            onPressed: media.context.mediaToggle()
        }
        MediaButton { anchors.verticalCenter: parent.verticalCenter; code: 0xF04AD; onPressed: media.context.mediaNext() }
    }
}
