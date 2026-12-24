import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// The performance center, from the readings on the bar: what the computer is doing, how hard it may
// work, what the desktop spends on looks, and which programs take the most. Everything is read
// only while this is open.
Item {
    id: panel

    property real reveal: 1
    property var stats: null             // SystemStats
    property bool gaming: false
    signal gameMode(bool on)
    signal dismissed()

    implicitWidth: 680
    implicitHeight: 500

    function reset() { forceActiveFocus(); own.reload() }
    function appear(i) { return Math.max(0, Math.min(1, (reveal - 0.35 - i * 0.06) / 0.4)) }
    Keys.onPressed: event => {
        const byKey = { [Qt.Key_1]: 0, [Qt.Key_2]: 1, [Qt.Key_3]: 2 }[event.key]
        if (event.key === Qt.Key_Escape) dismissed()
        else if (byKey !== undefined) profiles.choose(byKey)
        else if (event.key === Qt.Key_G) gameMode(!gaming)
        else return
        event.accepted = true
    }

    // ---- readings ----
    property int gpu: -1
    property var history: ({ cpu: [], memory: [], gpu: [] })
    Timer {
        interval: 1000
        running: panel.enabled
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (gpuFile.path !== "") gpuFile.reload()
            const push = (list, v) => list.concat(Math.max(0, v) / 100).slice(-40)
            const h = panel.history
            panel.history = { cpu: push(h.cpu, panel.stats.cpu), memory: push(h.memory, panel.stats.memory), gpu: push(h.gpu, panel.gpu) }
        }
    }
    Process {
        running: true
        command: ["sh", "-c", 'for f in /sys/class/drm/card*/device/gpu_busy_percent; do [ -r "$f" ] && echo "$f" && break; done']
        stdout: StdioCollector { onStreamFinished: gpuFile.path = text.trim() }
    }
    FileView { id: gpuFile; printErrors: false; onLoaded: panel.gpu = parseInt(text()) || 0 }
    property int ownMemory: 0
    FileView {      // this shell itself
        id: own
        path: "/proc/self/smaps_rollup"
        printErrors: false
        onLoaded: panel.ownMemory = Math.round((parseInt((text().match(/^Pss:\s+(\d+)/m) ?? [])[1]) || 0) / 1024)
    }
    Timer { interval: 4000; repeat: true; running: panel.enabled; onTriggered: own.reload() }

    // ---- programs ----
    property bool byMemory: false
    property var programs: []            // [{name, cpu, memory, pids}]
    property string armed: ""            // a second click ends it
    Timer { id: disarm; interval: 3000; onTriggered: panel.armed = "" }
    Process {
        id: top
        running: panel.enabled
        property int cores: 1
        property var found: null
        // somebody's own top settings would change the columns
        environment: ({ HOME: "/proc", XDG_CONFIG_HOME: "/proc", LC_ALL: "C" })
        command: ["sh", "-c", 'nproc; exec top -b -d 2 -w 160 -u "$(id -u)"']
        stdout: SplitParser {
            onRead: line => {
                const f = line.trim().split(/\s+/)
                if (f.length === 1 && /^\d+$/.test(f[0])) top.cores = parseInt(f[0])
                else if (f[0] === "PID") top.found = {}
                else if (f[0] === "top" && top.found) {
                    panel.sorted = Object.values(top.found)
                    top.found = null
                } else if (top.found && f.length >= 12) {
                    const name = f.slice(11).join(" ")
                    // not what holds the desktop up, and not what is looking
                    if (/^(top|sh|systemd|\(sd-pam\)|dbus-|Hyprland|start-hyprland|qs|quickshell|Xwayland|pipewire|wireplumber|cava)/.test(name)) return
                    const e = top.found[name] ?? (top.found[name] = { name: name, cpu: 0, memory: 0, pids: [] })
                    e.cpu += parseFloat(f[8]) / top.cores
                    e.memory += Math.max(0, panel.size(f[5]) - panel.size(f[6]))       // without what it shares with others
                    e.pids.push(f[0])
                }
            }
        }
    }
    function size(t) { const n = parseFloat(t); return t.endsWith("g") ? n * 1024 : t.endsWith("m") ? n : n / 1024 }     // MiB
    property var sorted: []
    onSortedChanged: rank()
    onByMemoryChanged: rank()
    function rank() { programs = sorted.slice().sort((a, b) => byMemory ? b.memory - a.memory : b.cpu - a.cpu || b.memory - a.memory).slice(0, 5) }
    function end(p) {
        if (armed !== p.name) { armed = p.name; disarm.restart(); return }
        armed = ""
        Quickshell.execDetached(["kill"].concat(p.pids))
    }

    // ---- dials ----
    component Dial: Item {
        id: dial
        property string title: ""
        property int value: 0            // percent
        property string text: value + "%"
        property string note: ""
        property var trail: []
        property int order: 0
        readonly property color tint: value > 85 ? SettingsUi.danger : value > 60 ? SettingsUi.warn : SettingsUi.accent
        width: 150
        height: 176
        opacity: panel.appear(order)
        scale: 0.75 + 0.25 * panel.appear(order)
        Spring { id: turn; omega: 7; zeta: 0.85; target: panel.appear(dial.order) > 0.5 ? Math.max(0, Math.min(1, dial.value / 100)) : 0 }
        Glow { x: 25; y: 10; width: 100; height: 100; radius: 50; color: dial.tint; opacity: 0.08 + 0.3 * turn.value; soft: 34 }
        Shape {
            x: 20
            y: 5
            width: 110
            height: 110
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: 9
                strokeColor: SettingsUi.alpha(SettingsUi.text, 0.09)
                fillColor: SettingsUi.alpha(SettingsUi.bgTint, 0.35)
                capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: 55; centerY: 55; radiusX: 49; radiusY: 49; startAngle: 135; sweepAngle: 270 }
            }
            ShapePath {
                strokeWidth: 9
                strokeColor: dial.tint
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                Behavior on strokeColor { ColorAnimation { duration: 400 } }
                PathAngleArc { centerX: 55; centerY: 55; radiusX: 49; radiusY: 49; startAngle: 135; sweepAngle: 270 * Math.max(0.004, turn.value) }
            }
        }
        Text {
            x: 0
            y: 42
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: dial.text
            color: SettingsUi.text
            font.family: SettingsUi.font
            font.pixelSize: 22
            font.weight: Font.DemiBold
            font.features: ({ "tnum": 1 })
        }
        Text {
            y: 92
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: dial.title
            color: SettingsUi.textDim
            font.family: SettingsUi.font
            font.pixelSize: 11
            font.weight: Font.DemiBold
        }
        // the last forty seconds
        Shape {
            x: 15
            y: 124
            width: 120
            height: 26
            visible: dial.trail.length > 1
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: 1.6
                strokeColor: dial.tint
                fillColor: "transparent"
                joinStyle: ShapePath.RoundJoin
                PathPolyline { path: dial.trail.map((v, i) => Qt.point(120 - (dial.trail.length - 1 - i) * 120 / 39, 25 - 24 * v)) }
            }
        }
        Text {
            y: 156
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: dial.note
            color: SettingsUi.textDim
            font.family: SettingsUi.font
            font.pixelSize: 11
        }
    }
    Row {
        x: 20
        y: 20
        spacing: (panel.width - 40 - 4 * 150) / 3
        Dial { order: 0; title: "CPU"; value: panel.stats?.cpu ?? 0; trail: panel.history.cpu }
        Dial { order: 1; title: "RAM"; value: panel.stats?.memory ?? 0; trail: panel.history.memory; note: panel.stats ? panel.stats.memoryUsed.toFixed(1) + " / " + panel.stats.memoryTotal.toFixed(1) + " GiB" : "" }
        Dial { order: 2; title: "GPU"; value: Math.max(0, panel.gpu); text: panel.gpu < 0 ? "–" : panel.gpu + "%"; trail: panel.gpu < 0 ? [] : panel.history.gpu }
        Dial { order: 3; title: Lang.t("HEAT"); value: panel.stats?.hasTemp ? panel.stats.temperature : 0; text: panel.stats?.hasTemp ? panel.stats.temperature + "°" : "–"
            readonly property var battery: UPower.displayDevice
            note: battery?.ready && battery.isLaptopBattery && Math.abs(battery.changeRate) > 0.1 ? Math.abs(battery.changeRate).toFixed(1) + " W" : "" }
    }

    // ---- how hard it may work ----
    Item {
        id: profiles
        x: 20
        y: 210
        width: panel.width - 40
        height: 46
        opacity: panel.appear(4)
        readonly property var names: [[PowerProfile.PowerSaver, 0xF032A, Lang.t("Power saver")], [PowerProfile.Balanced, 0xF05D1, Lang.t("Balanced")], [PowerProfile.Performance, 0xF14DE, Lang.t("Performance")]]
            .filter(p => p[0] !== PowerProfile.Performance || PowerProfiles.hasPerformanceProfile)
        readonly property int at: Math.max(0, names.findIndex(p => p[0] === PowerProfiles.profile))
        function choose(i) { if (names[i]) PowerProfiles.profile = names[i][0] }
        Rectangle { anchors.fill: parent; radius: 23; color: SettingsUi.alpha(SettingsUi.text, 0.06) }
        Spring { id: slide; omega: 17; zeta: 0.72; target: profiles.at; Component.onCompleted: snap() }
        Rectangle {
            readonly property real each: (profiles.width - 8) / profiles.names.length
            readonly property real stretch: Math.min(30, Math.abs(slide.velocity) * 4)
            x: 4 + slide.value * each - stretch / 2
            y: 4
            width: each + stretch
            height: 38
            radius: 19
            color: SettingsUi.accent
        }
        Row {
            x: 4
            Repeater {
                model: profiles.names
                Item {
                    id: choice
                    required property var modelData
                    required property int index
                    width: (profiles.width - 8) / profiles.names.length
                    height: 46
                    Row {
                        anchors.centerIn: parent
                        spacing: 8
                        Text { anchors.verticalCenter: parent.verticalCenter; text: SettingsUi.glyph(choice.modelData[1]); font.family: SettingsUi.iconFont; font.pixelSize: 17; color: word.color }
                        Text {
                            id: word
                            anchors.verticalCenter: parent.verticalCenter
                            text: choice.modelData[2]
                            font.family: SettingsUi.font
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            color: profiles.at === choice.index ? Theme.colors.darkText ?? "#111111" : SettingsUi.text
                            Behavior on color { ColorAnimation { duration: 200 } }
                        }
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: profiles.choose(choice.index) }
                }
            }
        }
    }

    // ---- what the desktop spends on looks ----
    component Toggle: Item {
        id: toggle
        property string glyph: ""
        property string text: ""
        property string note: ""
        property bool on: false
        signal toggled()
        width: 300
        height: 38
        Rectangle { anchors.fill: parent; radius: 13; color: SettingsUi.alpha(SettingsUi.text, area.containsMouse ? 0.08 : 0.035); Behavior on color { ColorAnimation { duration: 150 } } }
        Text { x: 12; anchors.verticalCenter: parent.verticalCenter; text: toggle.glyph; font.family: SettingsUi.iconFont; font.pixelSize: 16; color: toggle.on ? SettingsUi.accent : SettingsUi.textDim }
        Text { id: name; x: 40; anchors.verticalCenter: parent.verticalCenter; text: toggle.text; font.family: SettingsUi.font; font.pixelSize: 13; color: SettingsUi.text }
        Text { anchors.left: name.right; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter; text: toggle.note; font.family: SettingsUi.font; font.pixelSize: 11; color: SettingsUi.textDim }
        Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            width: 36
            height: 20
            radius: 10
            color: toggle.on ? SettingsUi.accent : SettingsUi.alpha(SettingsUi.text, 0.16)
            Behavior on color { ColorAnimation { duration: 200 } }
            Rectangle {
                width: 14
                height: 14
                radius: 7
                y: 3
                x: toggle.on ? 19 : 3
                color: "white"
                Behavior on x { NumberAnimation { duration: 240; easing.type: Easing.OutBack } }
            }
        }
        MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: toggle.toggled() }
    }
    Column {
        x: 20
        y: 270
        spacing: 5
        opacity: panel.appear(5)
        Toggle { glyph: SettingsUi.glyph(0xF0EB5); text: Lang.t("Game mode"); note: "G"; on: panel.gaming; onToggled: { panel.dismissed(); panel.gameMode(!panel.gaming) } }
        Toggle { glyph: SettingsUi.glyph(0xF0E09); text: Lang.t("Live wallpaper"); on: ShellConfig.liveWallpaper; onToggled: ShellConfig.set("liveWallpaper", !on) }
        Toggle { glyph: SettingsUi.glyph(0xF00B5); text: Lang.t("Blur"); on: ShellConfig.blur; onToggled: ShellConfig.set("blur", !on) }
        Toggle { glyph: SettingsUi.glyph(0xF0E0F); text: Lang.t("Window animations"); on: ShellConfig.animations; onToggled: ShellConfig.set("animations", !on) }
        Toggle { glyph: SettingsUi.glyph(0xF032A); text: Lang.t("Light bar"); note: Lang.t("no wave"); on: ShellConfig.lite; onToggled: ShellConfig.set("lite", !on) }
    }

    // ---- who takes the most ----
    Item {
        x: 340
        y: 270
        width: 320
        height: 210
        opacity: panel.appear(6)
        Text { y: 5; text: Lang.t("Programs"); color: SettingsUi.text; font.family: SettingsUi.font; font.pixelSize: 13; font.weight: Font.DemiBold }
        Row {
            anchors.right: parent.right
            spacing: 4
            PanelButton { implicitHeight: 26; text: "CPU"; on: !panel.byMemory; onClicked: panel.byMemory = false }
            PanelButton { implicitHeight: 26; text: "RAM"; on: panel.byMemory; onClicked: panel.byMemory = true }
        }
        Text { y: 90; width: parent.width; horizontalAlignment: Text.AlignHCenter; visible: panel.programs.length === 0; text: "…"; color: SettingsUi.textDim; font.pixelSize: 16 }
        Column {
            y: 34
            width: parent.width
            spacing: 2
            Repeater {
                model: 5
                Item {
                    id: row
                    required property int index
                    readonly property var p: panel.programs[index] ?? null
                    readonly property bool isArmed: p !== null && panel.armed === p.name
                    readonly property real share: !p ? 0 : panel.byMemory ? p.memory / 1024 / Math.max(1, panel.stats?.memoryTotal ?? 16) : p.cpu / 100
                    width: parent.width
                    height: 32
                    visible: p !== null
                    HoverHandler { id: over }
                    Rectangle { anchors.fill: parent; radius: 10; color: SettingsUi.alpha(row.isArmed ? SettingsUi.danger : SettingsUi.text, row.isArmed ? 0.2 : 0.035) }
                    Rectangle {
                        width: Math.max(height, parent.width * Math.min(1, row.share))
                        height: parent.height
                        radius: 10
                        color: SettingsUi.alpha(SettingsUi.accent, 0.22)
                        visible: !row.isArmed
                        Behavior on width { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
                    }
                    Text {
                        x: 11
                        width: 170
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: row.isArmed ? Lang.t("End ") + row.p.name + "?" : row.p?.name ?? ""
                        color: row.isArmed ? SettingsUi.danger : SettingsUi.text
                        font.family: SettingsUi.font
                        font.pixelSize: 12
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 38
                        anchors.verticalCenter: parent.verticalCenter
                        text: !row.p ? "" : panel.byMemory ? (row.p.memory < 1024 ? Math.round(row.p.memory) + " MB" : (row.p.memory / 1024).toFixed(1) + " GB") : row.p.cpu.toFixed(1) + "%"
                        color: SettingsUi.textDim
                        font.family: SettingsUi.font
                        font.pixelSize: 12
                        font.features: ({ "tnum": 1 })
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: SettingsUi.glyph(0xF0156)
                        opacity: over.hovered || row.isArmed ? 1 : 0.25
                        color: row.isArmed ? SettingsUi.danger : SettingsUi.textDim
                        font.family: SettingsUi.iconFont
                        font.pixelSize: 14
                        MouseArea { anchors.fill: parent; anchors.margins: -8; cursorShape: Qt.PointingHandCursor; onClicked: if (row.p) panel.end(row.p) }
                    }
                }
            }
        }
    }
    Text {
        anchors.right: parent.right
        anchors.rightMargin: 20
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        visible: panel.ownMemory > 0
        opacity: panel.appear(7)
        text: Lang.t("This shell: ") + panel.ownMemory + " MB"
        color: SettingsUi.textDim
        font.family: SettingsUi.font
        font.pixelSize: 11
    }
}
