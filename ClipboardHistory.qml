import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io

// Clipboard history shown inside the morphed bar. cliphist keeps the history;
// clipboard.py lists it and copies, deletes or wipes entries.
Item {
    id: clips

    property real reveal: 1          // 0..1, rows drop in one after another as it grows
    property string fontFamily: ""
    property alias query: input.text

    signal dismissed()

    readonly property string helper: Quickshell.shellPath("clipboard.py")
    readonly property real maxListHeight: 340
    // Tallest the panel gets; the bar surface is sized for it.
    readonly property real maxHeight: list.y + maxListHeight + 22
    readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"
    readonly property color base: Theme.colors.barAccent ?? "#ffffff"
    readonly property color accent: Qt.hsla(base.hslHue, base.hslSaturation, Math.max(base.hslLightness, 0.55), 1)
    readonly property color red: Theme.colors.critRed ?? "#ff5555"

    implicitWidth: 520
    implicitHeight: list.y + Math.max(list.height, shown.count ? 0 : 70) + 22

    property var entries: []         // whole history, newest first
    property bool loaded: false
    property bool armed: false       // Clear All asks once before wiping
    // Rows slide away when one is deleted or all are cleared; filtering swaps them at once.
    property bool sliding: false
    property var gone: ({})          // deleted ids: a listing begun before the delete still has them

    ListModel { id: shown }          // entries matching the search

    function rebuild() {
        const q = query.trim().toLowerCase()
        sliding = false
        shown.clear()
        for (const e of entries) {
            if (q && e.search.indexOf(q) === -1) continue
            shown.append({ cid: e.cid, preview: e.preview, kind: e.kind, image: e.image, info: e.info })
        }
        list.currentIndex = shown.count ? 0 : -1
        list.positionViewAtBeginning()
    }
    function reset() {
        armed = false
        if (input.text !== "") input.text = ""
        else if (shown.count) {
            list.currentIndex = 0
            list.positionViewAtBeginning()
        }
        listProc.running = true
        input.forceActiveFocus()
    }
    function move(step) {
        if (!shown.count) return
        list.currentIndex = Math.max(0, Math.min(shown.count - 1, list.currentIndex + step))
    }
    function pick(index) {
        if (index < 0 || index >= shown.count) return
        Quickshell.execDetached(["python3", helper, "pick", shown.get(index).cid])
        dismissed()
    }
    function remove(index) {
        if (index < 0 || index >= shown.count) return
        const cid = shown.get(index).cid
        Quickshell.execDetached(["python3", helper, "delete", cid])
        gone[cid] = true
        entries = entries.filter(e => e.cid !== cid)
        var cursor = list.currentIndex
        if (index < cursor) cursor--
        sliding = true
        shown.remove(index)
        list.currentIndex = Math.min(cursor, shown.count - 1)
    }
    function clearAll() {
        armed = false
        Quickshell.execDetached(["python3", helper, "wipe"])
        for (const e of entries) gone[e.cid] = true
        entries = []
        sliding = true
        shown.clear()
        list.currentIndex = -1
    }

    onQueryChanged: rebuild()

    Process {
        id: listProc
        command: ["python3", clips.helper, "list"]
        // Also run at startup, so thumbnails exist before the panel first opens.
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text)
                    if (result.error) throw new Error(result.error)
                    const fresh = result.entries.filter(e => !clips.gone[e.cid])
                    for (const e of fresh) e.search = (e.kind === "text" ? e.preview : "image " + e.info).toLowerCase()
                    const names = list => list.map(e => e.cid + e.image).join("|")
                    const changed = names(fresh) !== names(clips.entries)
                    clips.loaded = true
                    if (!changed) return
                    clips.entries = fresh
                    clips.rebuild()
                } catch (e) {
                    clips.loaded = true
                    console.warn("clipboard history: could not load:", e.message)
                }
            }
        }
    }
    Timer {
        id: disarm
        interval: 3000
        onTriggered: clips.armed = false
    }

    Text {
        id: title
        x: 28
        y: 24
        text: "Clipboard"
        color: clips.textColor
        opacity: 0.9
        font.pixelSize: 18
    }
    Text {
        anchors.left: title.right
        anchors.leftMargin: 10
        anchors.baseline: title.baseline
        visible: clips.entries.length > 0
        text: shown.count === clips.entries.length ? clips.entries.length : shown.count + " of " + clips.entries.length
        color: clips.textColor
        opacity: 0.5
        font.pixelSize: 11
    }

    Rectangle {
        anchors.right: parent.right
        anchors.rightMargin: 24
        y: 21
        width: clearLabel.implicitWidth + 26
        height: 30
        radius: 15
        color: Qt.alpha(clips.red, clips.armed ? 0.75 : clearArea.containsMouse ? 0.5 : 0.3)
        border.width: 1
        border.color: Qt.alpha(clips.red, clips.armed ? 1 : 0.6)
        opacity: clips.entries.length ? 1 : 0.35
        scale: clearArea.pressed ? 0.94 : 1
        Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 180 } }
        Behavior on opacity { NumberAnimation { duration: 220 } }
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        Text {
            id: clearLabel
            anchors.centerIn: parent
            text: clips.armed ? "Clear all?" : "Clear all"
            color: clips.textColor
            font.pixelSize: 11
        }
        MouseArea {
            id: clearArea
            anchors.fill: parent
            enabled: clips.entries.length > 0
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (clips.armed) {
                    clips.clearAll()
                } else {
                    clips.armed = true
                    disarm.restart()
                }
            }
        }
    }

    // Search field
    Rectangle {
        id: search
        x: 22
        y: 62
        width: parent.width - 44
        height: 38
        radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.2)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.16)

        Text {
            x: 16
            anchors.verticalCenter: parent.verticalCenter
            text: ""
            font.family: clips.fontFamily
            font.pixelSize: 12
            color: clips.textColor
            opacity: 0.6
        }

        TextInput {
            id: input
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 42
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            clip: true
            color: clips.textColor
            font.pixelSize: 14
            selectionColor: clips.accent
            selectedTextColor: Theme.colors.darkText ?? "#111111"

            cursorDelegate: Rectangle {
                width: 2
                radius: 1
                color: clips.accent
                visible: input.activeFocus
                SequentialAnimation on opacity {
                    running: input.activeFocus
                    loops: Animation.Infinite
                    PauseAnimation { duration: 450 }
                    NumberAnimation { to: 0; duration: 180 }
                    PauseAnimation { duration: 250 }
                    NumberAnimation { to: 1; duration: 180 }
                }
            }

            Keys.onPressed: event => {
                event.accepted = true
                const shift = event.modifiers & Qt.ShiftModifier
                switch (event.key) {
                case Qt.Key_Escape: clips.dismissed(); break
                case Qt.Key_Return: case Qt.Key_Enter: clips.pick(list.currentIndex); break
                case Qt.Key_Up: clips.move(-1); break
                case Qt.Key_Down: clips.move(1); break
                case Qt.Key_Tab: clips.move(shift ? -1 : 1); break
                case Qt.Key_Backtab: clips.move(-1); break
                case Qt.Key_PageUp: clips.move(-6); break
                case Qt.Key_PageDown: clips.move(6); break
                case Qt.Key_Delete:
                    // Plain Delete still edits the search text.
                    if (shift) clips.remove(list.currentIndex)
                    else event.accepted = false
                    break
                default: event.accepted = false
                }
            }
        }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: list.y + 22
        text: clips.entries.length ? "No matches" : "Nothing copied yet"
        color: clips.textColor
        font.pixelSize: 12
        opacity: shown.count || !clips.loaded ? 0 : 0.5
        Behavior on opacity { NumberAnimation { duration: 250 } }
    }

    Transition {
        id: slideOut
        NumberAnimation { property: "opacity"; to: 0; duration: 200; easing.type: Easing.OutCubic }
        NumberAnimation { property: "x"; to: 60; duration: 220; easing.type: Easing.InCubic }
    }
    Transition {
        id: closeUp
        NumberAnimation { properties: "x,y"; duration: 320; easing.type: Easing.OutCubic }
    }

    ListView {
        id: list
        x: 14
        y: search.y + search.height + 12
        width: parent.width - 28
        height: Math.min(contentHeight, clips.maxListHeight)
        clip: true
        spacing: 6
        boundsBehavior: Flickable.StopAtBounds
        model: shown

        remove: clips.sliding ? slideOut : null
        displaced: clips.sliding ? closeUp : null
        // Shrink in step with the rows closing up, so none of them is cut off mid-slide.
        Behavior on height {
            enabled: clips.sliding
            NumberAnimation { duration: 320; easing.type: Easing.OutCubic }
        }

        highlightMoveDuration: 180
        highlightMoveVelocity: -1
        highlightResizeDuration: 180
        highlightResizeVelocity: -1
        // Selection, gliding from entry to entry
        highlight: Item {
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 6
                anchors.rightMargin: 6
                radius: 18
                color: clips.accent
                opacity: 0.4
                layer.enabled: true
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 1.0
                    blurMax: 24
                }
            }
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                radius: 16
                color: Qt.rgba(1, 1, 1, 0.1)
                border.width: 1
                border.color: clips.accent
            }
        }

        delegate: Item {
            id: row
            required property int index
            required property string cid
            required property string preview
            required property string kind
            required property string image
            required property string info

            readonly property bool selected: ListView.isCurrentItem
            // Cards drop in one after another as the panel opens.
            readonly property real appear: Math.max(0, Math.min(1, (clips.reveal - 0.35 - Math.min(index, 4) * 0.06) / 0.4))

            width: list.width
            height: kind === "image" && image !== "" ? 84 : Math.max(42, label.implicitHeight + 24)

            Rectangle {
                id: card
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                radius: 16
                opacity: row.appear
                scale: 0.92 + 0.08 * row.appear
                color: Qt.rgba(0, 0, 0, row.selected ? 0.06 : 0.2)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, row.selected ? 0 : 0.1)
                Behavior on color { ColorAnimation { duration: 160 } }

                MouseArea {
                    id: cardArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPositionChanged: if (row.index >= 0) list.currentIndex = row.index    // -1 while sliding away
                    onClicked: clips.pick(row.index)
                }

                Image {
                    id: thumb
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    height: 60
                    width: status === Image.Ready ? Math.min(250, height * implicitWidth / implicitHeight) : height
                    visible: row.kind === "image" && row.image !== ""
                    source: visible ? row.image : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }

                Text {
                    id: label
                    anchors.left: parent.left
                    anchors.leftMargin: thumb.visible ? thumb.x + thumb.width + 14 : 16
                    anchors.right: parent.right
                    anchors.rightMargin: 38
                    anchors.verticalCenter: parent.verticalCenter
                    // Clipboard text is shown as it is, never parsed as markup.
                    textFormat: Text.PlainText
                    text: row.kind === "text" ? row.preview : row.info
                    color: clips.textColor
                    opacity: row.kind === "text" ? (row.selected ? 1 : 0.8) : 0.6
                    font.pixelSize: row.kind === "text" ? 12 : 11
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }

                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: ""
                    font.family: clips.fontFamily
                    font.pixelSize: 10
                    color: clips.textColor
                    opacity: closeArea.containsMouse ? 1 : cardArea.containsMouse ? 0.55 : 0
                    Behavior on opacity { NumberAnimation { duration: 150 } }

                    MouseArea {
                        id: closeArea
                        anchors.fill: parent
                        anchors.margins: -9
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: clips.remove(row.index)
                    }
                }
            }
        }
    }
}
