import QtQuick

// One-line notification the bar shrinks into when something arrives.
Item {
    id: toast

    property string fontFamily: ""
    property string summary: ""
    property string body: ""
    property bool critical: false
    readonly property bool hovered: hover.containsMouse || closeArea.containsMouse

    signal opened()     // clicked: open the notification center
    signal closed()     // × clicked

    readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"

    implicitWidth: Math.min(660, Math.max(280, 50 + summaryText.implicitWidth
                                               + (body !== "" ? 12 + bodyText.implicitWidth : 0) + 50))
    implicitHeight: 44

    // `swap` slides the old text out before the new one comes in, for a
    // notification that lands while another is still showing.
    function show(newSummary, newBody, isCritical, swap) {
        const plain = text => text.replace(/<[^>]*>/g, "").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"')
                                  .replace(/&(apos|#39);/g, "'").replace(/&amp;/g, "&").replace(/\s+/g, " ").trim()
        pending = { summary: newSummary.replace(/\s+/g, " ").trim(), body: plain(newBody), critical: isCritical }
        if (swap) {
            change.restart()
        } else {
            change.stop()
            apply()
            content.opacity = 1
            content.y = 0
        }
    }
    function apply() {
        summary = pending.summary
        body = pending.body
        critical = pending.critical
    }
    property var pending: ({})

    SequentialAnimation {
        id: change
        ParallelAnimation {
            NumberAnimation { target: content; property: "opacity"; to: 0; duration: 110; easing.type: Easing.InCubic }
            NumberAnimation { target: content; property: "y"; to: -10; duration: 110; easing.type: Easing.InCubic }
        }
        ScriptAction { script: { toast.apply(); content.y = 12 } }
        ParallelAnimation {
            NumberAnimation { target: content; property: "opacity"; to: 1; duration: 240; easing.type: Easing.OutCubic }
            NumberAnimation { target: content; property: "y"; to: 0; duration: 240; easing.type: Easing.OutCubic }
        }
    }

    MouseArea {
        id: hover
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: toast.opened()
    }

    Item {
        id: content
        width: parent.width
        height: parent.height

        Text {
            id: bell
            x: 20
            anchors.verticalCenter: parent.verticalCenter
            text: ""
            font.family: toast.fontFamily
            font.pixelSize: 13
            color: toast.critical ? (Theme.colors.critRed ?? "#ff5555") : toast.textColor
        }
        Text {
            id: summaryText
            anchors.left: bell.right
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - 100)
            text: toast.summary
            textFormat: Text.PlainText
            color: toast.textColor
            font.pixelSize: 13
            font.bold: true
            elide: Text.ElideRight
        }
        Text {
            id: bodyText
            anchors.left: summaryText.right
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.rightMargin: 46
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: 1
            text: toast.body
            textFormat: Text.PlainText
            color: toast.textColor
            opacity: 0.62
            font.pixelSize: 11
            elide: Text.ElideRight
        }
    }

    Text {
        anchors.right: parent.right
        anchors.rightMargin: 20
        anchors.verticalCenter: parent.verticalCenter
        text: ""
        font.family: toast.fontFamily
        font.pixelSize: 11
        color: toast.textColor
        opacity: closeArea.containsMouse ? 1 : 0.5
        Behavior on opacity { NumberAnimation { duration: 150 } }

        MouseArea {
            id: closeArea
            anchors.fill: parent
            anchors.margins: -10
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: toast.closed()
        }
    }
}
