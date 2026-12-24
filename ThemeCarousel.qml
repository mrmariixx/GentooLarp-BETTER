import QtQuick
import QtQuick.Effects
import QtMultimedia
import Quickshell.Widgets

// Wallpaper strip shown inside the morphed bar. Selection state lives in the
// bar; this only lays the cards out around a continuous `position`.
Item {
    id: carousel

    property var themes: []
    property string current: ""
    property bool busy: false
    property bool failed: false
    property real position: 0   // continuous cursor, unbounded when wrapping
    property real reveal: 1     // 0..1, cards fan out from the centre as it grows

    signal picked(int step)     // card clicked: steps away from the centre

    readonly property real cardWidth: 304
    readonly property real cardHeight: 171
    readonly property real sideScale: 0.66
    readonly property real gap: 26
    readonly property real firstGap: cardWidth * (1 + sideScale) / 2 + gap
    readonly property real restGap: cardWidth * sideScale + gap

    readonly property int count: themes.length
    readonly property bool wraps: count >= 3
    // How many cards are shown on each side of the centre one.
    readonly property real reach: wraps ? Math.min((count - 1) / 2, 2) : Math.max(count - 1, 0)

    function place(distance) {
        return distance <= 1 ? distance * firstGap : firstGap + (distance - 1) * restGap
    }

    // One player is shared by every card. The first clip brings it up; the clip is let go
    // (decoder, frames) once the strip has been closed for a while.
    property MediaPlayer player: null
    Component { id: playerMaker; MediaPlayer { loops: MediaPlayer.Infinite } }
    property int playingIndex: -1

    // `card` is the Loader the clip shows in
    function play(index, card) {
        if (player === null) player = playerMaker.createObject(carousel)
        if (playingIndex !== index) {
            player.stop()
            player.source = themes[index].video
            player.videoOutput = card.item
            playingIndex = index
        }
        player.play()
    }
    function letGo() {
        playingIndex = -1
        if (player === null) return
        player.stop()
        player.source = ""
        player.videoOutput = null
    }
    onVisibleChanged: {
        if (!visible && player !== null) player.pause()
        release.running = !visible && playingIndex >= 0
    }
    Timer { id: release; interval: 10000; onTriggered: carousel.letGo() }
    onThemesChanged: letGo()

    implicitWidth: 2 * place(reach) + cardWidth * (reach > 0 ? sideScale : 1)
    implicitHeight: cardHeight

    Text {
        anchors.centerIn: parent
        visible: carousel.count === 0
        text: "No themes in ~/.config/themes"
        color: Theme.colors.textPrimary ?? "#ffffff"
        opacity: 0.6
        font.pixelSize: 13
    }

    Repeater {
        model: carousel.themes

        Item {
            id: card
            required property var modelData
            required property int index

            readonly property real offset: {
                const raw = index - carousel.position
                if (!carousel.wraps) return raw
                const n = carousel.count
                return ((raw + n / 2) % n + n) % n - n / 2
            }
            readonly property real distance: Math.abs(offset)
            readonly property real nearness: 1 - Math.min(distance, 1)
            readonly property bool chosen: Math.round(offset) === 0
            // The wallpaper clip starts once the card has come to rest in the centre.
            readonly property bool playing: carousel.playingIndex === index && carousel.player !== null
                                            && carousel.player.playbackState === MediaPlayer.PlayingState
            Timer {
                interval: 180
                running: card.chosen && card.nearness > 0.995 && carousel.reveal > 0.98
                         && carousel.visible && !!card.modelData.video && !card.playing
                onTriggered: carousel.play(card.index, screen)
            }
            // The theme's own colour, with dark ones lifted so they read against the tinted panel.
            readonly property color base: modelData.colors.barAccent ?? "#ffffff"
            readonly property color accent: Qt.hsla(base.hslHue, base.hslSaturation, Math.max(base.hslLightness, 0.55), 1)

            width: carousel.cardWidth
            height: carousel.cardHeight
            x: (carousel.width - width) / 2
               + Math.sign(offset) * carousel.place(distance) * (0.7 + 0.3 * carousel.reveal)
            y: (carousel.height - height) / 2
            z: 10 - distance
            scale: carousel.sideScale + (1 - carousel.sideScale) * nearness
            // Cards fade out before they wrap around to the other side.
            opacity: (0.5 + 0.5 * nearness)
                     * (carousel.wraps ? Math.max(0, Math.min(1, (carousel.count / 2 - distance) * 2)) : 1)
            visible: opacity > 0

            Rectangle {
                anchors.centerIn: parent
                width: parent.width + 10
                height: parent.height + 10
                radius: 20
                color: card.accent
                opacity: 0.55 * card.nearness
                visible: opacity > 0.01
                layer.enabled: true
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 1.0
                    blurMax: 32
                }
            }

            ClippingRectangle {
                anchors.fill: parent
                radius: 16
                color: card.modelData.colors.bgDark ?? "#1a1a1a"

                // A theme without a wallpaper shows its colours
                Rectangle {
                    anchors.fill: parent
                    visible: !card.modelData.preview
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: card.modelData.colors.bgDark ?? "#1a1a1a" }
                        GradientStop { position: 0.55; color: card.modelData.colors.bg ?? card.accent }
                        GradientStop { position: 1; color: card.accent }
                    }
                }

                // Slightly wider than the card so the picture drifts as it rolls.
                Image {
                    id: still
                    width: parent.width + 56
                    height: parent.height
                    x: -28 - Math.max(-1, Math.min(1, card.offset)) * 28
                    source: card.modelData.preview
                    sourceSize.width: 720
                    asynchronous: true
                    mipmap: true
                    fillMode: Image.PreserveAspectCrop
                }

                Loader {
                    id: screen
                    anchors.fill: still
                    active: carousel.player !== null && !!card.modelData.video
                    sourceComponent: VideoOutput { fillMode: VideoOutput.PreserveAspectCrop }
                    opacity: card.playing && carousel.player.position > 60 ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 350; easing.type: Easing.OutCubic } }
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: 16
                color: "transparent"
                border.width: 1 + card.nearness
                border.color: carousel.failed && card.chosen ? "#ee8998" : card.accent
                opacity: 0.18 + 0.72 * card.nearness
                Behavior on border.color { ColorAnimation { duration: 200 } }
            }

            // Marks the applied theme; stretches and pulses while one is being applied.
            Rectangle {
                id: marker
                readonly property bool applying: carousel.busy && card.chosen
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 9
                anchors.horizontalCenter: parent.horizontalCenter
                width: applying ? 30 : 6
                height: 4
                radius: 2
                color: card.accent
                visible: applying || card.modelData.name === carousel.current
                Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                SequentialAnimation on opacity {
                    running: marker.applying
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation { from: 0.9; to: 0.3; duration: 450; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.3; to: 0.9; duration: 450; easing.type: Easing.InOutSine }
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: carousel.picked(Math.round(card.offset))
            }
        }
    }
}
