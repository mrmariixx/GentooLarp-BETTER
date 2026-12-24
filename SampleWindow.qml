import QtQuick
import Quickshell

// Something to try the window settings on where no terminal is installed yet: a real window
// with a clock, this computer or the theme's colours in it. Used by setup.qml.
FloatingWindow {
    id: win

    property int kind: 0
    property var facts: []              // [[name, value], …]
    readonly property var t: Theme.colors
    readonly property string mono: "JetBrainsMono Nerd Font"

    title: [Lang.t("Clock"), Lang.t("This computer"), Lang.t("Colours")][kind % 3]
    implicitWidth: 560
    implicitHeight: 380
    color: Qt.alpha(Qt.darker(t.bgDark ?? "#202020", 2.6), 0.72)

    SystemClock { id: clock; precision: SystemClock.Seconds }

    Item {
        id: room
        anchors.fill: parent
        anchors.margins: 26
        clip: true

        Column {
            visible: win.kind % 3 === 0
            anchors.centerIn: parent
            spacing: 2
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatTime(clock.date, "hh:mm")
                font { family: win.mono; pixelSize: Math.max(30, Math.min(room.width / 4, room.height / 2, 120)); weight: Font.Medium }
                color: win.t.textPrimary ?? "white"
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Lang.date(clock.date, "dddd d MMMM")
                font { family: win.mono; pixelSize: 15 }
                color: win.t.textSecondary ?? "white"
            }
        }

        Column {
            visible: win.kind % 3 === 1
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            spacing: 11
            Repeater {
                model: win.facts
                Row {
                    id: fact
                    required property var modelData
                    spacing: 14
                    Text { width: 100; text: fact.modelData[0]; font { family: win.mono; pixelSize: 14; weight: Font.DemiBold } color: win.t.skyBlue ?? "white" }
                    Text { width: Math.max(0, room.width - 114); elide: Text.ElideRight; text: fact.modelData[1]; font { family: win.mono; pixelSize: 14 } color: win.t.fg ?? "white" }
                }
            }
        }

        Grid {
            id: swatches
            visible: win.kind % 3 === 2
            anchors.centerIn: parent
            columns: 8
            spacing: 8
            readonly property real side: Math.max(10, Math.min((room.width - 7 * spacing) / 8, (room.height - spacing) / 2, 56))
            Repeater {
                model: win.t.terminalPalette ?? []
                Rectangle { required property var modelData; width: swatches.side; height: width; radius: width * 0.28; color: modelData }
            }
        }
    }
}
