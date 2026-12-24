import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

// Themes: choose one, make one from a picture or video, and change its colours. Used by the
// Settings window and the setup wizard, which bring their look (`ui`) and do the switching.
// Colours being changed are worn by the whole shell right away, but only saved with Save.
Item {
    id: studio

    required property var ui
    property var themes: []             // from themes.py list
    property string current: ""
    property bool busy: false           // the host is putting a theme on
    property real room: 460             // height for the file list
    signal picked(string name)          // put this one on
    signal changed(string name)         // themes were added or altered: list again

    property string mode: "grid"        // "grid", "browse", "edit"
    property var draft: null            // the colours being changed
    property var saved: ({})
    property string editing: ""
    property string part: ""            // the colour the wheel is on
    property var accents: []
    property string problem: ""
    property string leaving: ""         // the trash was clicked once
    readonly property bool dirty: draft !== null && JSON.stringify(draft) !== JSON.stringify(saved)
    readonly property bool working: job.running
    readonly property var entry: themes.find(t => t.name === editing) ?? null

    implicitHeight: pages.item?.implicitHeight ?? 0
    readonly property string helper: Quickshell.shellPath("theme-picker/themes.py")

    // name, the colours in the file it sets, and what it is made of while unset
    readonly property var parts: [
        { id: "accent", label: Lang.t("Accent"), keys: ["barAccent", "glowPurple"] },
        { id: "bar", label: Lang.t("Bar"), keys: ["barBackground"], or: "barAccent" },
        { id: "text", label: Lang.t("Text"), keys: ["textPrimary", "fg"] },
        { id: "pills", label: Lang.t("Pills"), keys: ["pillTeal", "ramPill", "skyBlue"] },
        { id: "ink", label: Lang.t("Text on pills"), keys: ["darkText"] },
        { id: "glow", label: Lang.t("Icons & glow"), keys: ["goodGreen", "ramGlow"] },
        { id: "panel", label: Lang.t("Windows"), keys: ["bgDark"] },
        { id: "edge", label: Lang.t("Window border"), keys: ["hyprBorderActive"], edge: true },
        { id: "warn", label: Lang.t("Warning"), keys: ["warnYellow", "yellow"] },
        { id: "crit", label: Lang.t("Critical"), keys: ["critRed", "red"] }
    ]
    function hexOf(p) { const v = String(draft?.[p.keys[0]] ?? draft?.[p.or ?? ""] ?? "#888888"); return (p.edge ? v.replace(/^rgba\(/, "") : v.replace("#", "")).slice(0, 6) }
    function put(p, hex) {
        const next = Object.assign({}, draft)
        for (const k of p.keys) next[k] = p.edge ? "rgba(" + hex + "ff)" : "#" + hex
        draft = next
    }
    function putNumber(key, v) { const next = Object.assign({}, draft); next[key] = v; draft = next }

    // the real thing changes along
    onDraftChanged: if (draft) wearSoon.restart()
    onBusyChanged: if (!busy && draft) wearSoon.restart()
    Timer { id: wearSoon; interval: 30; onTriggered: if (studio.draft && !studio.busy) wardrobe.setText(JSON.stringify(studio.draft, null, 2) + "\n") }
    FileView { id: wardrobe; path: Quickshell.shellPath("colors.json"); preload: false; atomicWrites: true; blockWrites: true; printErrors: false }

    function edit(name) {
        const t = themes.find(x => x.name === name)
        if (!t) return
        editing = name
        saved = t.colors
        draft = Object.assign({}, t.colors)
        accents = []
        part = ""
        problem = ""
        mode = "edit"
        if (current !== name) picked(name)
        if (t.wallpaper) hints.go(t.wallpaper)
    }
    // back to how it was
    function undo() {
        wearSoon.stop()
        if (draft && dirty && !busy) wardrobe.setText(JSON.stringify(saved, null, 2) + "\n")
        draft = draft ? Object.assign({}, saved) : null
    }
    function close() {
        if (dirty) undo()
        wearSoon.stop()
        draft = null
        editing = ""
        part = ""
        problem = ""
        mode = "grid"
    }
    Component.onDestruction: if (draft && dirty) wardrobe.setText(JSON.stringify(saved, null, 2) + "\n")

    // ---- themes.py --------------------------------------------------------------------------
    function run(args, then, input) {
        if (job.running) return
        problem = ""
        job.then = then
        job.input = input ?? ""
        job.command = ["python3", helper].concat(args)
        job.running = true
    }
    Process {
        id: job
        property var then
        property string input: ""
        stdinEnabled: true
        onStarted: { if (input) write(input); stdinEnabled = false }
        onRunningChanged: if (!running) stdinEnabled = true
        stdout: StdioCollector {
            onStreamFinished: {
                var r
                try { r = JSON.parse(text) } catch (e) { r = { error: Lang.t("Didn't work") } }
                if (r.error) { studio.problem = Lang.said(r.error); return }
                const then = job.then
                Qt.callLater(() => then(r))
            }
        }
    }
    Process {
        id: hints
        function go(file) { running = false; command = ["python3", studio.helper, "suggest", file]; running = true }
        stdout: StdioCollector { onStreamFinished: { try { studio.accents = JSON.parse(text).accents ?? [] } catch (e) {} } }
    }
    // a whole theme around one colour; what was set for the bar itself stays
    function around(hex) {
        run(["palette", hex.replace("#", "")], r => {
            if (!draft) return
            const next = Object.assign({}, draft, r.colors)
            for (const k of ["barBackground", "ramPill", "ramGlow"]) delete next[k]
            draft = next
        })
    }
    function add(file) {
        run(["create", file], r => { fresh = r.name; changed(r.name) })
    }
    // a new one is put on and opened as soon as the host has it in its list
    property string fresh: ""
    onThemesChanged: if (fresh && themes.some(t => t.name === fresh)) { const n = fresh; fresh = ""; Qt.callLater(() => edit(n)) }
    function save() {
        const name = editing, changes = {}
        for (const k of Object.keys(draft)) if (JSON.stringify(draft[k]) !== JSON.stringify(saved[k])) changes[k] = draft[k]
        const all = draft
        // a key that went away again is given its value from the others
        for (const k of ["barBackground", "ramPill", "ramGlow"]) if (saved[k] !== undefined && draft[k] === undefined) changes[k] = k === "barBackground" ? draft.barAccent : k === "ramPill" ? draft.pillTeal : draft.goodGreen
        run(["save", name], () => { saved = all; changed(name); close() }, JSON.stringify(changes))
    }

    // ---- choosing a file ----------------------------------------------------------------------
    property var folder: null
    property var pictures: ({})
    function look(path) { run(path ? ["browse", path] : ["browse"], r => { folder = r; pictures = ({}); mode = "browse"; thumbs.go(r.path) }) }
    Process {
        id: thumbs
        function go(path) { running = false; command = ["python3", studio.helper, "thumbs", path]; Qt.callLater(() => running = true) }
        stdout: SplitParser { onRead: line => { try { const r = JSON.parse(line); studio.fresher[r.path] = r.thumb; settle.restart() } catch (e) {} } }
    }
    property var fresher: ({})
    Timer { id: settle; interval: 60; onTriggered: { studio.pictures = Object.assign({}, studio.pictures, studio.fresher); studio.fresher = ({}) } }

    // ---- bits -------------------------------------------------------------------------------------
    component Glyph: Text { font.family: studio.ui.icons; font.pixelSize: 18; color: studio.ui.dim }
    component Word: Text { textFormat: Text.PlainText; font.family: studio.ui.font; font.pixelSize: 14; color: studio.ui.text }
    component Head: Word { font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 1.2; color: studio.ui.accent; font.capitalization: Font.AllUppercase }
    component Knob: Rectangle {
        id: knob
        property string text
        property int glyph: 0
        property bool primary: false
        property bool bad: false
        signal clicked()
        width: label.implicitWidth + (text ? 32 : 16)
        height: 34
        radius: 17
        opacity: enabled ? 1 : 0.4
        color: primary ? studio.ui.accent : studio.ui.a(bad ? studio.ui.bad : studio.ui.text, km.containsMouse ? 0.16 : 0.08)
        scale: km.pressed ? 0.95 : 1
        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
        Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        activeFocusOnTab: true
        Keys.onSpacePressed: clicked()
        Keys.onReturnPressed: clicked()
        border.width: activeFocus ? 2 : 0
        border.color: primary ? studio.ui.text : studio.ui.accent
        Row {
            id: label
            anchors.centerIn: parent
            spacing: 6
            Glyph { visible: knob.glyph > 0; anchors.verticalCenter: parent.verticalCenter; text: studio.ui.g(knob.glyph || 32); font.pixelSize: 17; color: knob.primary ? studio.ui.ink : knob.bad ? studio.ui.bad : studio.ui.text }
            Word { visible: !!knob.text; anchors.verticalCenter: parent.verticalCenter; text: knob.text; font.pixelSize: 13; font.weight: Font.DemiBold; color: knob.primary ? studio.ui.ink : studio.ui.text }
        }
        MouseArea { id: km; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: knob.clicked() }
    }

    component Round: Rectangle {
        id: rd
        property int glyph
        property bool hot: false
        signal clicked()
        width: 30; height: 30; radius: 15
        color: hot ? studio.ui.bad : Qt.rgba(0, 0, 0, rm.containsMouse ? 0.75 : 0.5)
        scale: rm.pressed ? 0.9 : 1
        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
        Glyph { anchors.centerIn: parent; text: studio.ui.g(rd.glyph); font.pixelSize: 16; color: "#ffffff" }
        MouseArea { id: rm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: rd.clicked() }
    }
    component Amount: Item {
        id: am
        property string label
        property string key
        property real usual
        width: parent.width
        height: 36
        Word { anchors.verticalCenter: parent.verticalCenter; text: am.label }
        PercentLine { ui: studio.ui; anchors.right: am.right; anchors.verticalCenter: parent.verticalCenter; value: Math.round((studio.draft?.[am.key] ?? am.usual) * 100); onMoved: v => studio.putNumber(am.key, v / 100) }
    }

    Loader {
        id: pages
        width: parent.width
        sourceComponent: studio.mode === "browse" ? browsePage : studio.mode === "edit" ? editPage : gridPage
        onLoaded: arrive.restart()
        opacity: 1
        transform: Translate { id: shift }
        ParallelAnimation {
            id: arrive
            NumberAnimation { target: pages; property: "opacity"; from: 0; to: 1; duration: 200; easing.type: Easing.OutCubic }
            NumberAnimation { target: shift; property: "y"; from: 14; to: 0; duration: 320; easing.type: Easing.OutCubic }
        }
    }

    // ---- all of them ----------------------------------------------------------------------------------
    Component {
        id: gridPage
        Item {
            id: gp
            readonly property int columns: Math.max(2, Math.floor((studio.width + 10) / 236))
            readonly property real cell: (studio.width + 10) / columns
            implicitHeight: flow.implicitHeight + 8
            Flow {
                id: flow
                x: 0
                y: 4
                width: parent.width + 11
                spacing: 0
                Repeater {
                    model: studio.themes
                    Item {
                        id: th
                        required property var modelData
                        readonly property bool on: studio.current === modelData.name
                        readonly property bool sure: studio.leaving === modelData.name
                        readonly property color raw: Qt.color(modelData.colors.barAccent)
                        readonly property color tone: Qt.hsla(raw.hslHue, raw.hslSaturation > 0 ? Math.max(raw.hslSaturation, 0.45) : 0, Math.max(raw.hslLightness, 0.6), 1)
                        width: gp.cell
                        height: width * 0.6
                        Spring { id: pick; omega: 16; zeta: 0.7; target: th.on ? 1 : 0; Component.onCompleted: snap() }
                        Rectangle {
                            anchors.fill: card
                            radius: 18
                            color: th.tone
                            opacity: 0.55 * pick.value
                            visible: opacity > 0.01
                            layer.enabled: visible
                            layer.effect: MultiEffect { blurEnabled: true; blur: 1; blurMax: 28; autoPaddingEnabled: true }
                        }
                        ClippingRectangle {
                            id: card
                            x: 0
                            y: 5
                            width: parent.width - 10
                            height: parent.height - 10
                            radius: 16
                            scale: (tm.pressed ? 0.97 : 1) * (0.97 + 0.03 * pick.value)
                            color: th.modelData.colors.bgDark
                            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
                            Rectangle {
                                anchors.fill: parent
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0; color: th.modelData.colors.bgDark }
                                    GradientStop { position: 0.55; color: th.modelData.colors.bg }
                                    GradientStop { position: 1; color: th.tone }
                                }
                            }
                            Image { anchors.fill: parent; source: th.modelData.preview; sourceSize.width: 500; asynchronous: true; fillMode: Image.PreserveAspectCrop }
                            Rectangle {
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                height: 60
                                gradient: Gradient {
                                    GradientStop { position: 0; color: "transparent" }
                                    GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.55) }
                                }
                            }
                            Word { x: 14; width: parent.width - 80; elide: Text.ElideRight; anchors.bottom: parent.bottom; anchors.bottomMargin: 11; text: th.modelData.title; font.weight: Font.DemiBold; color: "#ffffff" }
                            Row {
                                anchors { right: parent.right; bottom: parent.bottom; margins: 13 }
                                spacing: 4
                                Repeater {
                                    model: { const t = th.modelData.colors; return [t.barAccent, t.goodGreen ?? t.bg, t.pillTeal ?? t.textPrimary] }
                                    Rectangle { required property var modelData; width: 10; height: 10; radius: 5; color: modelData; border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.3) }
                                }
                            }
                            Rectangle { anchors.fill: parent; radius: 16; color: "transparent"; border.width: th.on ? 2 : 1; border.color: th.on ? th.tone : Qt.rgba(1, 1, 1, tm.containsMouse ? 0.3 : 0.12) }
                        }
                        HoverHandler { id: over; onHoveredChanged: if (!hovered && th.sure) studio.leaving = "" }
                        MouseArea { id: tm; anchors.fill: card; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: studio.picked(th.modelData.name) }
                        Row {
                            anchors { right: card.right; top: card.top; margins: 8 }
                            spacing: 6
                            opacity: over.hovered ? 1 : 0
                            visible: opacity > 0.01
                            Behavior on opacity { NumberAnimation { duration: 130 } }
                            // to the trash, on the second click
                            Round {
                                visible: th.modelData.own && !th.on
                                glyph: th.sure ? 0xF012C : 0xF01B4
                                hot: th.sure
                                onClicked: {
                                    if (!th.sure) { studio.leaving = th.modelData.name; return }
                                    studio.leaving = ""
                                    studio.run(["remove", th.modelData.name], () => studio.changed(""))
                                }
                            }
                            Round { glyph: 0xF03EB; onClicked: studio.edit(th.modelData.name) }
                        }
                    }
                }
                // one of your own
                Item {
                    width: gp.cell
                    height: width * 0.6
                    Rectangle {
                        id: plus
                        y: 5
                        width: parent.width - 10
                        height: parent.height - 10
                        radius: 16
                        scale: (pm.pressed ? 0.97 : 1) * 0.97
                        color: studio.ui.a(studio.ui.accent, pm.containsMouse || activeFocus ? 0.2 : 0.09)
                        border.width: 1
                        border.color: studio.ui.a(studio.ui.accent, pm.containsMouse || activeFocus ? 0.8 : 0.35)
                        Behavior on color { ColorAnimation { duration: 150 } }
                        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
                        activeFocusOnTab: true
                        Keys.onSpacePressed: studio.look()
                        Column {
                            anchors.centerIn: parent
                            spacing: 6
                            Glyph { anchors.horizontalCenter: parent.horizontalCenter; text: studio.ui.g(0xF0415); font.pixelSize: 30; color: studio.ui.accent }
                            Word { anchors.horizontalCenter: parent.horizontalCenter; text: Lang.t("Your own"); font.weight: Font.DemiBold }
                        }
                        MouseArea { id: pm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: studio.look() }
                    }
                }
                Word { visible: !!studio.problem; width: studio.width; topPadding: 8; wrapMode: Text.Wrap; text: studio.problem; font.pixelSize: 13; color: studio.ui.warn }
            }
        }
    }

    // ---- a picture or video for a new one -------------------------------------------------------------------
    Component {
        id: browsePage
        Column {
            width: studio.width
            spacing: 10
            Item {
                width: parent.width
                height: 36
                Knob { id: up; glyph: 0xF0141; onClicked: studio.mode = "grid"; anchors.verticalCenter: parent.verticalCenter }
                Word { x: 46; anchors.verticalCenter: parent.verticalCenter; text: Lang.t("Choose a picture or video"); font.pixelSize: 15; font.weight: Font.DemiBold }
            }
            Row {
                spacing: 6
                Repeater {
                    model: studio.folder?.places ?? []
                    Knob { required property var modelData; text: modelData[0]; onClicked: studio.look(modelData[1]) }
                }
            }
            Row {
                width: parent.width
                spacing: 6
                Knob { glyph: 0xF005D; enabled: !!studio.folder?.parent; onClicked: studio.look(studio.folder.parent) }
                ValueBox { ui: studio.ui; width: parent.width - 40; height: 34; size: 13; align: TextInput.AlignLeft; text: studio.folder?.shown ?? ""; onTyped: t => studio.look(t.trim()) }
            }
            GridView {
                id: files
                readonly property int columns: Math.max(3, Math.floor(width / 150))
                width: parent.width
                height: Math.max(160, studio.room - 138)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                cellWidth: Math.floor(width / columns)
                cellHeight: cellWidth * 0.62 + 22
                model: (studio.folder?.folders ?? []).map(f => ({ folder: f })).concat(studio.folder?.files ?? [])
                delegate: Item {
                    id: file
                    required property var modelData
                    readonly property bool dir: modelData.folder !== undefined
                    readonly property string thumb: dir ? "" : studio.pictures[modelData.path] ?? ""
                    width: files.cellWidth
                    height: files.cellHeight
                    ClippingRectangle {
                        id: frame
                        width: parent.width - 8
                        height: parent.height - 26
                        radius: 12
                        color: studio.ui.a(studio.ui.text, fm.containsMouse ? 0.12 : 0.06)
                        scale: fm.pressed ? 0.96 : fm.containsMouse ? 1 : 0.98
                        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
                        Glyph { anchors.centerIn: parent; visible: file.dir || !file.thumb; text: studio.ui.g(file.dir ? 0xF024B : file.modelData.video ? 0xF0381 : 0xF02E9); font.pixelSize: 30; color: file.dir ? studio.ui.accent : studio.ui.faint }
                        Image { anchors.fill: parent; source: file.thumb; asynchronous: true; fillMode: Image.PreserveAspectCrop; opacity: status === Image.Ready ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 200 } } }
                        Rectangle {
                            visible: !!file.modelData.video && !!file.thumb
                            anchors { right: parent.right; top: parent.top; margins: 6 }
                            width: 22; height: 22; radius: 11
                            color: Qt.rgba(0, 0, 0, 0.55)
                            Glyph { anchors.centerIn: parent; text: studio.ui.g(0xF040A); font.pixelSize: 13; color: "#ffffff" }
                        }
                        Rectangle { anchors.fill: parent; radius: 12; color: "transparent"; border.width: fm.containsMouse ? 2 : 1; border.color: fm.containsMouse ? studio.ui.accent : studio.ui.line }
                    }
                    Word { anchors { left: frame.left; right: frame.right; bottom: parent.bottom; bottomMargin: 5; leftMargin: 4 } text: file.dir ? file.modelData.folder : file.modelData.name; font.pixelSize: 11; elide: Text.ElideMiddle; color: studio.ui.dim }
                    MouseArea {
                        id: fm
                        anchors.fill: frame
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        enabled: !studio.working
                        onClicked: file.dir ? studio.look(studio.folder.path + "/" + file.modelData.folder) : studio.add(file.modelData.path)
                    }
                }
                Word { anchors.centerIn: parent; visible: files.count === 0; text: Lang.t("Nothing here"); color: studio.ui.faint }
                Rectangle {
                    anchors.fill: parent
                    visible: opacity > 0.01
                    opacity: studio.fresh || studio.working && job.command[2] === "create" ? 1 : 0
                    color: studio.ui.a(studio.ui.room, 0.7)
                    radius: 14
                    Behavior on opacity { NumberAnimation { duration: 150 } }
                    Word { anchors.centerIn: parent; text: Lang.t("Picking the colours"); font.weight: Font.DemiBold }
                }
            }
            Word { visible: !!studio.problem; width: parent.width; wrapMode: Text.Wrap; text: studio.problem; font.pixelSize: 13; color: studio.ui.warn }
        }
    }

    // ---- its colours --------------------------------------------------------------------------------------------
    Component {
        id: editPage
        Column {
            id: ep
            width: studio.width
            spacing: 12
            readonly property var chosen: studio.parts.find(p => p.id === studio.part) ?? null
            Item {
                width: parent.width
                height: 36
                Knob { glyph: 0xF0141; anchors.verticalCenter: parent.verticalCenter; onClicked: studio.close() }
                ValueBox {
                    ui: studio.ui
                    x: 42
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 42 - acts.width - 10
                    height: 34
                    plain: true
                    size: 16
                    align: TextInput.AlignLeft
                    maximumLength: 40
                    text: studio.entry?.title ?? ""
                    onTyped: t => { if (t.trim()) studio.run(["rename", studio.editing, t], () => studio.changed(studio.editing)) }
                }
                Row {
                    id: acts
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    Knob { text: Lang.t("Undo"); visible: studio.dirty; onClicked: studio.undo() }
                    Knob { text: studio.dirty ? Lang.t("Save") : Lang.t("Done"); primary: true; enabled: !studio.working && !studio.busy; onClicked: studio.dirty ? studio.save() : studio.close() }
                }
            }
            Head { text: studio.accents.length ? Lang.t("Match the wallpaper") : Lang.t("Whole theme"); topPadding: 2 }
            Row {
                spacing: 10
                Repeater {
                    model: studio.accents
                    Rectangle {
                        id: sw
                        required property string modelData
                        readonly property bool on: String(studio.draft?.barAccent ?? "").toLowerCase() === modelData.toLowerCase()
                        width: 40
                        height: 40
                        radius: 20
                        color: modelData
                        border.width: on ? 3 : 1
                        border.color: on ? "#ffffff" : Qt.rgba(1, 1, 1, 0.25)
                        scale: sm.pressed ? 0.9 : sm.containsMouse ? 1.12 : 1
                        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 } }
                        activeFocusOnTab: true
                        Keys.onSpacePressed: studio.around(modelData)
                        MouseArea { id: sm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: studio.around(sw.modelData) }
                    }
                }
                // from whatever the accent is now
                Knob { anchors.verticalCenter: parent.verticalCenter; glyph: 0xF0068; text: Lang.t("From accent"); onClicked: studio.around(studio.hexOf(studio.parts[0])) }
            }
            Head { text: Lang.t("One by one"); topPadding: 4 }
            Flow {
                width: parent.width
                spacing: 7
                Repeater {
                    model: studio.parts
                    Rectangle {
                        id: chip
                        required property var modelData
                        readonly property bool on: studio.part === modelData.id
                        width: chipRow.implicitWidth + 24
                        height: 36
                        radius: 18
                        color: studio.ui.a(on ? studio.ui.accent : studio.ui.text, on ? 0.24 : cm.containsMouse ? 0.12 : 0.06)
                        border.width: 1
                        border.color: on || activeFocus ? studio.ui.accent : "transparent"
                        Behavior on color { ColorAnimation { duration: 140 } }
                        activeFocusOnTab: true
                        Keys.onSpacePressed: studio.part = on ? "" : modelData.id
                        Row {
                            id: chipRow
                            x: 8
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            Rectangle { width: 20; height: 20; radius: 10; color: "#" + studio.hexOf(chip.modelData); border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.3) }
                            Word { anchors.verticalCenter: parent.verticalCenter; text: chip.modelData.label; font.pixelSize: 13 }
                        }
                        MouseArea { id: cm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: studio.part = chip.on ? "" : chip.modelData.id }
                    }
                }
            }
            Item {
                width: parent.width
                height: 172 * unfold.value
                visible: height > 1
                clip: true
                Spring { id: unfold; omega: 17; zeta: 0.95; target: ep.chosen ? 1 : 0; Component.onCompleted: snap() }
                ColorWheel {
                    ui: studio.ui
                    width: parent.width
                    hex: ep.chosen ? studio.hexOf(ep.chosen) : "888888"
                    onPicked: h => { if (ep.chosen) studio.put(ep.chosen, h) }
                }
            }
            Amount { label: Lang.t("Bar opacity"); key: "barBackgroundOpacity"; usual: 0.4 }
            Amount { label: Lang.t("Pill glow"); key: "barGlowOpacity"; usual: 0.6 }
            Word { visible: !!studio.problem; width: parent.width; wrapMode: Text.Wrap; text: studio.problem; font.pixelSize: 13; color: studio.ui.warn }
        }
    }
}
