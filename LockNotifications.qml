import QtQuick
import Quickshell.Widgets

// The bar's notification history, under the lock screen's pill. Its header is
// a strip with the count, the media controller (LockMedia) and a trash button;
// with no notifications the media player has the strip to itself, full size.
// Two or more fold into a stack; click the top card (again to fold) or scroll
// down on it to fan them out into a list that scrolls. Swipe a card sideways
// (or press its ×) to dismiss it for good, in the bar's history too.
Item {
    id: notes

    required property var context
    property color textColor: "white"
    property color accent: "white"
    property color failColor: "red"
    property string fontFamily: ""
    property date now: new Date()
    property real reveal: 1         // the surface's entrance, 0 → 1

    readonly property real columnWidth: 440
    readonly property real columnX: (width - columnWidth) / 2
    readonly property real cardHeight: 78
    readonly property real gap: 10
    // The header strip: bell · media · trash
    // With no notifications the media pill has the strip to itself and grows
    // back into the full-size player; a notification shrinks it again. Like the
    // bar's morph, width and height ride their own springs (it stretches out,
    // then fills in), overshooting a little on the way out and settling
    // straight back; and like the workspace capsule it thins while it moves fast.
    readonly property real pillHeight: 36
    readonly property bool roomy: count === 0
    readonly property real stripHeight: Math.max(pillHeight, mediaHeight.value)
    readonly property real squash: Math.min(10, Math.abs(mediaWidth.velocity) * 0.008)
    readonly property real headerHeight: stripHeight + 14
    readonly property real sideWidth: Math.max(48, tally.implicitWidth + 22)
    readonly property int count: context.cards.count
    readonly property bool canStack: count > 1

    property bool expanded: false
    property bool clearing: false

    readonly property real listHeight: Math.max(0, count * (cardHeight + gap) - gap)
    readonly property real maxScroll: Math.max(0, listHeight - viewport.height)

    onCountChanged: {
        if (count > 0) tallied = count
        if (count < 2) expanded = false
        if (count === 0) clearing = false
    }
    onExpandedChanged: if (!expanded) scroll.target = 0
    onMaxScrollChanged: scroll.target = Math.min(scroll.target, maxScroll)

    function scrollTo(position) {
        scroll.target = Math.max(0, Math.min(maxScroll, position))
    }
    // No pictures from a message, which would be fetched from the web. What is left can
    // form a new tag ("<im<img>g src=…"), hence the loop.
    function plain(body) {
        var out = body, last
        do { last = out; out = out.replace(/<[\s\x85]*img[^>]*>?/gi, "") } while (out !== last)
        return out
    }
    function age(time) {
        const minutes = Math.floor((now.getTime() - time) / 60000)
        return minutes < 1 ? "now" : minutes < 60 ? minutes + "m" : Math.floor(minutes / 60) + "h"
    }

    Spring { id: fan; target: notes.expanded ? 1 : 0; omega: 12; zeta: 0.8 }
    Spring { id: scroll; target: 0; omega: 22; zeta: 1 }
    // The bell and the trash pop in, and duck out quicker
    Spring { id: present; target: notes.count > 0 ? 1 : 0; omega: notes.count > 0 ? 17 : 24; zeta: notes.count > 0 ? 0.55 : 1 }
    Spring {
        id: mediaWidth
        target: notes.roomy ? notes.columnWidth : notes.columnWidth - 2 * (notes.sideWidth + notes.gap)
        omega: notes.roomy ? 15 : 17
        zeta: notes.roomy ? 0.68 : 0.9
    }
    Spring {
        id: mediaHeight
        target: notes.roomy ? 88 : notes.pillHeight
        omega: notes.roomy ? 12 : 20
        zeta: notes.roomy ? 0.72 : 0.92
    }
    Component.onCompleted: {
        mediaWidth.snap()
        mediaHeight.snap()
    }
    // The bell keeps showing the last count while it fades out, not "0".
    property int tallied: 0

    opacity: reveal

    // ---- Header: a bell with the count, the media pill, and the trash. The top
    // card opens and folds the list.
    Item {
        x: notes.columnX
        width: notes.columnWidth
        height: notes.stripHeight
        // (Not media.visible: a child reads invisible while this is hidden, so it could never show.)
        visible: present.value > 0.01 || media.opacity > 0.01

        // Bell and count, in the same glass as the buttons. Both sides are as
        // wide as the wider of the two, so the media pill sits centred.
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: notes.sideWidth
            height: notes.pillHeight
            radius: height / 2
            color: Qt.rgba(0, 0, 0, 0.28)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.1)
            opacity: Math.max(0, Math.min(1, present.value))
            scale: 0.5 + 0.5 * present.value
            visible: opacity > 0.01

            Row {
                id: tally
                anchors.centerIn: parent
                spacing: 5

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: String.fromCodePoint(0xF009A)     // bell
                    color: notes.textColor
                    font.family: notes.fontFamily
                    font.pixelSize: 13
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: notes.tallied
                    color: notes.textColor
                    font.family: notes.fontFamily
                    font.pixelSize: 12
                    font.bold: true
                }
            }
        }

        LockMedia {
            id: media
            anchors.centerIn: parent
            width: mediaWidth.value
            height: mediaHeight.value - notes.squash
            big: notes.roomy
            z: 1        // over the bell and the trash as it grows across them
            context: notes.context
            textColor: notes.textColor
            accent: notes.accent
            fontFamily: notes.fontFamily
        }

        Rectangle {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: notes.sideWidth
            height: notes.pillHeight
            radius: height / 2
            color: Qt.rgba(0, 0, 0, 0.28)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.1)
            opacity: Math.max(0, Math.min(1, present.value))
            scale: 0.5 + 0.5 * present.value
            visible: opacity > 0.01

            Rectangle {
                anchors.fill: parent
                anchors.margins: 3
                radius: height / 2
                color: Qt.alpha(notes.failColor, clearArea.containsMouse ? 0.22 : 0)
                Behavior on color { ColorAnimation { duration: 160 } }
            }
            Text {
                anchors.centerIn: parent
                text: String.fromCodePoint(0xF0A7A)     // trash
                color: clearArea.containsMouse ? notes.failColor : notes.textColor
                font.family: notes.fontFamily
                font.pixelSize: 14
                scale: clearArea.pressed ? 0.88 : 1
                Behavior on color { ColorAnimation { duration: 160 } }
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            }
            MouseArea {
                id: clearArea
                anchors.fill: parent
                enabled: present.value > 0.5
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: notes.clearing = true
            }
        }
    }

    // ---- Cards. The viewport spans the whole width so a swiped card is not
    // cut off at the column's edge, only at the top and bottom.
    Item {
        id: viewport
        y: notes.headerHeight
        width: notes.width
        height: Math.max(0, notes.height - notes.headerHeight)
        clip: true

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const dy = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y * 0.7
                // Scrolling only scrolls; folding is the top card's job.
                if (!notes.expanded) {
                    if (dy < 0 && notes.canStack) notes.expanded = true
                } else {
                    notes.scrollTo(scroll.target - dy)
                }
            }
        }
        DragHandler {
            id: pan
            target: null
            xAxis.enabled: false
            enabled: notes.expanded
            property real from: 0
            onActiveChanged: if (active) from = scroll.target
            onTranslationChanged: if (active) notes.scrollTo(from - translation.y)
        }

        Repeater {
            model: notes.context.cards

            Item {
                id: card
                required property int index
                required property int nid
                required property string summary
                required property string body
                required property string picture
                required property bool critical
                required property double time

                // `slot` follows the index smoothly, so cards glide when one
                // above them arrives or leaves.
                Spring { id: slot; target: card.index; value: card.index; omega: 15; zeta: 0.85 }
                Spring { id: arrive; target: 1; omega: 13; zeta: 0.68 }
                Spring { id: slide; target: 0; omega: 15; zeta: 0.9 }

                readonly property real depth: Math.min(slot.value, 2)
                readonly property real stackY: depth * 13
                readonly property real stackScale: 1 - 0.05 * depth
                readonly property real stackOpacity: slot.value < 2 ? 1 - 0.3 * slot.value
                                                                    : 0.4 * Math.max(0, Math.min(1, 3 - slot.value))
                readonly property real listY: slot.value * (notes.cardHeight + notes.gap) - scroll.value
                // Cards tucked behind the top one show only their edge.
                readonly property real contentOpacity: 1 - Math.min(1, slot.value) * (1 - fan.value)
                readonly property bool interactive: notes.expanded || index === 0
                readonly property real offset: swipe.active ? swipe.translation.x : slide.value
                // Fade out at the top and bottom of the scrolling list instead of being cut.
                readonly property real edgeFade: Math.max(0, Math.min(1,
                    (y + height * 0.6) / (height * 0.6),
                    (viewport.height - y - height * 0.4) / (height * 0.6)))
                property bool gone: false
                property bool sent: false

                function fling(direction) {
                    if (gone) return
                    gone = true
                    slide.value = offset
                    slide.target = direction * (notes.columnWidth + 160)
                }
                onOffsetChanged: {
                    if (gone && !sent && Math.abs(offset) > notes.columnWidth) {
                        sent = true
                        notes.context.dismiss(nid)
                    }
                }

                // Clear sweeps them out one after another.
                Timer {
                    running: notes.clearing && !card.gone
                    interval: 20 + Math.min(card.index, 8) * 55
                    onTriggered: card.fling(1)
                }

                x: notes.columnX + offset
                y: card.stackY + (card.listY - card.stackY) * fan.value
                z: -index
                width: notes.columnWidth
                height: notes.cardHeight
                scale: (card.stackScale + (1 - card.stackScale) * fan.value) * (0.9 + 0.1 * arrive.value)
                opacity: Math.max(0, Math.min(1, arrive.value))
                         * (card.stackOpacity + (1 - card.stackOpacity) * fan.value)
                         * (1 - Math.min(1, Math.abs(offset) / (notes.columnWidth * 0.9)))
                         * card.edgeFade
                visible: opacity > 0.01

                HoverHandler { id: hover; enabled: card.interactive }
                // The top card opens the stack into a list and folds it back.
                TapHandler {
                    enabled: card.index === 0 && notes.canStack
                    onTapped: notes.expanded = !notes.expanded
                }
                DragHandler {
                    id: swipe
                    target: null
                    yAxis.enabled: false
                    enabled: card.interactive && !card.gone
                    onActiveChanged: {
                        if (active) return
                        const dx = translation.x
                        const speed = centroid.velocity.x
                        if (Math.abs(dx) > 120 || Math.abs(speed) > 900) {
                            card.fling(Math.sign(Math.abs(speed) > 900 ? speed : dx))
                        } else {
                            slide.value = dx
                            slide.velocity = speed
                            slide.target = 0
                        }
                    }
                }

                Rectangle {
                    // Tucked behind the top card only the bottom edge is drawn,
                    // so it does not show through the card in front.
                    readonly property real tuck: Math.min(1, slot.value) * (1 - fan.value)
                    y: (parent.height - 30) * tuck
                    width: parent.width
                    height: parent.height - y
                    radius: 20
                    color: Qt.rgba(0, 0, 0, hover.hovered ? 0.34 : 0.28)
                    border.width: 1
                    border.color: card.critical ? Qt.alpha(notes.failColor, 0.75) : Qt.rgba(1, 1, 1, 0.1)
                    Behavior on color { ColorAnimation { duration: 160 } }
                }

                ClippingRectangle {
                    id: icon
                    x: 16
                    anchors.verticalCenter: parent.verticalCenter
                    width: 38
                    height: 38
                    radius: 11
                    color: Qt.alpha(notes.accent, 0.22)
                    opacity: card.contentOpacity

                    Text {
                        anchors.centerIn: parent
                        visible: picture.status !== Image.Ready
                        text: String.fromCodePoint(0xF009A)     // bell
                        color: notes.textColor
                        opacity: 0.8
                        font.family: notes.fontFamily
                        font.pixelSize: 18
                    }
                    Image {
                        id: picture
                        anchors.fill: parent
                        visible: status === Image.Ready
                        source: card.picture
                        sourceSize.width: 96
                        sourceSize.height: 96
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                }

                Column {
                    anchors.left: icon.right
                    anchors.leftMargin: 14
                    anchors.right: parent.right
                    anchors.rightMargin: 40
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    opacity: card.contentOpacity

                    Row {
                        width: parent.width
                        spacing: 8
                        Text {
                            id: title
                            width: Math.min(implicitWidth, parent.width - stamp.implicitWidth - 8)
                            text: card.summary
                            textFormat: Text.PlainText
                            color: notes.textColor
                            font.pixelSize: 13
                            font.bold: true
                            elide: Text.ElideRight
                        }
                        Text {
                            id: stamp
                            anchors.baseline: title.baseline
                            text: notes.age(card.time)
                            color: notes.textColor
                            opacity: 0.5
                            font.pixelSize: 10
                        }
                    }
                    Text {
                        width: parent.width
                        visible: text !== ""
                        text: notes.plain(card.body)
                        textFormat: Text.StyledText
                        color: notes.textColor
                        opacity: 0.68
                        font.pixelSize: 11
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }

                // ×: shows on hover
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: String.fromCodePoint(0xF0156)
                    color: notes.textColor
                    font.family: notes.fontFamily
                    font.pixelSize: 14
                    opacity: (closeArea.containsMouse ? 1 : hover.hovered ? 0.5 : 0) * card.contentOpacity
                    Behavior on opacity { NumberAnimation { duration: 150 } }

                    MouseArea {
                        id: closeArea
                        anchors.fill: parent
                        anchors.margins: -10
                        enabled: card.interactive
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: card.fling(1)
                    }
                }
            }
        }
    }
}
