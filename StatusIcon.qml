import QtQuick
import QtQuick.Effects

// Small glowing status glyph for the bar (mic, notifications): a blurred
// halo in the state colour behind the icon. Left/right clicks are forwarded.
Item {
    id: root

    property string icon
    property color tint
    property string fontFamily
    property string hint: ""             // shown in the bar's tooltip
    readonly property bool hovered: hover.containsMouse
    signal clicked()
    signal rightClicked()

    implicitWidth: 20
    implicitHeight: 20
    // under the pointer it swells, like the logo
    scale: hovered ? 1.18 : 1
    Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 } }

    Rectangle {
        anchors.centerIn: parent
        width: 24
        height: 24
        radius: 12
        color: root.tint
        opacity: hover.containsMouse ? 0.6 : 0.4
        Behavior on color { ColorAnimation { duration: 200 } }
        Behavior on opacity { NumberAnimation { duration: 150 } }
        layer.enabled: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: 1.0
            blurMax: 16
        }
    }

    Text {
        anchors.centerIn: parent
        text: root.icon
        font.family: root.fontFamily
        font.pixelSize: 12
        color: root.tint
        scale: hover.pressed ? 0.85 : 1
        Behavior on color { ColorAnimation { duration: 200 } }
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
    }

    MouseArea {
        id: hover
        anchors.fill: parent
        anchors.margins: -4
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => mouse.button === Qt.RightButton ? root.rightClicked() : root.clicked()
    }
}
