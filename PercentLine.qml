import QtQuick

// A line to drag along, with its number in percent beside it to type over.
Item {
    id: line
    required property var ui
    property real from: 0
    property real to: 100
    property real value: 0
    signal moved(real v)

    implicitWidth: 270
    implicitHeight: 32
    function put(v) { const n = Math.max(from, Math.min(to, Math.round(v))); if (n !== value) moved(n) }

    Item {
        id: track
        width: parent.width - 58
        height: parent.height
        readonly property real at: Math.max(0, Math.min(1, (line.value - line.from) / (line.to - line.from)))
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 6; radius: 3; color: line.ui.a(line.ui.text, 0.14) }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(6, 9 + (parent.width - 18) * track.at)
            height: 6
            radius: 3
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: line.ui.accentDeep }
                GradientStop { position: 1; color: line.ui.accent }
            }
        }
        Rectangle {
            property real size: drag.pressed ? 23 : drag.containsMouse ? 21 : 18
            x: 9 + (parent.width - 18) * track.at - width / 2
            anchors.verticalCenter: parent.verticalCenter
            width: size
            height: size
            radius: size / 2
            color: Qt.lighter(line.ui.accent, 1.55)
            border.width: 2
            border.color: line.ui.accent
            Behavior on size { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }
        }
        MouseArea {
            id: drag
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            function at(mx) { line.put(line.from + (mx - 9) / (width - 18) * (line.to - line.from)) }
            onPressed: m => at(m.x)
            onPositionChanged: m => { if (pressed) at(m.x) }
            onWheel: w => line.put(line.value + (w.angleDelta.y > 0 ? 1 : -1))
        }
    }
    ValueBox {
        ui: line.ui
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 54
        plain: true
        text: line.value + "%"
        onTyped: t => { const n = parseFloat(t.replace(",", ".")); if (!isNaN(n)) line.put(n) }
        onNudged: d => line.put(line.value + d)
    }
}
