import QtQuick
import QtQuick.Effects

// Pill the screenshot editor shrinks into once the shot is copied or saved:
// the picture pops in as a thumbnail and a glowing check draws itself.
Item {
    id: done

    property string fontFamily: ""
    property string kind: "copy"         // copy or save
    property string path: ""
    property int phase: 0                // 0 working, 1 done, 2 failed

    signal clicked()

    readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"
    readonly property color good: Theme.colors.goodGreen ?? "#00d916"
    readonly property color bad: Theme.colors.critRed ?? "#d60404"
    readonly property color tint: phase === 2 ? bad : good
    readonly property real thumbWidth: thumb.status === Image.Ready ? Math.min(64, 28 * thumb.implicitWidth / Math.max(1, thumb.implicitHeight)) : 0

    implicitWidth: 18 + thumbSlot.width + 34 + Math.max(label.implicitWidth, detail.visible ? detail.implicitWidth : 0) + 24
    implicitHeight: 44

    function start(newKind) {
        kind = newKind
        path = ""
        phase = 0
        pop.stop()
        thumb.scale = 0.4
        check.reveal = 0
        halo.opacity = 0
    }
    function finish(ok, file) {
        path = ok ? file : ""
        phase = ok ? 1 : 2
        pop.restart()
    }

    ParallelAnimation {
        id: pop
        SequentialAnimation {
            NumberAnimation { target: thumb; property: "scale"; to: 1.18; duration: 120; easing.type: Easing.OutQuad }
            NumberAnimation { target: thumb; property: "scale"; to: 1; duration: 360; easing.type: Easing.OutBack; easing.overshoot: 3 }
        }
        SequentialAnimation {
            PauseAnimation { duration: 90 }
            NumberAnimation { target: check; property: "reveal"; to: 1; duration: 300; easing.type: Easing.OutCubic }
        }
        SequentialAnimation {
            NumberAnimation { target: halo; property: "opacity"; to: 0.9; duration: 160; easing.type: Easing.OutQuad }
            NumberAnimation { target: halo; property: "opacity"; to: 0.35; duration: 700; easing.type: Easing.OutCubic }
        }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: done.clicked()
    }

    Item {
        id: thumbSlot
        x: 18
        anchors.verticalCenter: parent.verticalCenter
        width: done.thumbWidth
        height: 28
        Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

        Image {
            id: thumb
            anchors.centerIn: parent
            width: done.thumbWidth
            height: 28
            source: done.path !== "" ? "file://" + done.path : ""
            cache: false
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            sourceSize.height: 84
            smooth: true
            scale: 0.4
        }
        Rectangle {
            anchors.fill: thumb
            scale: thumb.scale
            visible: thumb.status === Image.Ready
            color: "transparent"
            radius: 3
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.3)
        }
    }

    Item {
        id: badge
        anchors.left: thumbSlot.right
        anchors.leftMargin: done.thumbWidth > 0 ? 12 : 0
        anchors.verticalCenter: parent.verticalCenter
        width: 22
        height: 22

        Rectangle {
            id: halo
            anchors.centerIn: parent
            width: 34
            height: 34
            radius: 17
            color: done.tint
            opacity: 0
            layer.enabled: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1.0
                blurMax: 24
            }
        }
        // Working: a dot breathing until the file is written
        Rectangle {
            anchors.centerIn: parent
            width: 8
            height: 8
            radius: 4
            color: done.textColor
            visible: done.phase === 0
            SequentialAnimation on opacity {
                running: done.phase === 0 && done.visible
                loops: Animation.Infinite
                NumberAnimation { to: 0.25; duration: 420; easing.type: Easing.InOutSine }
                NumberAnimation { to: 1; duration: 420; easing.type: Easing.InOutSine }
            }
        }
        // The check (or cross) wipes in from the left
        Item {
            id: check
            property real reveal: 0
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width * reveal
            height: parent.height
            clip: true
            visible: done.phase !== 0
            Text {
                width: badge.width
                height: badge.height
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: done.phase === 2 ? "\u{F0156}" : "\u{F012C}"
                font.family: done.fontFamily
                font.pixelSize: 18
                color: done.textColor
            }
        }
    }

    Text {
        id: label
        textFormat: Text.PlainText
        anchors.left: badge.right
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: detail.visible ? -7 : 0
        text: done.phase === 2 ? (done.kind === "save" ? "Couldn't save" : "Couldn't copy")
            : done.kind === "save" ? (done.phase === 1 ? "Saved" : "Saving…")
            : (done.phase === 1 ? "Copied" : "Copying…")
        color: done.textColor
        font.pixelSize: 13
        font.bold: true
        Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
    }
    Text {
        id: detail
        textFormat: Text.PlainText
        anchors.left: label.left
        anchors.top: label.bottom
        anchors.topMargin: 1
        visible: done.kind === "save" && done.phase === 1
        text: done.path.substring(done.path.lastIndexOf("/") + 1)
        color: done.textColor
        opacity: 0.6
        font.pixelSize: 10
    }
}
