import QtQuick
import QtQuick.Effects
import Quickshell.Hyprland

// Workspace lights for the middle of the bar, glowing in the theme's colour.
// Three levels: empty (dim speck), occupied (bright dot in a halo) and current
// (a capsule that glides from workspace to workspace).
Item {
    id: workspaces

    property int count: 9
    readonly property real slot: 30
    readonly property int current: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 0
    readonly property bool onStrip: current >= 1 && current <= count

    readonly property color lit: Theme.colors.textPrimary ?? "#ffffff"
    readonly property color base: Theme.colors.barAccent ?? "#ffffff"
    readonly property color accent: Qt.hsla(base.hslHue, Math.min(1, base.hslSaturation * 1.25), Math.max(base.hslLightness, 0.6), 1)

    implicitWidth: span.value * slot
    Spring { id: span; target: workspaces.count; omega: 15; zeta: 0.85; Component.onCompleted: snap() }
    implicitHeight: 30

    signal clicked()

    Spring {
        id: glide
        target: (Math.max(1, Math.min(workspaces.count, workspaces.current)) - 0.5) * workspaces.slot
        omega: 24
        zeta: 0.74
        Component.onCompleted: snap()
    }

    Repeater {
        model: 10

        Item {
            id: light
            required property int index
            // the last ones come and go with the number of workspaces
            readonly property real there: Math.max(0, here.value)
            Spring { id: here; target: light.index < workspaces.count ? 1 : 0; omega: 16; zeta: 0.7; Component.onCompleted: snap() }
            visible: there > 0.01
            enabled: index < workspaces.count
            opacity: Math.min(1, there)
            scale: there
            readonly property var ws: Hyprland.workspaces.values.find(w => w.id === index + 1)
            readonly property bool busy: ws ? ws.toplevels.values.length > 0 : false
            readonly property bool active: workspaces.current === index + 1
            // 0 = empty, 1 = occupied; the capsule stands in for the current one.
            readonly property real glowing: busy && !active ? 1 : 0

            x: index * workspaces.slot
            width: workspaces.slot
            height: workspaces.height

            // Wide halo
            Rectangle {
                anchors.centerIn: parent
                width: 26
                height: 26
                radius: 13
                color: workspaces.accent
                opacity: 0.6 * light.glowing + (hover.containsMouse ? 0.4 : 0)
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                layer.enabled: true
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 1.0
                    blurMax: 30
                }
            }
            // Tight inner glow
            Rectangle {
                anchors.centerIn: parent
                width: 15
                height: 15
                radius: 7.5
                color: Qt.lighter(workspaces.accent, 1.3)
                opacity: 0.6 * light.glowing
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                layer.enabled: true
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 1.0
                    blurMax: 10
                }
            }

            Rectangle {
                anchors.centerIn: parent
                width: light.busy ? 9 : 5
                height: width
                radius: width / 2
                color: workspaces.lit
                opacity: light.active ? 0 : light.busy ? 0.85 : 0.34
                id: dot
                property real bump: 1
                scale: (hover.containsMouse ? 1.35 : 1) * (hover.pressed ? 0.7 : 1)
                // The pop runs on its own transform so the scale Behavior doesn't smear it
                transform: Scale { origin.x: dot.width / 2; origin.y: dot.height / 2; xScale: dot.bump; yScale: dot.bump }
                Behavior on width { NumberAnimation { duration: 380; easing.type: Easing.OutBack; easing.overshoot: 2.2 } }
                Behavior on opacity { NumberAnimation { duration: 240 } }
                Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack; easing.overshoot: 3 } }
            }

            // Click pop: swell past full size, then settle
            SequentialAnimation {
                id: pop
                NumberAnimation { target: dot; property: "bump"; to: 1.6; duration: 90; easing.type: Easing.OutQuad }
                NumberAnimation { target: dot; property: "bump"; to: 1; duration: 340; easing.type: Easing.OutBack; easing.overshoot: 3 }
            }

            MouseArea {
                id: hover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    pop.restart()
                    if (light.active) capsule.bounce()
                    Hypr.focusWorkspace(light.index + 1)
                    workspaces.clicked()
                }
            }
        }
    }

    // Current workspace: stretches along its direction of travel while it moves.
    Item {
        id: capsule
        readonly property real stretch: Math.min(34, Math.abs(glide.velocity) * 0.04)
        x: glide.value - width / 2
        anchors.verticalCenter: parent.verticalCenter
        width: 26 + stretch
        height: 11
        transformOrigin: Item.Center

        // Squash and spring back, for clicks that land on the current workspace
        function bounce() { squash.restart() }
        SequentialAnimation {
            id: squash
            NumberAnimation { target: capsule; property: "scale"; to: 0.75; duration: 80; easing.type: Easing.OutQuad }
            NumberAnimation { target: capsule; property: "scale"; to: 1; duration: 420; easing.type: Easing.OutBack; easing.overshoot: 4 }
        }
        opacity: workspaces.onStrip ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 240 } }

        // Wide halo
        Rectangle {
            anchors.centerIn: parent
            width: parent.width + 26
            height: 32
            radius: 16
            color: workspaces.accent
            opacity: 0.65
            layer.enabled: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1.0
                blurMax: 36
            }
        }
        // Tight inner glow
        Rectangle {
            anchors.centerIn: parent
            width: parent.width + 8
            height: parent.height + 8
            radius: height / 2
            color: Qt.lighter(workspaces.accent, 1.35)
            opacity: 0.7
            layer.enabled: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1.0
                blurMax: 12
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0; color: Qt.lighter(workspaces.accent, 1.75) }
                GradientStop { position: 1; color: Qt.lighter(workspaces.accent, 1.4) }
            }
        }
    }
}
