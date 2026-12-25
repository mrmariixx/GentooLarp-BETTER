import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

// Application grid shown inside the morphed bar. Every app keeps one delegate
// for its whole life and glides to its slot in the current results, so typing
// rearranges the grid instead of rebuilding it.
Item {
    id: launcher

    property real reveal: 1          // 0..1, rows drop in one after another as it grows
    property string fontFamily: ""
    property alias query: input.text

    signal dismissed()

    property real maxWidth: Infinity
    // nine, or as many as a narrow or upright screen has room for
    readonly property int columns: Math.max(1, Math.min(9, Math.floor((maxWidth - 2 * pad) / cellWidth)))
    readonly property int rows: 4
    readonly property real cellWidth: 104
    readonly property real cellHeight: 98
    readonly property real pad: 30

    implicitWidth: columns * cellWidth + 2 * pad
    implicitHeight: view.y + rows * cellHeight + 18

    readonly property color base: Theme.colors.barAccent ?? "#ffffff"
    readonly property color accent: Qt.hsla(base.hslHue, base.hslSaturation, Math.max(base.hslLightness, 0.55), 1)
    readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"

    // Visible apps by name; the same app installed under two ids is listed once.
    // The entries come in one at a time: they are listed once all are there, instead of
    // building the whole grid again for each.
    property var apps: []
    readonly property var entries: DesktopEntries.applications.values
    onEntriesChanged: Qt.callLater(listApps)
    Component.onCompleted: listApps()
    function listApps() {
        const seen = {}
        apps = entries.filter(entry => {
            const key = entry.name.trim() + "\n" + entry.execString
            if (entry.noDisplay || seen[key]) return false
            return seen[key] = true
        }).sort((a, b) => a.name.trim().localeCompare(b.name.trim()))
    }

    // Qt keeps the last hundred icons it looked up, each with the full size picture from its
    // file (15 MB and more). Asking for a hundred that don't exist pushes them out; the grid
    // has its own small ones by then. A miss searches every theme folder, which takes milliseconds:
    // one at a time, or the whole shell stands still for seconds. No dashes in the name either, Qt
    // would search again for each shorter one.
    Timer {
        id: tidy
        property int asked: 0
        function begin() { asked = 0; interval = 1500; restart() }
        repeat: true
        onTriggered: {
            interval = 50
            Quickshell.iconPath("nosuchicon" + asked, true)
            if (++asked >= 110) stop()
        }
    }

    // Launch counts, so the apps you actually use float to the top.
    property var usage: ({})
    FileView {
        id: usageFile
        path: Quickshell.env("HOME") + "/.cache/quickshell-launcher-usage.json"
        printErrors: false
        onLoaded: {
            try {
                launcher.usage = JSON.parse(text()) || {}
            } catch (e) {}
        }
    }

    function score(entry, q) {
        const uses = usage[entry.id] || 0
        if (!q) return 1 + uses
        const name = entry.name.trim().toLowerCase()
        var s = 0
        if (name.startsWith(q)) s = 100
        else if (name.split(/[\s\-_.]+/).some(word => word.startsWith(q))) s = 80
        else if (name.includes(q)) s = 60
        else if ((entry.genericName || "").toLowerCase().includes(q)
                 || entry.keywords.some(word => word.toLowerCase().includes(q))) s = 40
        else if (entry.id.toLowerCase().includes(q)) s = 30
        // Initials, e.g. "vsc" for Visual Studio Code.
        else if (q.length >= 2 && name.split(/[\s\-_.]+/).map(word => word.charAt(0)).join("").includes(q)) s = 20
        return s ? s + Math.min(uses, 9) : 0
    }

    readonly property var results: {
        const q = query.trim().toLowerCase()
        const scored = []
        for (const entry of apps) {
            const s = score(entry, q)
            if (s > 0) scored.push({ entry: entry, score: s })
        }
        scored.sort((a, b) => b.score - a.score || a.entry.name.trim().localeCompare(b.entry.name.trim()))
        return scored.map(item => item.entry)
    }
    readonly property var ranks: {
        const map = {}
        results.forEach((entry, i) => map[entry.id] = i)
        return map
    }

    property int cursor: 0
    property int scrollRow: 0
    readonly property int maxScrollRow: Math.max(0, Math.ceil(results.length / columns) - rows)

    onQueryChanged: {
        cursor = 0
        scrollRow = 0
    }
    onCursorChanged: {
        const row = Math.floor(cursor / columns)
        if (row < scrollRow) scrollRow = row
        else if (row >= scrollRow + rows) scrollRow = row - rows + 1
    }

    function reset() {
        input.text = ""
        cursor = 0
        scrollRow = 0
        scroll.snap()
        glideX.snap()
        glideY.snap()
        input.forceActiveFocus()
    }
    function move(dx, dy) {
        if (!results.length) return
        var next = cursor + dx + dy * columns
        if (dy > 0 && next >= results.length) {
            // Stepping down into a short last row lands on its last app.
            const lastRow = Math.floor((results.length - 1) / columns)
            next = Math.floor(cursor / columns) < lastRow ? results.length - 1 : cursor
        }
        if (next < 0) next = dy < 0 ? cursor : 0
        cursor = Math.min(results.length - 1, next)
    }
    function launch(entry) {
        if (!entry) return
        const counts = Object.assign({}, usage)
        counts[entry.id] = (counts[entry.id] || 0) + 1
        usage = counts
        usageFile.setText(JSON.stringify(counts))
        Quickshell.execDetached({
            command: entry.runInTerminal ? ["sh", "-c", ShellConfig.terminalScript, "sh", ShellConfig.terminal].concat(entry.command) : entry.command,
            environment: ShellConfig.appEnv,
            workingDirectory: entry.workingDirectory
        })
        dismissed()
    }

    Spring {
        id: scroll
        target: launcher.scrollRow
        omega: 20
        zeta: 0.9
    }
    Spring {
        id: glideX
        target: (launcher.cursor % launcher.columns) * launcher.cellWidth
        omega: 26
        zeta: 0.82
    }
    Spring {
        id: glideY
        target: Math.floor(launcher.cursor / launcher.columns) * launcher.cellHeight
        omega: 26
        zeta: 0.82
    }

    // Search field
    Rectangle {
        id: search
        x: launcher.pad
        y: 20
        width: parent.width - 2 * launcher.pad
        height: 42
        radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.2)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.16)

        Text {
            x: 17
            anchors.verticalCenter: parent.verticalCenter
            text: ""
            font.family: launcher.fontFamily
            font.pixelSize: 13
            color: launcher.textColor
            opacity: 0.6
        }

        TextInput {
            id: input
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 44
            anchors.rightMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            clip: true
            color: launcher.textColor
            font.pixelSize: 15
            selectionColor: launcher.accent
            selectedTextColor: Theme.colors.darkText ?? "#111111"

            cursorDelegate: Rectangle {
                width: 2
                radius: 1
                color: launcher.accent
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
                const back = event.modifiers & Qt.ShiftModifier
                switch (event.key) {
                case Qt.Key_Escape: launcher.dismissed(); break
                case Qt.Key_Return: case Qt.Key_Enter: launcher.launch(launcher.results[launcher.cursor]); break
                case Qt.Key_Left: launcher.move(-1, 0); break
                case Qt.Key_Right: launcher.move(1, 0); break
                case Qt.Key_Up: launcher.move(0, -1); break
                case Qt.Key_Down: launcher.move(0, 1); break
                case Qt.Key_Tab: launcher.move(back ? -1 : 1, 0); break
                case Qt.Key_Backtab: launcher.move(-1, 0); break
                case Qt.Key_PageUp: launcher.move(0, -launcher.rows); break
                case Qt.Key_PageDown: launcher.move(0, launcher.rows); break
                default: event.accepted = false
                }
            }
        }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: view.y + 34
        text: Lang.t("No apps match “") + launcher.query.trim() + "”"
        textFormat: Text.PlainText
        color: launcher.textColor
        font.pixelSize: 13
        opacity: launcher.results.length || launcher.query.trim() === "" ? 0 : 0.55 * Math.min(1, launcher.reveal)
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
    }

    // Grid viewport; a little wider than the grid so the selection glow isn't cut.
    Item {
        id: view
        x: launcher.pad - 10
        y: search.y + search.height + 16
        width: launcher.columns * launcher.cellWidth + 20
        height: launcher.rows * launcher.cellHeight
        clip: true

        MouseArea {
            property real travel: 0
            anchors.fill: parent
            onWheel: event => {
                travel += event.angleDelta.y
                const steps = travel > 0 ? Math.floor(travel / 120) : Math.ceil(travel / 120)
                travel -= steps * 120
                launcher.scrollRow = Math.max(0, Math.min(launcher.maxScrollRow, launcher.scrollRow - steps))
            }
        }

        Item {
            id: sheet
            x: 10
            y: -scroll.value * launcher.cellHeight

            // Selection, gliding from app to app
            Item {
                x: glideX.value
                y: glideY.value
                width: launcher.cellWidth
                height: launcher.cellHeight
                visible: launcher.results.length > 0

                Glow {
                    anchors.fill: parent
                    anchors.margins: 2
                    radius: 18
                    color: launcher.accent
                    opacity: 0.4
                    soft: 24
                }
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 4
                    radius: 16
                    color: Qt.rgba(1, 1, 1, 0.1)
                    border.width: 1
                    border.color: launcher.accent
                }
            }

            Repeater {
                model: launcher.apps

                Item {
                    id: cell
                    required property var modelData

                    readonly property int rank: launcher.ranks[modelData.id] ?? -1
                    readonly property bool selected: rank === launcher.cursor
                    // Filtered-out apps fade where they stood instead of flying off.
                    property int slot: 0
                    onRankChanged: if (rank >= 0) slot = rank
                    Component.onCompleted: slot = Math.max(rank, 0)

                    readonly property real row: Math.floor(slot / launcher.columns) - scroll.value
                    readonly property real appear: Math.max(0, Math.min(1, (launcher.reveal - 0.3 - Math.max(0, row) * 0.07) / 0.45))
                    property real presence: rank >= 0 ? 1 : 0
                    Behavior on presence {
                        enabled: launcher.visible
                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                    }

                    width: launcher.cellWidth
                    height: launcher.cellHeight
                    x: (slot % launcher.columns) * launcher.cellWidth
                    y: Math.floor(slot / launcher.columns) * launcher.cellHeight
                    Behavior on x {
                        enabled: launcher.visible
                        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
                    }
                    Behavior on y {
                        enabled: launcher.visible
                        NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
                    }
                    opacity: presence * appear
                    scale: (0.7 + 0.3 * presence) * (0.86 + 0.14 * appear)
                    visible: opacity > 0 && row > -1.5 && row < launcher.rows + 0.5

                    readonly property string iconSource: Quickshell.iconPath(modelData.icon, true)

                    Item {
                        id: icon
                        width: 46
                        height: 46
                        y: 12
                        anchors.horizontalCenter: parent.horizontalCenter
                        scale: cell.selected ? 1.12 : 1
                        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack } }

                        IconImage {
                            implicitSize: icon.width
                            visible: cell.iconSource !== ""
                            source: cell.iconSource
                            asynchronous: true
                            onStatusChanged: if (status === Image.Ready) tidy.begin()
                        }
                        // No icon in the theme: a lettered disc instead
                        Rectangle {
                            anchors.fill: parent
                            visible: cell.iconSource === ""
                            radius: width / 2
                            color: Qt.rgba(1, 1, 1, 0.14)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.2)
                            Text {
                                anchors.centerIn: parent
                                text: cell.modelData.name.trim().charAt(0).toUpperCase()
                                color: launcher.textColor
                                font.pixelSize: 20
                                font.bold: true
                            }
                        }
                    }

                    Text {
                        anchors.top: icon.bottom
                        anchors.topMargin: 7
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width - 14
                        horizontalAlignment: Text.AlignHCenter
                        text: cell.modelData.name
                        textFormat: Text.PlainText
                        color: launcher.textColor
                        opacity: cell.selected ? 1 : 0.78
                        font.pixelSize: 10
                        lineHeight: 0.95
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: cell.rank >= 0
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPositionChanged: launcher.cursor = cell.rank
                        onClicked: launcher.launch(cell.modelData)
                    }
                }
            }
        }
    }
}
