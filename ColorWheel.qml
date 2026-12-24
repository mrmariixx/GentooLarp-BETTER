import QtQuick

// A disc of colours with a brightness line, the colour as a code to type over, and the
// brightness as a number. `ui` brings the colours and fonts of whoever shows it.
Item {
    id: cw

    required property var ui
    property string hex                 // "a1b2c3"
    signal picked(string hex)

    // kept here while dragging, so that grey and black don't forget the hue
    property real hue: 0
    property real sat: 0
    property real val: 1
    property string mine: ""

    implicitWidth: 460
    implicitHeight: 166
    onHexChanged: take()
    Component.onCompleted: take()
    function take() {
        if (hex.toLowerCase() === mine.toLowerCase()) return
        const c = Qt.color("#" + hex)
        if (c.hsvHue >= 0) hue = c.hsvHue
        sat = c.hsvSaturation
        val = c.hsvValue
        mine = hex
    }
    function give() { mine = String(Qt.hsva(hue, sat, val, 1)).slice(1, 7); if (mine !== hex) picked(mine) }

    component Edge: Rectangle {
        property bool shown
        anchors.fill: parent
        anchors.margins: -4
        radius: (parent.radius ?? 10) + 4
        color: "transparent"
        border.width: 2
        border.color: cw.ui.accent
        visible: shown
    }

    Item {
        id: disc
        x: 18
        y: 4
        width: 150
        height: 150
        property real radius: 75
        activeFocusOnTab: true
        Keys.onLeftPressed: { cw.hue = (cw.hue + 0.98) % 1; cw.give() }
        Keys.onRightPressed: { cw.hue = (cw.hue + 0.02) % 1; cw.give() }
        Edge { shown: disc.activeFocus }
        ShaderEffect { anchors.fill: parent; property real bright: 0.35 + 0.65 * cw.val; fragmentShader: Qt.resolvedUrl("shaders/wheel.frag.qsb") }
        Rectangle {
            x: 75 + 75 * cw.sat * Math.cos(cw.hue * 2 * Math.PI) - 11
            y: 75 - 75 * cw.sat * Math.sin(cw.hue * 2 * Math.PI) - 11
            width: 22
            height: 22
            radius: 11
            color: "#" + cw.hex
            border.width: 3
            border.color: "#ffffff"
            scale: grab.pressed ? 1.25 : 1
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
        }
        MouseArea {
            id: grab
            anchors.fill: parent
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            function at(m) {
                const dx = m.x - 75, dy = 75 - m.y
                cw.hue = (Math.atan2(dy, dx) / (2 * Math.PI) + 1) % 1
                cw.sat = Math.min(1, Math.hypot(dx, dy) / 75)
                cw.give()
            }
            onPressed: m => at(m)
            onPositionChanged: m => { if (pressed) at(m) }
        }
    }
    Column {
        x: 196
        y: 26
        spacing: 18
        Row {
            spacing: 12
            Rectangle { width: 44; height: 44; radius: 14; color: "#" + cw.hex; border.width: 1; border.color: cw.ui.a(cw.ui.text, 0.25) }
            ValueBox {
                ui: cw.ui
                anchors.verticalCenter: parent.verticalCenter
                width: 104
                height: 34
                mono: true
                text: "#" + cw.hex
                onTyped: t => { const m = t.trim().match(/^#?([0-9a-f]{6})$/i); if (m) { cw.picked(m[1].toLowerCase()) } }
            }
        }
        Column {
            spacing: 2
            Text { text: Lang.t("Brightness"); font.family: cw.ui.font; font.pixelSize: 12; color: cw.ui.dim }
            PercentLine {
                ui: cw.ui
                width: Math.min(270, cw.width - 196)
                from: 10
                value: Math.round(cw.val * 100)
                onMoved: v => { cw.val = v / 100; cw.give() }
            }
        }
    }
}
