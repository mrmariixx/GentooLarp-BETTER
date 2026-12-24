import QtQuick

// A pill to press in the control panels: an icon, a word, or both. `on` fills it.
Item {
    id: button

    property string glyph: ""
    property string text: ""
    property bool on: false
    property bool danger: false
    property bool spinning: false        // busy: the icon turns
    signal clicked()

    implicitWidth: row.implicitWidth + (text === "" ? 18 : 24)
    implicitHeight: 32
    opacity: enabled ? 1 : 0.4
    scale: area.pressed ? 0.93 : 1
    Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 } }
    readonly property color tint: danger ? SettingsUi.danger : SettingsUi.accent

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: button.on ? button.tint : SettingsUi.alpha(button.danger ? button.tint : SettingsUi.text, area.containsMouse ? 0.16 : 0.07)
        Behavior on color { ColorAnimation { duration: 180 } }
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 7
        Text {
            visible: button.glyph !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: button.glyph
            font.family: SettingsUi.iconFont
            font.pixelSize: 15
            color: word.color
            RotationAnimation on rotation { running: button.spinning && button.visible; loops: Animation.Infinite; from: 0; to: 360; duration: 900; alwaysRunToEnd: true }
        }
        Text {
            id: word
            visible: button.text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: button.text
            textFormat: Text.PlainText
            font.family: SettingsUi.font
            font.pixelSize: 12
            font.weight: Font.Medium
            color: button.on ? Theme.colors.darkText ?? "#111111" : button.danger ? button.tint : SettingsUi.text
            Behavior on color { ColorAnimation { duration: 180 } }
        }
    }
    MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: button.clicked() }
}
