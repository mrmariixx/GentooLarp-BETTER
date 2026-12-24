import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// The sound of the desktop, from the speaker on the bar: a ball of light in a ring that is the
// volume (turn it by the ring, press the ball to mute), the microphone, the outputs to choose
// from, and every program that plays something with a level of its own.
Item {
    id: panel

    property real reveal: 1              // 0..1, the parts drop in one after another
    property var levels: []              // 0..1 per bar of desktop audio, from cava
    property real loudness: 0
    signal dismissed()

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource
    readonly property var sound: sink?.ready ? sink.audio : null
    readonly property var voice: source?.ready ? source.audio : null
    readonly property var nodes: Pipewire.nodes.values
    readonly property var outputs: nodes.filter(n => n.isSink && !n.isStream && n.type === PwNodeType.AudioSink)
    readonly property var inputs: nodes.filter(n => !n.isStream && n.type === PwNodeType.AudioSource)
    readonly property var streams: nodes.filter(n => n.type === PwNodeType.AudioOutStream && !/^(cava|quickshell)$/i.test(n.name))
    // a node only tells its volume while somebody keeps an eye on it
    PwObjectTracker { objects: [panel.sink, panel.source].concat(panel.streams).filter(n => n) }

    implicitWidth: 600
    implicitHeight: Math.max(orb.height + 8, side.height + 44) + (streams.length ? apps.height + 14 : 0) + 18

    function reset() { forceActiveFocus() }
    function nameOf(n) { return n ? n.nickname || n.description || n.name : "" }
    function appear(i) { return Math.max(0, Math.min(1, (reveal - 0.35 - i * 0.07) / 0.4)) }
    function set(v) {
        if (!sound) return
        if (sound.muted && v > 0) sound.muted = false
        sound.volume = v
    }
    function nudge(steps) { if (sound) set(Math.max(0, Math.min(Math.max(1, sound.volume), sound.volume + steps * ShellConfig.volumeStep / 100))) }
    Keys.onPressed: event => {
        event.accepted = true
        switch (event.key) {
        case Qt.Key_Escape: dismissed(); break
        case Qt.Key_Up: case Qt.Key_Right: case Qt.Key_K: case Qt.Key_L: nudge(1); break
        case Qt.Key_Down: case Qt.Key_Left: case Qt.Key_J: case Qt.Key_H: nudge(-1); break
        case Qt.Key_M: case Qt.Key_Space: if (sound) sound.muted = !sound.muted; break
        default: event.accepted = false
        }
    }

    VolumeOsd {
        id: orb
        x: -6
        y: 4
        width: implicitWidth
        height: implicitHeight
        scale: 0.6 + 0.4 * panel.appear(0)
        opacity: panel.appear(0)
        fontFamily: SettingsUi.iconFont
        volume: panel.sound ? Math.round(panel.sound.volume * 100) : 0
        muted: panel.sound?.muted ?? false
        loudness: panel.loudness
        levels: panel.levels

        MouseArea {
            property bool turning: false
            property real travel: 0
            property real last: 0
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            function angle(m) { return (Math.atan2(m.x - width / 2, 122 - m.y) / (2 * Math.PI) + 1) % 1 }
            onPressed: m => {
                turning = Math.hypot(m.x - width / 2, m.y - 122) > 52
                if (!turning) return
                last = angle(m)
                panel.set(last)
            }
            // past the top it stops, instead of jumping from full to nothing
            onPositionChanged: m => {
                if (!pressed || !turning) return
                var a = angle(m)
                if (Math.abs(a - last) > 0.5) a = last > 0.5 ? 1 : 0
                else last = a
                panel.set(a)
            }
            onClicked: if (!turning && panel.sound) panel.sound.muted = !panel.sound.muted
            onWheel: w => {
                travel += w.angleDelta.y
                const steps = Math.trunc(travel / 120)
                travel -= steps * 120
                if (steps) panel.nudge(steps)
            }
        }
    }

    component Heading: Text {
        color: SettingsUi.textDim
        font.family: SettingsUi.font
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 0.8
    }
    component Choice: Item {
        id: choice
        required property var modelData
        property bool on: false
        property string glyph: ""
        signal picked()
        width: side.width
        height: 34
        Rectangle {
            anchors.fill: parent
            radius: 12
            color: choice.on ? SettingsUi.alpha(SettingsUi.accent, 0.2) : SettingsUi.alpha(SettingsUi.text, area.containsMouse ? 0.08 : 0)
            Behavior on color { ColorAnimation { duration: 180 } }
        }
        Text {
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            text: choice.glyph
            font.family: SettingsUi.iconFont
            font.pixelSize: 15
            color: choice.on ? SettingsUi.accent : SettingsUi.textDim
        }
        Text {
            x: 36
            width: parent.width - 64
            anchors.verticalCenter: parent.verticalCenter
            text: panel.nameOf(choice.modelData)
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.family: SettingsUi.font
            font.pixelSize: 13
            color: choice.on ? SettingsUi.text : SettingsUi.textDim
        }
        Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            width: 8
            height: 8
            radius: 4
            color: SettingsUi.accent
            scale: choice.on ? 1 : 0
            Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack; easing.overshoot: 3 } }
        }
        MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: choice.picked() }
    }
    function glyphOf(n) {
        const s = (n.name + " " + n.description).toLowerCase()
        return SettingsUi.glyph(/hdmi|displayport/.test(s) ? 0xF0379 : /bluez|headphone|headset|cuffie/.test(s) ? 0xF02CB : 0xF04C3)
    }

    Column {
        id: side
        x: 300
        y: 26
        width: panel.width - x - 24
        spacing: 6

        Heading { text: Lang.t("Output"); opacity: panel.appear(1) }
        Repeater {
            model: ScriptModel { values: panel.outputs.slice(0, 4) }
            Choice {
                on: modelData === panel.sink
                glyph: panel.glyphOf(modelData)
                opacity: panel.appear(1)
                onPicked: Pipewire.preferredDefaultAudioSink = modelData
            }
        }
        Item { width: 1; height: 4 }
        Heading { text: Lang.t("Microphone"); opacity: panel.appear(2); visible: panel.source !== null }
        Level {
            width: parent.width
            visible: panel.voice !== null
            opacity: panel.appear(2)
            value: panel.voice?.volume ?? 0
            off: panel.voice?.muted ?? false
            glyph: off ? "\uF131" : "\uF130"
            label: panel.nameOf(panel.source)
            onMoved: v => panel.voice.volume = v
            onToggled: panel.voice.muted = !panel.voice.muted
        }
        Repeater {
            model: ScriptModel { values: panel.inputs.length > 1 ? panel.inputs.filter(n => n !== panel.source).slice(0, 2) : [] }
            Choice {
                glyph: "\uF130"
                opacity: panel.appear(2)
                onPicked: Pipewire.preferredDefaultAudioSource = modelData
            }
        }
        PanelButton {
            opacity: panel.appear(3)
            glyph: SettingsUi.glyph(0xF0493)
            text: Lang.t("More settings")
            onClicked: {
                Quickshell.execDetached({ command: ["sh", "-c", 'for p in pavucontrol pwvucontrol pavucontrol-qt; do command -v $p >/dev/null && exec $p; done; notify-send "Audio" "pavucontrol?"'], environment: ShellConfig.appEnv })
                panel.dismissed()
            }
        }
    }

    // Who is playing
    Column {
        id: apps
        x: 24
        y: Math.max(orb.height + 8, side.height + 44)
        width: panel.width - 48
        spacing: 8
        visible: panel.streams.length > 0
        opacity: panel.appear(3)
        Heading { text: Lang.t("Programs") }
        Repeater {
            model: ScriptModel { values: panel.streams.slice(0, 5) }
            Level {
                id: app
                required property var modelData
                width: apps.width
                value: modelData.audio?.volume ?? 0
                off: modelData.audio?.muted ?? false
                glyph: off ? "\uF026" : "\uF028"
                label: {
                    const p = modelData.properties
                    const who = p["application.name"] || modelData.description || modelData.name, what = p["media.name"] || ""
                    return what && what !== who ? who + "  ·  " + what : who
                }
                live: off ? 0 : peak.peak
                PwNodePeakMonitor { id: peak; node: app.modelData; enabled: panel.enabled }
                onMoved: v => { if (modelData.audio) modelData.audio.volume = v }
                onToggled: if (modelData.audio) modelData.audio.muted = !modelData.audio.muted
            }
        }
    }
}
