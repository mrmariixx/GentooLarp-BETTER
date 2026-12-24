import QtQuick

// A level to drag, filled like the battery is: with something that sloshes when it is moved
// and then comes to rest. Nothing is drawn while it is still.
Item {
    id: line

    property real value: 0               // 0..1
    property bool off: false             // muted
    property string glyph: ""            // at its left end; a click there is `toggled`
    property string label: ""
    property real live: 0                // 0..1, the sound going through it
    property color tint: SettingsUi.accent
    signal moved(real v)
    signal toggled()

    implicitWidth: 240
    implicitHeight: 34

    Spring { id: shown; target: Math.max(0, Math.min(1, line.value)); omega: 24; zeta: 0.8; Component.onCompleted: snap() }

    property real stir: 0
    property real time: 0
    onValueChanged: if (visible) stir = 1
    FrameAnimation {
        running: line.visible && (line.stir > 0.02 || line.live > 0.02 || drag.pressed)
        onTriggered: {
            const dt = Math.min(frameTime, 0.05)
            line.time += dt
            const to = drag.pressed ? 1 : Math.min(0.8, line.live * 1.4)
            line.stir += (to - line.stir) * (1 - Math.exp(-dt * (to > line.stir ? 12 : 3)))
        }
    }

    readonly property color shade: off ? SettingsUi.mix(SettingsUi.textFaint, SettingsUi.bgTint, 0.3) : tint
    scale: drag.pressed ? 1.015 : 1
    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: SettingsUi.alpha(SettingsUi.text, drag.containsMouse ? 0.1 : 0.07)
        Behavior on color { ColorAnimation { duration: 150 } }
    }
    ShaderEffect {
        anchors.fill: parent
        property size area: Qt.size(width, height)
        // the round end always shows, so that the icon has something to sit on
        property real level: (parent.height + (width - parent.height) * shown.value) / width
        property real time: line.time
        property real stir: line.stir * 2.2
        property color juice: line.shade
        Behavior on juice { ColorAnimation { duration: 220 } }
        fragmentShader: Qt.resolvedUrl("shaders/juice.frag.qsb")
    }
    readonly property color ink: Theme.colors.darkText ?? "#111111"
    Text {
        id: icon
        width: parent.height
        height: parent.height
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        text: line.glyph
        font.family: SettingsUi.iconFont
        font.pixelSize: 15
        color: line.ink
        scale: iconPress.pressed ? 0.8 : iconPress.containsMouse ? 1.15 : 1
        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack; easing.overshoot: 3 } }
    }
    // twice, dark on the filled part and light on the rest
    component Caption: Text {
        x: line.height + 2
        height: line.height
        width: line.width - x - 54
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: line.label
        textFormat: Text.PlainText
        font.family: SettingsUi.font
        font.pixelSize: 12
        font.weight: Font.Medium
    }
    Caption { color: SettingsUi.text }
    Item {
        width: line.height + (line.width - line.height) * shown.value
        height: line.height
        clip: true
        Caption { color: line.ink }
    }
    Text {
        anchors.right: parent.right
        anchors.rightMargin: 13
        anchors.verticalCenter: parent.verticalCenter
        text: Math.round(line.value * 100) + "%"
        color: shown.value > 0.93 ? line.ink : SettingsUi.textDim
        font.family: SettingsUi.font
        font.pixelSize: 12
        font.weight: Font.DemiBold
        font.features: ({ "tnum": 1 })
    }

    MouseArea {
        id: drag
        property real travel: 0
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        function at(x) { line.moved(Math.max(0, Math.min(1, (x - line.height / 2) / (line.width - line.height)))) }
        onPressed: m => at(m.x)
        onPositionChanged: m => { if (pressed) at(m.x) }
        onWheel: w => {
            travel += w.angleDelta.y
            const steps = Math.trunc(travel / 120)
            travel -= steps * 120
            if (steps) line.moved(Math.max(0, Math.min(Math.max(1, line.value), line.value + steps * ShellConfig.volumeStep / 100)))
        }
    }
    MouseArea {
        id: iconPress
        visible: line.glyph !== ""
        width: parent.height
        height: parent.height
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: line.toggled()
    }
}
