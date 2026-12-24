import QtQuick
import Quickshell

// Notification history shown inside the morphed bar.
Item {
    id: center

    property var history            // ListModel, newest first
    property date now               // ticks so the "5m" labels stay current
    property bool dnd: false
    property real reveal: 1
    property string fontFamily: ""
    property var store: null        // CalendarStore, for the Calendar tab
    property int tab: 0             // 0 = notifications, 1 = marked days
    property bool clearArmed: false // "Unmark all" waiting for its second click

    signal dndToggled()
    signal cleared()
    signal dismissed(int nid)
    signal activated(int nid)
    signal invoked(int nid, string identifier)
    signal eventActivated(string key)
    signal marksCleared()

    readonly property real maxListHeight: 384
    readonly property int eventCount: store ? store.sortedEvents.length : 0
    readonly property int activeCount: tab === 0 ? history.count : eventCount
    readonly property real activeHeight: tab === 0 ? list.contentHeight : eventsList.contentHeight
    readonly property date todayStart: new Date(now.getFullYear(), now.getMonth(), now.getDate())

    readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"
    readonly property color base: Theme.colors.barAccent ?? "#ffffff"
    readonly property color accent: Qt.hsla(base.hslHue, base.hslSaturation, Math.max(base.hslLightness, 0.55), 1)
    readonly property color red: Theme.colors.critRed ?? "#ff5555"
    readonly property color darkText: Theme.colors.darkText ?? "#111111"

    implicitWidth: 440
    implicitHeight: 66 + (activeCount ? Math.min(activeHeight, maxListHeight) : 70) + 22

    function isToday(d) {
        return d.getFullYear() === now.getFullYear() && d.getMonth() === now.getMonth() && d.getDate() === now.getDate()
    }
    function showTab(index) {
        tab = index
    }
    onTabChanged: clearArmed = false

    function age(time) {
        const minutes = Math.floor((now.getTime() - time) / 60000)
        if (minutes < 1) return Lang.t("just now")
        if (minutes < 60) return minutes + "m"
        if (minutes < 24 * 60) return Math.floor(minutes / 60) + "h"
        return Lang.date(new Date(time), "dd MMM")
    }

    // Tabs: notification history, or the marked days from the calendar.
    component Tab: Item {
        id: tabItem
        property string label
        property bool active
        signal clicked()

        width: tabLabel.implicitWidth
        height: 30

        Text {
            id: tabLabel
            anchors.verticalCenter: parent.verticalCenter
            text: tabItem.label
            color: center.textColor
            opacity: tabItem.active ? 1 : tabArea.containsMouse ? 0.72 : 0.5
            font.pixelSize: 15
            font.weight: tabItem.active ? Font.DemiBold : Font.Normal
            Behavior on opacity { NumberAnimation { duration: 180 } }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            width: tabLabel.implicitWidth
            height: 2
            radius: 1
            color: center.accent
            opacity: tabItem.active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
        }
        MouseArea {
            id: tabArea
            anchors.fill: parent
            anchors.margins: -6
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tabItem.clicked()
        }
    }

    Row {
        x: 22
        y: 18
        spacing: 18

        Tab {
            label: Lang.t("Notifications")
            active: center.tab === 0
            onClicked: center.tab = 0
        }
        Tab {
            label: Lang.t("Calendar")
            active: center.tab === 1
            onClicked: center.tab = 1
        }
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: 24
        y: 21
        spacing: 8
        visible: center.tab === 0

        // Do not disturb
        Rectangle {
            width: 30
            height: 30
            radius: 15
            color: Qt.alpha(center.dnd ? center.red : center.accent, dndArea.containsMouse ? 0.5 : 0.32)
            border.width: 1
            border.color: Qt.alpha(center.dnd ? center.red : center.accent, 0.7)
            scale: dndArea.pressed ? 0.9 : 1
            Behavior on color { ColorAnimation { duration: 220 } }
            Behavior on border.color { ColorAnimation { duration: 220 } }
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

            Text {
                anchors.centerIn: parent
                text: center.dnd ? "" : ""
                font.family: center.fontFamily
                font.pixelSize: 12
                color: center.textColor
            }
            MouseArea {
                id: dndArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: center.dndToggled()
            }
        }

        Rectangle {
            width: clearLabel.implicitWidth + 26
            height: 30
            radius: 15
            color: Qt.alpha(center.red, clearArea.containsMouse ? 0.5 : 0.3)
            border.width: 1
            border.color: Qt.alpha(center.red, 0.6)
            opacity: list.count ? 1 : 0.35
            scale: clearArea.pressed ? 0.94 : 1
            Behavior on color { ColorAnimation { duration: 180 } }
            Behavior on opacity { NumberAnimation { duration: 220 } }
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

            Text {
                id: clearLabel
                anchors.centerIn: parent
                text: Lang.t("Clear all")
                color: center.textColor
                font.pixelSize: 11
            }
            MouseArea {
                id: clearArea
                anchors.fill: parent
                enabled: list.count > 0
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: center.cleared()
            }
        }
    }

    // Calendar tab: the count and an armed "Unmark all", on the right where the
    // notification controls sit on the other tab.
    Row {
        anchors.right: parent.right
        anchors.rightMargin: 24
        y: 21
        spacing: 12
        visible: center.tab === 1 && center.eventCount > 0

        Rectangle {
            id: clearMarks
            anchors.verticalCenter: parent.verticalCenter
            width: clearMarksLabel.implicitWidth + 24
            height: 30
            radius: 15
            color: Qt.alpha(center.red, center.clearArmed ? 0.5 : clearMarksArea.containsMouse ? 0.38 : 0.2)
            border.width: 1
            border.color: Qt.alpha(center.red, center.clearArmed ? 0.9 : 0.5)
            scale: clearMarksArea.pressed ? 0.94 : 1
            Behavior on color { ColorAnimation { duration: 160 } }
            Behavior on border.color { ColorAnimation { duration: 160 } }
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

            Text {
                id: clearMarksLabel
                anchors.centerIn: parent
                text: center.clearArmed ? Lang.t("Unmark all?") : Lang.t("Unmark all")
                color: center.textColor
                font.pixelSize: 11
                font.bold: center.clearArmed
            }
            MouseArea {
                id: clearMarksArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (!center.clearArmed) {
                        center.clearArmed = true
                        clearMarksTimer.restart()
                    } else {
                        center.clearArmed = false
                        center.marksCleared()
                    }
                }
            }
        }
    }
    Timer {
        id: clearMarksTimer
        interval: 3200
        onTriggered: center.clearArmed = false
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: list.y + 22
        text: center.dnd ? Lang.t("Do not disturb") : Lang.t("Nothing new")
        color: center.textColor
        font.pixelSize: 12
        opacity: center.tab === 0 && list.count === 0 ? 0.5 : 0
        Behavior on opacity { NumberAnimation { duration: 250 } }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: list.y + 22
        text: Lang.t("No marked days")
        color: center.textColor
        font.pixelSize: 12
        opacity: center.tab === 1 && center.eventCount === 0 ? 0.5 : 0
        Behavior on opacity { NumberAnimation { duration: 250 } }
    }

    ListView {
        id: list
        x: 22
        y: 66
        width: parent.width - 44
        height: Math.min(contentHeight, center.maxListHeight)
        clip: true
        spacing: 8
        boundsBehavior: Flickable.StopAtBounds
        model: center.history
        opacity: center.tab === 0 ? 1 : 0
        enabled: center.tab === 0
        Behavior on opacity { NumberAnimation { duration: 200 } }

        add: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 260; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.9; to: 1; duration: 320; easing.type: Easing.OutBack }
        }
        remove: Transition {
            NumberAnimation { property: "opacity"; to: 0; duration: 200; easing.type: Easing.OutCubic }
            NumberAnimation { property: "x"; to: 60; duration: 220; easing.type: Easing.InCubic }
        }
        displaced: Transition {
            NumberAnimation { properties: "x,y"; duration: 320; easing.type: Easing.OutCubic }
            NumberAnimation { property: "opacity"; to: 1; duration: 200 }
            NumberAnimation { property: "scale"; to: 1; duration: 200 }
        }

        delegate: Item {
            id: row
            required property int index
            required property int nid
            required property string summary
            required property string body
            required property string picture
            required property bool critical
            required property double time
            required property string actions
            readonly property var buttons: JSON.parse(actions || "[]")

            // Cards drop in one after another as the panel opens.
            readonly property real appear: Math.max(0, Math.min(1, (center.reveal - 0.35 - Math.min(index, 5) * 0.06) / 0.4))

            width: list.width
            height: card.height

            Rectangle {
                id: card
                width: parent.width
                height: Math.max(52, texts.implicitHeight + 24)
                radius: 18
                opacity: row.appear
                scale: 0.92 + 0.08 * row.appear
                color: Qt.rgba(0, 0, 0, cardArea.containsMouse ? 0.3 : 0.2)
                border.width: 1
                border.color: row.critical ? Qt.alpha(center.red, 0.7) : Qt.rgba(1, 1, 1, 0.1)
                Behavior on color { ColorAnimation { duration: 160 } }

                MouseArea {
                    id: cardArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: center.activated(row.nid)
                }

                Image {
                    id: picture
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: 30
                    height: 30
                    visible: row.picture !== ""
                    source: row.picture
                    sourceSize.width: 96
                    sourceSize.height: 96
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }

                Column {
                    id: texts
                    anchors.left: parent.left
                    anchors.leftMargin: picture.visible ? 56 : 18
                    anchors.right: parent.right
                    anchors.rightMargin: 38
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3

                    Row {
                        width: parent.width
                        spacing: 8
                        Text {
                            width: Math.min(implicitWidth, parent.width - stamp.implicitWidth - 8)
                            text: row.summary
                            textFormat: Text.PlainText
                            color: center.textColor
                            font.pixelSize: 13
                            font.bold: true
                            elide: Text.ElideRight
                        }
                        Text {
                            id: stamp
                            anchors.baseline: parent.children[0].baseline
                            text: center.age(row.time)
                            color: center.textColor
                            opacity: 0.5
                            font.pixelSize: 10
                        }
                    }
                    Text {
                        width: parent.width
                        visible: text !== ""
                        // Pictures are left out: a notification must not make the bar load files or URLs.
                        // The second replace is for what is left: "<im<img>g", "<img" without an end
                        text: row.body.replace(/<[\s\x85]*img\b[^>]*>/gi, "").replace(/<(?=[\s\x85]*img)/gi, "&lt;")
                        textFormat: Text.StyledText
                        color: center.textColor
                        opacity: 0.68
                        font.pixelSize: 11
                        wrapMode: Text.Wrap
                        maximumLineCount: 4
                        elide: Text.ElideRight
                    }
                    // The app's own buttons
                    Row {
                        id: chips
                        width: parent.width
                        // Fixed, since the list measures a card before a row of buttons has its size
                        height: 29
                        visible: row.buttons.length > 0
                        topPadding: 5
                        spacing: 6
                        Repeater {
                            model: row.buttons.slice(0, 3)
                            Rectangle {
                                id: chip
                                required property var modelData
                                width: Math.min(chipLabel.implicitWidth + 22, (chips.width - 12) / Math.min(3, row.buttons.length))
                                height: 24
                                radius: 12
                                color: Qt.alpha(center.accent, chipArea.containsMouse ? 0.42 : 0.22)
                                border.width: 1
                                border.color: Qt.alpha(center.accent, 0.5)
                                scale: chipArea.pressed ? 0.94 : 1
                                Behavior on color { ColorAnimation { duration: 150 } }
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                Text {
                                    id: chipLabel
                                    anchors.centerIn: parent
                                    width: Math.min(implicitWidth, chip.width - 16)
                                    text: chip.modelData.text
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: center.textColor
                                    font.pixelSize: 11
                                }
                                MouseArea {
                                    id: chipArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: center.invoked(row.nid, chip.modelData.id)
                                }
                            }
                        }
                    }
                }

                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: ""
                    font.family: center.fontFamily
                    font.pixelSize: 10
                    color: center.textColor
                    opacity: closeArea.containsMouse ? 1 : cardArea.containsMouse ? 0.55 : 0
                    Behavior on opacity { NumberAnimation { duration: 150 } }

                    MouseArea {
                        id: closeArea
                        anchors.fill: parent
                        anchors.margins: -9
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: center.dismissed(row.nid)
                    }
                }
            }
        }
    }

    // Calendar tab: the marked days, soonest first. Click a card to open that
    // day in the calendar; the cross removes the mark.
    ListView {
        id: eventsList
        x: 22
        y: 66
        width: parent.width - 44
        height: Math.min(contentHeight, center.maxListHeight)
        clip: true
        spacing: 8
        boundsBehavior: Flickable.StopAtBounds
        model: center.store ? center.store.sortedEvents : []
        opacity: center.tab === 1 ? 1 : 0
        enabled: center.tab === 1
        Behavior on opacity { NumberAnimation { duration: 200 } }

        delegate: Item {
            id: eventRow
            required property var modelData
            readonly property string key: modelData.key
            readonly property var day: modelData.date
            readonly property string note: center.store ? (center.store.note(key) || "").trim() : ""
            readonly property bool isToday: center.isToday(day)
            readonly property bool past: day < center.todayStart

            width: eventsList.width
            height: card.height

            Rectangle {
                id: card
                width: parent.width
                height: Math.max(58, texts.implicitHeight + 24)
                radius: 18
                color: Qt.rgba(0, 0, 0, cardArea.containsMouse ? 0.3 : 0.2)
                border.width: 1
                border.color: eventRow.isToday
                    ? Qt.alpha(center.accent, cardArea.containsMouse ? 0.9 : 0.7)
                    : Qt.rgba(1, 1, 1, cardArea.containsMouse ? 0.18 : 0.1)
                opacity: eventRow.past ? 0.55 : 1
                scale: cardArea.containsMouse ? 1.012 : 1
                Behavior on color { ColorAnimation { duration: 160 } }
                Behavior on border.color { ColorAnimation { duration: 160 } }
                Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

                MouseArea {
                    id: cardArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: center.eventActivated(eventRow.key)
                }

                // A little page-a-day badge, accent-tinted like the bar's pills.
                Rectangle {
                    id: badge
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: 44
                    height: 46
                    radius: 12
                    scale: cardArea.containsMouse ? 1.06 : 1
                    color: Qt.alpha(center.accent, eventRow.isToday ? 0.34 : 0.16)
                    border.width: 1
                    border.color: Qt.alpha(center.accent, eventRow.isToday ? 0.8 : 0.4)
                    Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 5
                        text: Lang.date(eventRow.day, "MMM").toUpperCase()
                        color: center.textColor
                        opacity: 0.72
                        font.pixelSize: 8
                        font.letterSpacing: 0.5
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 16
                        text: eventRow.day.getDate()
                        color: center.textColor
                        font.pixelSize: 18
                        font.bold: true
                    }
                }

                Column {
                    id: texts
                    anchors.left: badge.right
                    anchors.leftMargin: 14
                    anchors.right: parent.right
                    anchors.rightMargin: 40
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3

                    Row {
                        width: parent.width
                        spacing: 8
                        Text {
                            width: Math.min(implicitWidth, parent.width - (todayPill.visible ? todayPill.width + 8 : 0))
                            text: eventRow.note !== "" ? eventRow.note : Lang.t("Marked day")
                            textFormat: Text.PlainText
                            color: center.textColor
                            opacity: eventRow.note !== "" ? 1 : 0.6
                            font.pixelSize: 13
                            font.bold: true
                            elide: Text.ElideRight
                        }
                        Rectangle {
                            id: todayPill
                            visible: eventRow.isToday
                            width: todayPillLabel.implicitWidth + 14
                            height: 16
                            radius: 8
                            color: Qt.alpha(center.accent, 0.9)
                            Text {
                                id: todayPillLabel
                                anchors.centerIn: parent
                                text: Lang.t("today")
                                color: center.darkText
                                font.pixelSize: 9
                                font.bold: true
                            }
                        }
                    }
                    Text {
                        width: parent.width
                        text: Lang.date(eventRow.day, "dddd d MMMM yyyy") + (eventRow.past ? Lang.t("  ·  past") : "")
                        color: center.textColor
                        opacity: 0.55
                        font.pixelSize: 10
                        elide: Text.ElideRight
                    }
                }

                Text {
                    id: removeText
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: String.fromCodePoint(0xF00D)
                    font.family: center.fontFamily
                    font.pixelSize: 10
                    color: center.textColor
                    opacity: removeArea.containsMouse ? 1 : cardArea.containsMouse ? 0.75 : 0.32
                    Behavior on opacity { NumberAnimation { duration: 150 } }
                    MouseArea {
                        id: removeArea
                        anchors.fill: parent
                        anchors.margins: -9
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (center.store) center.store.remove(eventRow.key)
                    }
                }
            }
        }
    }
}
