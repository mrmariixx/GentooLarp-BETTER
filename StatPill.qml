import QtQuick
import QtQuick.Effects

// Glowing pill for a reading on the bar (RAM, CPU, temperature).
Item {
    id: pill

    property string text: ""
    property string hint: ""             // shown in the bar's tooltip
    property color color: "white"
    property color glow: color
    property real glowOpacity: Theme.colors.barGlowOpacity ?? 0.6
    property real bodyOpacity: 1
    property bool fades: true            // off when the colour given already moves smoothly
    property Component filling: null     // drawn on the body, under the text
    readonly property alias shade: body.color
    readonly property alias hovered: hover.hovered

    implicitWidth: 80
    implicitHeight: 20
    // under the pointer it swells, like the logo
    scale: hovered ? 1.1 : 1
    Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 } }

    Rectangle {
        anchors.centerIn: parent
        width: 88
        height: 26
        radius: 13
        color: pill.glow
        opacity: pill.glowOpacity
        Behavior on color { enabled: pill.fades; ColorAnimation { duration: 500 } }
        layer.enabled: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: 1.0
            blurMax: 24
        }
    }
    Rectangle {
        anchors.centerIn: parent
        width: 76
        height: 20
        radius: 10
        color: "transparent"
        Rectangle {
            id: body
            anchors.fill: parent
            radius: parent.radius
            color: pill.color
            opacity: pill.bodyOpacity
            Behavior on color { enabled: pill.fades; ColorAnimation { duration: 500 } }
        }
        Loader { anchors.fill: parent; sourceComponent: pill.filling }

        Text {
            anchors.centerIn: parent
            text: pill.text
            color: Theme.colors.darkText ?? "#111111"
            font.pixelSize: 11
            font.bold: true
        }
    }
    HoverHandler { id: hover }
}
