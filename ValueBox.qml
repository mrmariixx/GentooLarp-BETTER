import QtQuick

// A value to type another one over. Enter or leaving takes it, Escape doesn't.
Rectangle {
    id: box
    required property var ui
    property string text
    property bool mono: false
    property bool plain: false          // no box until the pointer is there
    property int align: TextInput.AlignHCenter
    property int size: 13
    property alias maximumLength: input.maximumLength
    signal typed(string text)
    signal nudged(int steps)

    width: 60
    height: 28
    radius: 9
    color: ui.a(ui.text, input.activeFocus ? 0.12 : hover.hovered ? 0.09 : plain ? 0 : 0.05)
    border.width: 1
    border.color: input.activeFocus ? ui.a(ui.accent, 0.7) : "transparent"
    Behavior on color { ColorAnimation { duration: 140 } }
    HoverHandler { id: hover; cursorShape: Qt.IBeamCursor }
    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        horizontalAlignment: box.align
        verticalAlignment: TextInput.AlignVCenter
        text: box.text
        font.family: box.mono ? box.ui.icons : box.ui.font
        font.pixelSize: box.size
        font.weight: Font.DemiBold
        font.features: ({ tnum: 1 })
        color: activeFocus || box.mono ? box.ui.text : box.ui.dim
        selectionColor: box.ui.a(box.ui.accent, 0.5)
        selectByMouse: true
        activeFocusOnTab: true
        clip: true
        function take() {
            const t = text
            text = Qt.binding(() => box.text)
            if (t !== box.text) box.typed(t)
        }
        onActiveFocusChanged: if (activeFocus) selectAll(); else take()
        Keys.onReturnPressed: focus = false
        Keys.onEnterPressed: focus = false
        Keys.onEscapePressed: { text = Qt.binding(() => box.text); focus = false }
        Keys.onUpPressed: { take(); box.nudged(1); selectAll() }
        Keys.onDownPressed: { take(); box.nudged(-1); selectAll() }
    }
}
