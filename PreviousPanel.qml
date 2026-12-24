import QtQuick
import Quickshell
import Quickshell.Io

// The settings from before the shell: keep them or not, part by part. It opens by itself once, when
// there are any, and later from the logo's menu. previous.py does the work.
Item {
    id: panel

    property real reveal: 1
    signal dismissed()

    property var found: null             // what `previous.py scan` said
    property int at: 0                   // which of the sources
    property var keep: ({})
    property var apps: ({})
    property bool busy: false
    property string error: ""
    readonly property var source: found?.sources[at] ?? null
    readonly property bool empty: found !== null && found.sources.length === 0 && Object.keys(found.apps).length === 0

    readonly property var parts: [["monitors", 0xF0379, Lang.t("Screens")], ["input", 0xF030C, Lang.t("Keyboard, mouse")],
        ["binds", 0xF0633, Lang.t("Shortcuts")], ["look", 0xF03D8, Lang.t("Look")],
        ["animations", 0xF0E0F, Lang.t("Animations")], ["rules", 0xF05B2, Lang.t("Window rules")],
        ["env", 0xF0AE7, Lang.t("Environment")], ["autostart", 0xF040A, Lang.t("Autostart")]]
    readonly property var shownParts: source ? parts.filter(p => source.parts[p[0]]) : []

    implicitWidth: 560
    implicitHeight: body.height + 44

    function reset() { error = ""; scan.running = true; forceActiveFocus() }
    function appear(i) { return Math.max(0, Math.min(1, (reveal - 0.35 - i * 0.05) / 0.4)) }
    function take(data) {
        const i = Math.max(0, data.sources.findIndex(s => s.id === data.source))
        found = data
        at = i
        const s = data.sources[i]
        // the first time everything that makes sense is on already
        keep = Object.assign({}, data.asked && data.source === s?.id ? data.keep : data.defaults[s?.id] ?? {})
        apps = Object.assign({}, data.apps)
        if (!data.asked) for (const a in apps) apps[a] = true
    }
    function look(i) {
        at = i
        const s = found.sources[i]
        keep = Object.assign({}, found.asked && s.id === found.source ? found.keep : found.defaults[s.id])
    }
    function flip(part) { const k = Object.assign({}, keep); k[part] = !k[part]; keep = k }
    function flipApp(name) { const k = Object.assign({}, apps); k[name] = !k[name]; apps = k }
    function save(all) {
        if (busy) return
        const off = {}
        for (const a in apps) off[a] = false
        busy = true
        error = ""
        put.command = ["sh", "-c", 'printf %s "$2" | python3 "$1" set', "sh", Quickshell.shellPath("previous.py"),
            JSON.stringify(all ? { source: source?.id ?? "", keep: keep, apps: apps } : { source: source?.id ?? "", keep: {}, apps: off })]
        put.running = true
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) dismissed()
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) save(true)
        else return
        event.accepted = true
    }

    Process {
        id: scan
        command: ["python3", Quickshell.shellPath("previous.py"), "scan"]
        stdout: StdioCollector { onStreamFinished: { try { panel.take(JSON.parse(text)) } catch (e) { panel.error = e.message } } }
    }
    Process {
        id: put
        stdout: StdioCollector {
            onStreamFinished: {
                panel.busy = false
                try {
                    const result = JSON.parse(text)
                    panel.take(result)
                    if (!result.ok) panel.error = result.error
                    else panel.dismissed()
                } catch (e) { panel.error = Lang.t("That didn't work") }
            }
        }
    }

    Column {
        id: body
        x: 24
        y: 22
        width: parent.width - 48
        spacing: 12

        Text {
            opacity: panel.appear(0)
            text: panel.found && !panel.found.asked ? Lang.t("Keep your settings from before?") : Lang.t("Earlier settings")
            color: SettingsUi.text
            font.family: SettingsUi.font
            font.pixelSize: 19
            font.weight: Font.DemiBold
        }
        Text {
            opacity: panel.appear(1)
            width: parent.width
            wrapMode: Text.WordWrap
            text: panel.empty ? Lang.t("There are none here.")
                : Lang.t("What is on works right away, on top of the new ones. Your old files are never changed, and you can come back here from the logo.")
            color: SettingsUi.textDim
            font.family: SettingsUi.font
            font.pixelSize: 13
        }
        Flow {
            width: parent.width
            spacing: 6
            visible: (panel.found?.sources.length ?? 0) > 1
            opacity: panel.appear(2)
            Repeater {
                model: panel.found?.sources.slice(0, 4) ?? []
                PanelButton {
                    required property var modelData
                    required property int index
                    on: panel.at === index
                    text: modelData.name + "  " + Qt.formatDate(new Date(modelData.when * 1000), "d/M/yyyy")
                    onClicked: panel.look(index)
                }
            }
        }
        component Part: Item {
            id: part
            property string glyph: ""
            property string text: ""
            property string note: ""
            property bool on: false
            property int order: 0
            signal toggled()
            width: (body.width - 8) / 2
            height: 42
            opacity: panel.appear(2 + order * 0.6)
            transform: Translate { y: 14 * (1 - part.opacity) }
            scale: area.pressed ? 0.97 : 1
            Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
            Rectangle {
                anchors.fill: parent
                radius: 14
                color: part.on ? SettingsUi.alpha(SettingsUi.accent, 0.22) : SettingsUi.alpha(SettingsUi.text, area.containsMouse ? 0.08 : 0.04)
                border.width: 1
                border.color: SettingsUi.alpha(SettingsUi.accent, part.on ? 0.55 : 0)
                Behavior on color { ColorAnimation { duration: 180 } }
                Behavior on border.color { ColorAnimation { duration: 180 } }
            }
            Text { x: 13; anchors.verticalCenter: parent.verticalCenter; text: part.glyph; font.family: SettingsUi.iconFont; font.pixelSize: 16; color: part.on ? SettingsUi.accent : SettingsUi.textDim }
            Text { x: 41; anchors.verticalCenter: parent.verticalCenter; text: part.text; font.family: SettingsUi.font; font.pixelSize: 13; color: part.on ? SettingsUi.text : SettingsUi.textDim }
            Text {
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                text: part.on ? SettingsUi.glyph(0xF012C) : part.note
                font.family: part.on ? SettingsUi.iconFont : SettingsUi.font
                font.pixelSize: part.on ? 15 : 11
                color: part.on ? SettingsUi.accent : SettingsUi.textDim
            }
            MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: part.toggled() }
        }
        Grid {
            columns: 2
            spacing: 8
            Repeater {
                model: panel.shownParts
                Part {
                    required property var modelData
                    required property int index
                    order: index
                    glyph: SettingsUi.glyph(modelData[1])
                    text: modelData[2]
                    note: String(panel.source?.parts[modelData[0]] ?? "")
                    on: panel.keep[modelData[0]] === true
                    onToggled: panel.flip(modelData[0])
                }
            }
            Repeater {
                model: Object.keys(panel.found?.apps ?? {})
                Part {
                    required property string modelData
                    order: panel.shownParts.length
                    glyph: SettingsUi.glyph(0xF018D)
                    text: modelData[0].toUpperCase() + modelData.slice(1)
                    on: panel.apps[modelData] === true
                    onToggled: panel.flipApp(modelData)
                }
            }
        }
        Text {
            width: parent.width
            visible: text !== ""
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: panel.error !== "" ? Lang.t("Hyprland doesn't take part of them, so that stayed out: ") + panel.error
                : panel.found?.notes.length ? panel.found.notes.length + Lang.t(" lines have no equivalent here and are left out") : ""
            color: panel.error !== "" ? SettingsUi.danger : SettingsUi.textDim
            font.family: SettingsUi.font
            font.pixelSize: 12
        }
        Row {
            anchors.right: parent.right
            spacing: 8
            opacity: panel.appear(5)
            PanelButton { visible: !panel.empty; enabled: !panel.busy; text: panel.found?.asked ? Lang.t("Use none") : Lang.t("No, only the new ones"); onClicked: panel.save(false) }
            PanelButton { visible: !panel.empty; enabled: !panel.busy; on: true; glyph: SettingsUi.glyph(panel.busy ? 0xF0450 : 0xF012C); spinning: panel.busy; text: Lang.t("Keep these"); onClicked: panel.save(true) }
            PanelButton { visible: panel.empty; on: true; text: "OK"; onClicked: panel.dismissed() }
        }
    }
}
