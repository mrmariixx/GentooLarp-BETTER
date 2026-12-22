import QtQuick
import QtQuick.Layouts

// A part of the bar that can be switched on and off: it grows into its place in the row
// and shrinks out of it, and the parts next to it slide along.
Item {
    id: reveal

    property bool shown: true
    property real gap: 6                 // the row's spacing, which goes too
    property alias leftPadding: row.leftPadding
    default property alias inside: row.data
    readonly property real amount: Math.max(0, grow.value)

    visible: amount > 0.002
    implicitWidth: row.implicitWidth * amount
    implicitHeight: row.implicitHeight
    opacity: Math.min(1, Math.max(0, amount * 1.5 - 0.5))
    Layout.alignment: Qt.AlignVCenter
    Layout.rightMargin: -gap * (1 - Math.min(1, amount))

    Spring { id: grow; omega: 15; zeta: 0.78; target: reveal.shown ? 1 : 0; Component.onCompleted: snap() }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: reveal.gap
        scale: reveal.amount
    }
}
