import QtQuick

// Brightness on the bar: a dot of light that grows and glows brighter as the
// level rises. Scroll to change it, click for the big one.
Item {
    id: sun

    property int brightness: 0       // percent

    readonly property bool hovered: hover.hovered
    readonly property string hint: brightness + "%"

    signal scrolled(int steps)
    signal clicked()

    implicitWidth: 24
    implicitHeight: 20
    // under the pointer it swells, like the logo
    scale: hovered ? 1.18 : 1
    Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 } }

    Spring {
        id: level
        target: Math.max(0, Math.min(1, sun.brightness / 100))
        omega: 15
        zeta: 0.55
        Component.onCompleted: snap()
    }

    readonly property real shown: level.value
    property real kick: 0
    onBrightnessChanged: if (visible) flash.restart()
    NumberAnimation { id: flash; target: sun; property: "kick"; from: 1; to: 0; duration: 420; easing.type: Easing.OutQuad }
    property real hot: hovered ? 1 : 0
    Behavior on hot { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    // Click pop, same timing as the logo and the volume wave; again when the bar comes back
    property real bump: 1
    property bool popOnReturn: false
    SequentialAnimation {
        id: pop
        NumberAnimation { target: sun; property: "bump"; to: 1.35; duration: 90; easing.type: Easing.OutQuad }
        NumberAnimation { target: sun; property: "bump"; to: 1; duration: 340; easing.type: Easing.OutBack; easing.overshoot: 3 }
    }
    onVisibleChanged: if (visible && popOnReturn) {
        popOnReturn = false
        pop.restart()
    }

    ShaderEffect {
        anchors.centerIn: parent
        width: 44
        height: 44
        scale: sun.bump
        fragmentShader: Qt.resolvedUrl("shaders/glowdot.frag.qsb")
        property real level: sun.shown
        property real kick: sun.kick
        property real hover: sun.hot
        property real size: width
        property real aa: 0.7 / Screen.devicePixelRatio
    }

    HoverHandler { id: hover }
    MouseArea {
        property real travel: 0
        anchors.fill: parent
        anchors.margins: -6
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            sun.popOnReturn = true
            pop.restart()
            sun.clicked()
        }
        onWheel: event => {
            travel += event.angleDelta.y
            const steps = travel > 0 ? Math.floor(travel / 120) : Math.ceil(travel / 120)
            travel -= steps * 120
            if (steps) sun.scrolled(steps)
        }
    }
}
