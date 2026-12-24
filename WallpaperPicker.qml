import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtMultimedia

// Every wallpaper at once: slanted cards across the screen, the chosen one wide open. Super+W.
// The files come from theme-picker/themes.py ("papers"); "put" shows one and recolours the shell.
// The window only exists while it is open.
Scope {
    id: picker

    property bool open: false
    property bool shown: false              // also while it fades away
    property string fontFamily: ""

    property var papers: []                 // [{path, name, video, clip}]
    property var thumbs: ({})               // path -> [thumbnail, colour group]
    property var favourites: []
    property string current: ""
    property string filter: "all"
    property string busy: ""                // being put on
    property string queued: ""
    property bool failed: false
    property int cursor: 0

    readonly property bool italian: Qt.locale().name.startsWith("it")
    readonly property var groups: [["red", "#ff4d3d"], ["orange", "#ff9f2e"], ["yellow", "#ffd83d"], ["green", "#3ecf5a"],
                                   ["blue", "#3d9bff"], ["purple", "#9a5cff"], ["pink", "#ff72b6"], ["grey", "#a9a9a9"]]
    readonly property var items: {
        if (filter === "all") return papers
        if (filter === "live") return papers.filter(p => p.video)
        if (filter === "favourites") return papers.filter(p => favourites.includes(p.path))
        return papers.filter(p => (thumbs[p.path] ?? [])[1] === filter)
    }
    onItemsChanged: cursor = Math.max(0, Math.min(items.length - 1, cursor))

    function toggle() { if (open) close(); else show() }
    function show() {
        failed = false
        gone.stop()
        fresh = true
        lister.running = true
        shown = true
        open = true
    }
    function close() {
        open = false
        gone.restart()
    }
    property bool fresh: false              // goes to the wallpaper that is on, once the list is there
    function find() {
        const i = items.findIndex(p => p.path === current)
        if (i >= 0) cursor = i
    }
    function choose(name) {
        const at = items[cursor]?.path
        filter = name
        cursor = Math.max(0, items.findIndex(p => p.path === at))
    }
    function step(by) { if (items.length) cursor = Math.max(0, Math.min(items.length - 1, cursor + by)) }
    function turn(by) {
        const names = ["all", "live", "favourites"].concat(groups.map(g => g[0]))
        choose(names[(names.indexOf(filter) + by + names.length) % names.length])
    }
    function put(path) {
        if (!path) return
        if (busy !== "") { queued = path; return }      // the last one asked for comes next
        failed = false
        busy = path
        putter.command = ["python3", Quickshell.shellPath("theme-picker/themes.py"), "put", path]
        putter.running = true
    }
    function favourite(path) {
        if (!path) return
        favourites = favourites.includes(path) ? favourites.filter(p => p !== path) : favourites.concat(path)
        favouriteFile.setText(JSON.stringify(favourites) + "\n")
    }

    Timer { id: gone; interval: 260; onTriggered: picker.shown = false }
    FileView {
        id: favouriteFile
        path: Quickshell.env("HOME") + "/.cache/theme/favourites.json"
        printErrors: false
        onLoaded: { try { const list = JSON.parse(text()); if (Array.isArray(list)) picker.favourites = list } catch (e) {} }
    }
    Process {
        id: lister
        command: ["python3", Quickshell.shellPath("theme-picker/themes.py"), "papers"]
        stdout: SplitParser {
            onRead: line => {
                var m
                try { m = JSON.parse(line) } catch (e) { return }
                if (m.papers) {
                    picker.current = m.current
                    picker.thumbs = Object.assign({}, picker.thumbs, m.thumbs)
                    if (JSON.stringify(m.papers) !== JSON.stringify(picker.papers)) picker.papers = m.papers
                    if (picker.fresh) { picker.fresh = false; picker.find() }
                } else if (m.path) {
                    late[m.path] = [m.thumb, m.group]
                    if (!batch.running) batch.start()
                } else if (m.error) console.warn("wallpapers:", m.error)
            }
            property var late: ({})
        }
    }
    // new thumbnails arrive one by one, but the cards are worked out for several together
    Timer {
        id: batch
        interval: 150
        onTriggered: {
            picker.thumbs = Object.assign({}, picker.thumbs, lister.stdout.late)
            lister.stdout.late = {}
        }
    }
    Process {
        id: putter
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text)
                    if (!result.ok) throw new Error(result.error || "it didn't work")
                    picker.current = picker.busy
                } catch (e) {
                    picker.failed = true
                    console.warn("wallpapers:", e.message)
                }
                picker.busy = ""
                const next = picker.queued
                picker.queued = ""
                if (next && next !== picker.current) picker.put(next)
            }
        }
    }

    LazyLoader {
        active: picker.shown

        PanelWindow {
            id: win
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "gentoolarp-papers"
            WlrLayershell.keyboardFocus: picker.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            mask: Region { item: picker.open ? stage : null }
            color: "transparent"

            // sizes are for 1080p, others follow
            readonly property real unit: Math.max(0.6, Math.min(2, Math.min(width / 1920, height / 1080)))
            readonly property real bigWidth: 600 * unit
            readonly property real bigHeight: 450 * unit
            readonly property real slant: -0.35
            // the pictures are cut upright inside slanted cards, so they reach further out
            readonly property real pictureWidth: bigWidth + bigHeight * Math.abs(slant) + 40 * unit

            property bool ready: false
            Component.onCompleted: { roll.snap(); Qt.callLater(() => ready = true) }
            readonly property bool here: ready && picker.open

            function sideWidth(d) { return 192 * unit * Math.max(0.58, Math.pow(0.88, Math.max(0, d - 1))) }
            function sideHeight(d) { return 420 * unit * Math.max(0.62, Math.pow(0.9, Math.max(0, d - 1))) }
            // how far from the middle a card is that is d places away, with every card in between
            readonly property var stops: {
                const out = [0]
                for (var k = 1; k < 12; k++)
                    out.push(out[k - 1] + ((k === 1 ? bigWidth : sideWidth(k - 1)) + sideWidth(k)) / 2 + 4 * unit)
                return out
            }
            function place(d) {
                const k = Math.min(10, Math.floor(d))
                return stops[k] + (stops[k + 1] - stops[k]) * (d - k)
            }

            Item {
                id: stage
                anchors.fill: parent
                focus: true
                Keys.onPressed: event => {
                    event.accepted = true
                    const far = event.modifiers & Qt.ShiftModifier ? 5 : 1
                    switch (event.key) {
                    case Qt.Key_Escape: picker.close(); break
                    case Qt.Key_Left: case Qt.Key_H: picker.step(-far); break
                    case Qt.Key_Right: case Qt.Key_L: picker.step(far); break
                    case Qt.Key_PageUp: picker.step(-8); break
                    case Qt.Key_PageDown: picker.step(8); break
                    case Qt.Key_Home: picker.step(-1e6); break
                    case Qt.Key_End: picker.step(1e6); break
                    case Qt.Key_Tab: picker.turn(1); break
                    case Qt.Key_Backtab: picker.turn(-1); break
                    case Qt.Key_F: picker.favourite(picker.items[picker.cursor]?.path); break
                    case Qt.Key_R: picker.cursor = Math.floor(Math.random() * picker.items.length); break
                    case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: picker.put(picker.items[picker.cursor]?.path); break
                    default: event.accepted = false
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    color: "black"
                    opacity: win.here ? 0.22 : 0
                    Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                }
                MouseArea {
                    property real travel: 0
                    anchors.fill: parent
                    onClicked: picker.close()
                    onWheel: event => {
                        travel += Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y) ? event.angleDelta.x : event.angleDelta.y
                        const steps = Math.trunc(travel / 120)
                        travel -= steps * 120
                        if (steps) picker.step(-steps)
                    }
                }

                Spring { id: roll; target: picker.cursor; omega: 13; zeta: 0.95 }
                // far away (another filter, Home and End) it doesn't fly past everything
                Connections {
                    target: picker
                    function onCursorChanged() {
                        const gap = roll.value - picker.cursor
                        if (Math.abs(gap) > 9) roll.value = picker.cursor + Math.sign(gap) * 4
                    }
                }

                Item {
                    id: cards
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 20 * win.unit
                    width: parent.width
                    height: win.bigHeight
                    opacity: win.here ? 1 : 0
                    scale: win.here ? 1 : 0.94
                    Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: picker.open ? 650 : 250; easing.type: picker.open ? Easing.OutQuint : Easing.InCubic } }

                    // As many cards as fit, used again and again: hundreds of files cost no more than twenty
                    Repeater {
                        id: slots
                        model: 21
                        Item {
                            id: card
                            required property int index
                            readonly property int first: Math.round(roll.value) - 10
                            readonly property int at: first + ((index - first) % 21 + 21) % 21
                            readonly property var paper: picker.items[at] ?? null
                            readonly property var picture: paper ? picker.thumbs[paper.path] : undefined
                            readonly property real offset: at - roll.value
                            readonly property real distance: Math.abs(offset)
                            readonly property real opened: Math.max(0, 1 - distance)
                            readonly property bool chosen: paper !== null && at === picker.cursor
                            readonly property bool settled: chosen && distance < 0.02 && win.here

                            visible: paper !== null && distance < 10.5 && x < cards.width + width && x > -2 * width
                            width: { const w = win.sideWidth(Math.max(1, distance)); return w + (win.bigWidth - w) * opened }
                            height: { const h = win.sideHeight(Math.max(1, distance)); return h + (win.bigHeight - h) * opened }
                            x: cards.width / 2 + Math.sign(offset) * win.place(distance) - width / 2
                            y: (cards.height - height) / 2
                            z: 50 - distance

                            ClippingRectangle {
                                id: cut
                                anchors.fill: parent
                                radius: 10 * win.unit
                                color: Theme.colors.bgDark ?? "#222222"
                                // leaning over around its middle
                                transform: Matrix4x4 { matrix: Qt.matrix4x4(1, win.slant, 0, -win.slant * cut.height / 2, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) }

                                Item {
                                    id: upright
                                    anchors.centerIn: parent
                                    width: win.pictureWidth
                                    height: win.bigHeight
                                    transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -win.slant, 0, win.slant * upright.height / 2, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) }

                                    Image {
                                        anchors.fill: parent
                                        source: (card.picture ?? [""])[0]
                                        asynchronous: true
                                        mipmap: true
                                        fillMode: Image.PreserveAspectCrop
                                        opacity: status === Image.Ready ? 1 : 0
                                        Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                                    }
                                    // a live one moves once its card has come to rest
                                    Loader {
                                        id: moving
                                        anchors.fill: parent
                                        property bool wanted: false
                                        active: wanted && card.settled
                                        Timer {
                                            interval: 250
                                            running: card.settled && !!card.paper?.clip
                                            onTriggered: moving.wanted = true
                                        }
                                        Connections { target: card; function onSettledChanged() { if (!card.settled) moving.wanted = false } }
                                        sourceComponent: VideoOutput {
                                            id: screen
                                            fillMode: VideoOutput.PreserveAspectCrop
                                            opacity: film.position > 60 ? 1 : 0
                                            Behavior on opacity { NumberAnimation { duration: 350 } }
                                            MediaPlayer {
                                                id: film
                                                source: card.paper?.clip ?? ""
                                                videoOutput: screen
                                                loops: MediaPlayer.Infinite
                                                Component.onCompleted: play()
                                            }
                                        }
                                    }
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    color: "black"
                                    opacity: 0.28 * (1 - card.opened)
                                }
                                Rectangle {
                                    readonly property bool on: card.paper?.path === picker.current
                                    anchors.fill: parent
                                    radius: cut.radius
                                    color: "transparent"
                                    border.width: (on ? 3 : 2) * win.unit
                                    border.color: picker.failed && card.chosen ? "#ee8998" : Theme.colors.barAccent ?? "white"
                                    opacity: Math.max(card.opened, on ? 1 : 0)
                                    visible: opacity > 0.01
                                    SequentialAnimation on opacity {
                                        running: picker.busy !== "" && card.paper?.path === picker.busy
                                        loops: Animation.Infinite
                                        alwaysRunToEnd: true
                                        NumberAnimation { to: 0.25; duration: 420; easing.type: Easing.InOutSine }
                                        NumberAnimation { to: 1; duration: 420; easing.type: Easing.InOutSine }
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { picker.cursor = card.at; picker.put(card.paper?.path) }
                                }
                            }
                            // what kind it is, upright at the foot of the card
                            Text {
                                x: parent.width / 2 - width / 2 + win.slant * parent.height / 2 + 14 * win.unit
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 12 * win.unit
                                visible: !!card.paper?.video && card.opened < 0.5
                                text: "\uF04B"
                                font.family: picker.fontFamily
                                font.pixelSize: 13 * win.unit
                                color: "white"
                                style: Text.Outline
                                styleColor: "#80000000"
                            }
                            Item {      // heart
                                visible: card.opened > 0.5
                                opacity: (card.opened - 0.5) * 2
                                width: 38 * win.unit
                                height: width
                                x: parent.width - width - 14 * win.unit - win.slant * (parent.height / 2 - y - height / 2) - 6 * win.unit
                                y: 14 * win.unit
                                readonly property bool on: picker.favourites.includes(card.paper?.path)
                                Rectangle { anchors.fill: parent; radius: width / 2; color: "black"; opacity: heart.containsMouse ? 0.6 : 0.4 }
                                Text {
                                    anchors.centerIn: parent
                                    text: parent.on ? "\uF004" : "\uF08A"
                                    font.family: picker.fontFamily
                                    font.pixelSize: 16 * win.unit
                                    color: parent.on ? "#ff6b81" : "white"
                                    scale: parent.on ? 1.12 : 1
                                    Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack; easing.overshoot: 4 } }
                                }
                                MouseArea { id: heart; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: picker.favourite(card.paper?.path) }
                            }
                        }
                    }
                }

                Text {
                    anchors.centerIn: cards
                    visible: picker.items.length === 0 && !lister.running
                    text: picker.italian ? "Nessuno sfondo qui" : "No wallpapers here"
                    color: "white"
                    font.pixelSize: 18 * win.unit
                }

                // Filters, in a glass strip that drops in from the top
                Rectangle {
                    id: strip
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: win.here ? cards.y - height - 34 * win.unit : -height
                    opacity: win.here ? 1 : 0
                    Behavior on y { enabled: win.ready; NumberAnimation { duration: picker.open ? 650 : 200; easing.type: picker.open ? Easing.OutQuint : Easing.InCubic } }
                    Behavior on opacity { NumberAnimation { duration: 250 } }
                    width: filters.width + 28 * win.unit
                    height: 48 * win.unit
                    radius: height / 2
                    color: Qt.alpha(Theme.colors.bgDark ?? "#222222", 0.86)
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.12)
                    MouseArea { anchors.fill: parent }

                    Row {
                        id: filters
                        anchors.centerIn: parent
                        spacing: 8 * win.unit
                        Repeater {
                            model: [["all", picker.italian ? "Tutti" : "All"], ["live", "\uF04B  Live"], ["favourites", "\uF004  " + (picker.italian ? "Preferiti" : "Favourites")]]
                            Rectangle {
                                required property var modelData
                                readonly property bool on: picker.filter === modelData[0]
                                width: word.implicitWidth + 26 * win.unit
                                height: 32 * win.unit
                                radius: height / 2
                                color: on ? Theme.colors.barAccent ?? "white" : Qt.rgba(1, 1, 1, area.containsMouse ? 0.14 : 0.06)
                                Behavior on color { ColorAnimation { duration: 250 } }
                                Text {
                                    id: word
                                    anchors.centerIn: parent
                                    text: modelData[1]
                                    font.family: picker.fontFamily
                                    font.pixelSize: 13 * win.unit
                                    color: parent.on ? Theme.colors.darkText ?? "#111111" : Theme.colors.textPrimary ?? "white"
                                }
                                MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: picker.choose(modelData[0]) }
                            }
                        }
                        Repeater {
                            model: picker.groups
                            Item {
                                required property var modelData
                                readonly property bool on: picker.filter === modelData[0]
                                width: 26 * win.unit
                                height: 32 * win.unit
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 20 * win.unit
                                    height: width
                                    radius: width / 2
                                    color: modelData[1]
                                    border.width: parent.on ? 2.5 * win.unit : 0
                                    border.color: "white"
                                    scale: parent.on ? 1.25 : dot.containsMouse ? 1.12 : 1
                                    Behavior on scale { NumberAnimation { duration: 250; easing.type: Easing.OutQuint } }
                                }
                                MouseArea { id: dot; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: picker.choose(parent.on ? "all" : modelData[0]) }
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            leftPadding: 4 * win.unit
                            text: picker.items.length ? (picker.cursor + 1) + "/" + picker.items.length : "0"
                            font.family: picker.fontFamily
                            font.pixelSize: 12 * win.unit
                            color: Theme.colors.textSecondary ?? "white"
                        }
                    }
                }
            }
        }
    }
}
