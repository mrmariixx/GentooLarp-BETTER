import QtQuick
import QtQuick.Effects

// Month calendar shown inside the morphed bar when the clock is clicked.
// Laid out like the notification center: a title and round accent controls on
// top, then a locale-aware day grid that pops in cell by cell with the morph.
Item {
    id: calendar

    property date now: new Date()
    property date shown: new Date(now.getFullYear(), now.getMonth(), 1)
    property real reveal: 1
    property string fontFamily: ""
    property var store: null            // CalendarStore, for marks and notes
    property string selectedKey: ""     // the day picked in the footer
    readonly property bool selectedMarked: selectedKey !== "" && store ? store.has(selectedKey) : false
    readonly property var selectedDate: selectedKey !== "" ? dateFromKey(selectedKey) : null
    readonly property bool footerShown: selectedKey !== ""

    signal dismissed()

    readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"
    readonly property color base: Theme.colors.barAccent ?? "#ffffff"
    readonly property color accent: Qt.hsla(base.hslHue, base.hslSaturation,
                                            Math.max(base.hslLightness, 0.55), 1)
    readonly property color darkText: Theme.colors.darkText ?? "#111111"
    readonly property color red: Theme.colors.critRed ?? "#ff5555"

    readonly property int cellWidth: 44
    readonly property int cellHeight: 40
    readonly property int columns: 7
    readonly property int rows: 6
    readonly property int gridWidth: columns * cellWidth
    readonly property int gridTop: 94

    // First day of the week from the locale (0 = Sunday … 6 = Saturday), and
    // the column the first of the month lands in.
    readonly property int firstDay: Qt.locale().firstDayOfWeek
    readonly property int firstOffset: (new Date(shown.getFullYear(), shown.getMonth(), 1).getDay() - firstDay + 7) % 7
    readonly property int todayKey: now.getFullYear() * 10000 + now.getMonth() * 100 + now.getDate()

    implicitWidth: 380
    implicitHeight: gridTop + rows * cellHeight + (footerShown ? 68 : 22)

    // Month-switch: the fresh grid slides in from the side it came from.
    property real slide: 0
    property real fade: 1
    NumberAnimation { id: slideAnim; target: calendar; property: "slide"; to: 0; duration: 260; easing.type: Easing.OutCubic }
    NumberAnimation { id: fadeAnim; target: calendar; property: "fade"; to: 1; duration: 220 }

    focus: true

    function monthStart(d) { return new Date(d.getFullYear(), d.getMonth(), 1) }
    function cellDate(index) {
        return new Date(shown.getFullYear(), shown.getMonth(), 1 - firstOffset + index)
    }
    function dayKey(d) { return d.getFullYear() * 10000 + d.getMonth() * 100 + d.getDate() }
    function dateKey(d) { return Qt.formatDate(d, "yyyy-MM-dd") }
    function isToday(d) { return dayKey(d) === todayKey }
    function weekdayName(index) {
        const jsDay = (firstDay + index) % 7
        // In English like the month above it; 4 January 2026 was a Sunday.
        return Qt.formatDate(new Date(2026, 0, 4 + jsDay), "ddd")
    }
    function dateFromKey(key) {
        const p = key.split("-")
        return new Date(parseInt(p[0]), parseInt(p[1]) - 1, parseInt(p[2]))
    }
    function syncNote() {
        noteField.text = selectedKey !== "" && store ? store.note(selectedKey) : ""
    }
    function clearSelection() {
        selectedKey = ""
        forceActiveFocus()
    }
    // Clicking a day picks it and marks it (if it is not marked yet); clicking
    // the already-picked day unmarks it and drops the pick, so its highlight
    // disappears too.
    function pick(day) {
        const k = dateKey(day)
        if (k === selectedKey) {
            if (store && store.has(k)) store.remove(k)
            clearSelection()
            return
        }
        if (day.getMonth() !== shown.getMonth() || day.getFullYear() !== shown.getFullYear()) {
            const dir = day > shown ? 1 : -1
            shown = monthStart(day)
            animateChange(dir)
        }
        selectedKey = k
        if (store && !store.has(k)) store.add(k)
        focusNote()
    }
    function removeSelected() {
        if (!store || selectedKey === "") return
        store.remove(selectedKey)
    }
    function toggleSelected() {
        if (!store || selectedKey === "") return
        store.toggle(selectedKey)
    }
    function focusNote() {
        if (selectedMarked) {
            noteField.forceActiveFocus()
            noteField.cursorPosition = noteField.text.length
        }
    }
    function commitNote() {
        if (store && selectedKey !== "") store.setNote(selectedKey, noteField.text)
        noteField.focus = false
        forceActiveFocus()
    }
    function cancelNote() {
        syncNote()
        noteField.focus = false
        forceActiveFocus()
    }
    // Opened from an entry in the notification center: jump to that day.
    function showDate(key) {
        shown = monthStart(dateFromKey(key))
        selectedKey = key
        slide = 0
        fade = 1
        forceActiveFocus()
    }
    onSelectedKeyChanged: syncNote()
    onSelectedMarkedChanged: syncNote()
    // An unmark of the picked day (from any path) drops the pick, so the
    // highlight goes away too.
    Connections {
        target: calendar.store
        function onMarksChanged() {
            if (calendar.selectedKey !== "" && calendar.store && !calendar.store.has(calendar.selectedKey))
                calendar.clearSelection()
        }
    }
    function animateChange(dir) {
        slideAnim.stop()
        fadeAnim.stop()
        slide = dir >= 0 ? 18 : -18
        fade = 0.25
        slideAnim.start()
        fadeAnim.start()
    }
    function shiftMonth(delta) {
        shown = new Date(shown.getFullYear(), shown.getMonth() + delta, 1)
        animateChange(delta)
        clearSelection()
    }
    function goToday() {
        const target = monthStart(now)
        if (target.getFullYear() === shown.getFullYear() && target.getMonth() === shown.getMonth()) return
        const dir = target > shown ? 1 : -1
        shown = target
        animateChange(dir)
        clearSelection()
    }
    function reset() {
        shown = monthStart(now)
        selectedKey = ""
        slide = 0
        fade = 1
        forceActiveFocus()
    }

    Keys.onPressed: event => {
        event.accepted = true
        // The note passes on arrows at its ends; they must not leave the month and lose what was typed.
        if (noteField.activeFocus && noteField.text !== (store ? store.note(selectedKey) : "")) {
            event.accepted = [Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down].includes(event.key)
            return
        }
        switch (event.key) {
        case Qt.Key_Escape: calendar.dismissed(); break
        case Qt.Key_Left: calendar.shiftMonth(-1); break
        case Qt.Key_Right: calendar.shiftMonth(1); break
        case Qt.Key_Up: calendar.shiftMonth(-12); break
        case Qt.Key_Down: calendar.shiftMonth(12); break
        case Qt.Key_Home: case Qt.Key_T: calendar.goToday(); break
        case Qt.Key_Delete: case Qt.Key_Backspace: calendar.removeSelected(); break
        case Qt.Key_N: calendar.focusNote(); break
        default: event.accepted = false
        }
    }

    // Round accent control, same shape as the notification center's buttons.
    component RoundButton: Rectangle {
        id: button
        property int code
        signal pressed()

        width: 30
        height: 30
        radius: 15
        color: Qt.alpha(calendar.accent, area.containsMouse ? 0.5 : 0.32)
        border.width: 1
        border.color: Qt.alpha(calendar.accent, 0.7)
        scale: area.pressed ? 0.9 : 1
        Behavior on color { ColorAnimation { duration: 180 } }
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        Text {
            anchors.centerIn: parent
            text: String.fromCodePoint(button.code)
            font.family: calendar.fontFamily
            font.pixelSize: 12
            color: calendar.textColor
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.pressed()
        }
    }

    // One day of the grid: a hover highlight, today's accent disc, the number.
    component DayCell: Item {
        id: cell
        required property int index

        readonly property var day: calendar.cellDate(index)
        readonly property bool inMonth: day.getMonth() === calendar.shown.getMonth()
        readonly property bool today: calendar.isToday(day)
        readonly property bool weekend: day.getDay() === 0 || day.getDay() === 6
        readonly property string key: calendar.dateKey(day)
        readonly property bool marked: calendar.store ? calendar.store.has(key) : false
        readonly property bool selected: key === calendar.selectedKey
        // A springy pop when the day gets marked (not while months slide in).
        property real pop: 1
        onMarkedChanged: if (marked && calendar.reveal > 0.9 && Math.abs(calendar.slide) < 0.5) popAnim.restart()
        SequentialAnimation {
            id: popAnim
            NumberAnimation { target: cell; property: "pop"; to: 1.4; duration: 90; easing.type: Easing.OutQuad }
            NumberAnimation { target: cell; property: "pop"; to: 1; duration: 380; easing.type: Easing.OutBack; easing.overshoot: 3 }
        }
        // Pops in as the panel opens, top rows first.
        readonly property real appear: Math.max(0, Math.min(1,
            (calendar.reveal - 0.32 - (index % calendar.columns) * 0.012
             - Math.floor(index / calendar.columns) * 0.022) / 0.42))

        x: (index % calendar.columns) * calendar.cellWidth
        y: Math.floor(index / calendar.columns) * calendar.cellHeight
        width: calendar.cellWidth
        height: calendar.cellHeight
        opacity: appear
        scale: (0.9 + 0.1 * appear) * cell.pop

        Rectangle {
            anchors.centerIn: parent
            width: 34
            height: 34
            radius: 11
            color: Qt.rgba(1, 1, 1, 0.1)
            opacity: !cell.today && cellArea.containsMouse ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
        }

        // Marked days get an accent ring; the picked day gets a brighter one.
        Rectangle {
            id: markRing
            anchors.centerIn: parent
            width: 38
            height: 36
            radius: 12
            color: "transparent"
            border.width: cell.selected ? 2 : 1.5
            border.color: calendar.accent
            opacity: cell.selected ? 1 : cell.marked ? 0.75 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
        }

        // Today: an accent disc with a soft halo, like the bar's pills.
        Rectangle {
            visible: cell.today
            anchors.centerIn: parent
            width: 40
            height: 40
            radius: 20
            color: calendar.accent
            opacity: 0.5
            layer.enabled: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1.0
                blurMax: 24
            }
        }
        Rectangle {
            visible: cell.today
            anchors.centerIn: parent
            width: 32
            height: 32
            radius: 16
            color: calendar.accent
        }

        Text {
            anchors.centerIn: parent
            text: cell.day.getDate()
            color: cell.today ? calendar.darkText : calendar.textColor
            opacity: cell.today ? 1
                     : !cell.inMonth ? 0.3
                     : cell.weekend ? 0.78 : 0.95
            font.pixelSize: 13
            font.bold: cell.today
        }

        MouseArea {
            id: cellArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            cursorShape: Qt.PointingHandCursor
            onClicked: calendar.pick(cell.day)
            onWheel: event => {
                const travel = event.angleDelta.y !== 0 ? event.angleDelta.y : -event.angleDelta.x
                if (travel !== 0) calendar.shiftMonth(travel > 0 ? -1 : 1)
            }
        }
    }

    // Header: month over the year, Today and the month arrows on the right.
    Row {
        id: title
        x: 28
        y: 21
        spacing: 7
        opacity: Math.max(0, Math.min(1, (calendar.reveal - 0.2) / 0.5))

        Text {
            anchors.baseline: yearText.baseline
            text: Qt.formatDateTime(calendar.shown, "MMMM")
            color: calendar.textColor
            font.pixelSize: 18
            font.weight: Font.DemiBold
        }
        Text {
            id: yearText
            text: Qt.formatDateTime(calendar.shown, "yyyy")
            color: calendar.textColor
            opacity: 0.45
            font.pixelSize: 18
        }
    }

    Row {
        id: controls
        anchors.right: parent.right
        anchors.rightMargin: 24
        y: 18
        spacing: 8
        opacity: title.opacity

        Rectangle {
            id: todayButton
            width: todayLabel.implicitWidth + 24
            height: 30
            radius: 15
            color: Qt.alpha(calendar.accent, todayArea.containsMouse ? 0.5 : 0.3)
            border.width: 1
            border.color: Qt.alpha(calendar.accent, 0.65)
            scale: todayArea.pressed ? 0.92 : 1
            Behavior on color { ColorAnimation { duration: 180 } }
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

            Text {
                id: todayLabel
                anchors.centerIn: parent
                text: "Today"
                color: calendar.textColor
                font.pixelSize: 11
            }
            MouseArea {
                id: todayArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: calendar.goToday()
            }
        }

        RoundButton {
            code: 0xF104
            onPressed: calendar.shiftMonth(-1)
        }
        RoundButton {
            code: 0xF105
            onPressed: calendar.shiftMonth(1)
        }
    }

    Rectangle {
        x: 28
        y: 62
        width: parent.width - 56
        height: 1
        color: calendar.textColor
        opacity: 0.1 * title.opacity
    }

    // Weekday names, following the locale's first day of the week.
    Row {
        x: (calendar.width - calendar.gridWidth) / 2
        y: 70
        spacing: 0
        opacity: Math.max(0, Math.min(1, (calendar.reveal - 0.25) / 0.5))

        Repeater {
            model: calendar.columns
            Item {
                required property int index
                width: calendar.cellWidth
                height: 16
                Text {
                    anchors.centerIn: parent
                    text: calendar.weekdayName(parent.index).toUpperCase()
                    color: calendar.textColor
                    opacity: 0.45
                    font.pixelSize: 10
                    font.letterSpacing: 0.6
                }
            }
        }
    }

    // The day grid. Each cell pops in as the panel opens, top rows first.
    Item {
        id: grid
        x: (calendar.width - calendar.gridWidth) / 2
        y: calendar.gridTop
        width: calendar.gridWidth
        height: calendar.rows * calendar.cellHeight
        transform: Translate { x: calendar.slide }
        opacity: calendar.fade

        Repeater {
            model: calendar.rows * calendar.columns
            DayCell {}
        }
    }

    // Footer for the picked day: its note, and the mark / unmark controls.
    Rectangle {
        x: 28
        y: 346
        width: parent.width - 56
        height: 1
        color: calendar.textColor
        opacity: calendar.footerShown ? 0.1 * title.opacity : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
    }

    Item {
        id: footer
        x: 28
        y: 352
        width: parent.width - 56
        height: 34
        opacity: calendar.footerShown ? title.opacity : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }

        Text {
            id: dateLabel
            anchors.verticalCenter: parent.verticalCenter
            text: calendar.selectedDate ? Qt.formatDateTime(calendar.selectedDate, "ddd d MMM") : ""
            color: calendar.textColor
            opacity: calendar.selectedKey !== "" ? 1 : 0
            font.pixelSize: 12
            font.bold: true
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }

        // Note editor for a marked day; edits are saved as they are typed.
        Rectangle {
            id: noteBox
            anchors.left: dateLabel.right
            anchors.leftMargin: 12
            anchors.right: markToggle.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            height: 30
            radius: 10
            opacity: calendar.selectedMarked ? 1 : 0
            enabled: calendar.selectedMarked
            scale: calendar.selectedMarked ? 1 : 0.96
            color: Qt.rgba(1, 1, 1, 0.07)
            border.width: 1
            border.color: Qt.alpha(calendar.accent, noteField.activeFocus ? 0.55 : 0.18)
            Behavior on opacity { NumberAnimation { duration: 170 } }
            Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
            Behavior on border.color { ColorAnimation { duration: 180 } }

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 10
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                visible: noteField.text === ""
                text: "Add a note…"
                color: calendar.textColor
                opacity: 0.35
                font.pixelSize: 11
                elide: Text.ElideRight
            }

            TextInput {
                id: noteField
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                verticalAlignment: TextInput.AlignVCenter
                color: calendar.textColor
                selectionColor: calendar.accent
                selectedTextColor: calendar.darkText
                font.pixelSize: 11
                selectByMouse: true
                activeFocusOnTab: true
                clip: true
                onAccepted: calendar.commitNote()
                Keys.onEscapePressed: event => {
                    calendar.cancelNote()
                    event.accepted = true
                }
            }
        }

        // One toggle for the picked day: "Mark", "Marked"/"Unmark", or, while a
        // note is being typed, "Add note" (which commits the edit).
        Rectangle {
            id: markToggle
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: toggleRow.implicitWidth + 26
            height: 30
            radius: 15
            opacity: calendar.selectedKey !== "" ? 1 : 0
            enabled: calendar.selectedKey !== ""
            readonly property bool marked: calendar.selectedMarked
            readonly property string savedNote: calendar.selectedKey !== "" && calendar.store
                ? calendar.store.note(calendar.selectedKey) : ""
            readonly property bool editing: noteField.activeFocus && noteField.text !== savedNote
            readonly property bool danger: marked && !editing && toggleArea.containsMouse
            color: danger ? Qt.alpha(calendar.red, toggleArea.containsMouse ? 0.42 : 0.24)
                 : (editing || marked) ? Qt.alpha(calendar.accent, toggleArea.containsMouse ? 0.62 : 0.5)
                 : Qt.alpha(calendar.accent, toggleArea.containsMouse ? 0.42 : 0.22)
            border.width: 1
            border.color: Qt.alpha(danger ? calendar.red : calendar.accent, 0.7)
            scale: toggleArea.pressed ? 0.92 : toggleArea.containsMouse ? 1.04 : 1
            Behavior on color { ColorAnimation { duration: 160 } }
            Behavior on border.color { ColorAnimation { duration: 160 } }
            Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }
            Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 200 } }

            Row {
                id: toggleRow
                anchors.centerIn: parent
                spacing: 7
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: String.fromCodePoint(markToggle.editing ? 0xF040
                        : markToggle.danger ? 0xF00D
                        : markToggle.marked ? 0xF012C : 0xF067)
                    font.family: calendar.fontFamily
                    font.pixelSize: 10
                    color: markToggle.danger ? calendar.red : calendar.textColor
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: markToggle.editing ? "Add note"
                        : markToggle.danger ? "Unmark"
                        : markToggle.marked ? "Marked" : "Mark"
                    color: markToggle.danger ? calendar.red : calendar.textColor
                    font.pixelSize: 11
                    font.bold: markToggle.marked && !markToggle.editing
                }
            }
            MouseArea {
                id: toggleArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: markToggle.editing ? calendar.commitNote() : calendar.toggleSelected()
            }
        }
    }
}
