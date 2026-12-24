import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Networking

// Wi-Fi, from the icon on the bar. On the left a radar: the connection in the middle, every network
// around it as a light, nearer the stronger it is. On the right the same networks to choose from.
// NetworkManager is spoken to directly (Quickshell.Networking), without a program running for it.
Item {
    id: panel

    property real reveal: 1
    signal dismissed()

    readonly property var devices: Networking.devices.values
    readonly property var wifi: devices.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property var wired: devices.find(d => d.type === DeviceType.Wired && d.connected) ?? null
    readonly property bool on: Networking.wifiEnabled && wifi !== null
    // in steps, or the list would never lie still
    function bars(n) { return Math.max(1, Math.min(4, Math.ceil(n.signalStrength * 4))) }
    readonly property var networks: !on ? [] : wifi.networks.values.filter(n => n.name !== "").sort((a, b) =>
        b.connected - a.connected || b.known - a.known || bars(b) - bars(a) || a.name.localeCompare(b.name))
    readonly property var current: networks.find(n => n.connected) ?? null
    readonly property var busy: networks.find(n => n.stateChanging) ?? null
    property var hovered: null           // shown on both sides
    property var asking: null            // wants a password
    property var failed: null

    implicitWidth: 640
    implicitHeight: 356

    // looking for networks takes power, so only while somebody looks at them
    Binding { target: panel.wifi; property: "scannerEnabled"; value: panel.enabled && panel.on; when: panel.wifi !== null; restoreMode: Binding.RestoreNone }
    Component.onDestruction: if (wifi) wifi.scannerEnabled = false

    function reset() { asking = null; failed = null; hovered = null; list.contentY = 0; address.running = true; forceActiveFocus() }
    function appear(i) { return Math.max(0, Math.min(1, (reveal - 0.35 - i * 0.06) / 0.4)) }
    function open(n) { return n.security === WifiSecurityType.Open || n.security === WifiSecurityType.Owe }
    function company(n) { return [WifiSecurityType.Wpa2Eap, WifiSecurityType.WpaEap, WifiSecurityType.Wpa3SuiteB192, WifiSecurityType.DynamicWep, WifiSecurityType.Leap].includes(n.security) }
    function choose(n) {
        failed = null
        if (n.connected || n.stateChanging) return
        if (n.known || open(n)) { asking = null; n.connect() }
        else if (company(n)) editor()                   // needs more than a password
        else asking = asking === n ? null : n
    }
    function editor() {
        Quickshell.execDetached({ command: ["sh", "-c", 'command -v nm-connection-editor >/dev/null && exec nm-connection-editor; ' + ShellConfig.terminalScript, "sh", ShellConfig.terminal, "nmtui"], environment: ShellConfig.appEnv })
        dismissed()
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) { if (asking) { asking = null; forceActiveFocus() } else dismissed() }
        else return
        event.accepted = true
    }

    // The address, and what goes in and out
    property string ip: ""
    Process {
        id: address
        command: ["ip", "-4", "-o", "route", "get", "1.1.1.1"]      // looks it up here, sends nothing
        stdout: StdioCollector { onStreamFinished: panel.ip = (text.match(/ src (\S+)/) ?? [])[1] ?? "" }
    }
    onCurrentChanged: address.running = true
    property real down: 0
    property real up: 0
    property var before: null
    FileView {
        id: counters
        path: "/proc/net/dev"
        printErrors: false
        onLoaded: {
            const name = panel.current ? panel.wifi?.name : panel.wired?.name
            const row = text().split("\n").find(l => l.trim().startsWith(name + ":"))
            if (!row) { panel.before = null; panel.down = panel.up = 0; return }
            const v = row.slice(row.indexOf(":") + 1).trim().split(/\s+/).map(Number), now = Date.now(), b = panel.before
            if (b && now > b.at && v[0] >= b.down) {
                panel.down = (v[0] - b.down) * 1000 / (now - b.at)
                panel.up = Math.max(0, v[8] - b.up) * 1000 / (now - b.at)
            }
            panel.before = { down: v[0], up: v[8], at: now }
        }
    }
    Timer { interval: 1000; repeat: true; triggeredOnStart: true; running: panel.enabled; onTriggered: counters.reload() }
    function speed(b) { return b < 1000 ? "0 kB/s" : b < 1e6 ? Math.round(b / 1000) + " kB/s" : (b / 1e6).toFixed(1) + " MB/s" }

    // ---- the radar ----
    Item {
        id: radar
        x: 20
        y: 14
        width: 250
        height: 250
        opacity: panel.appear(0)
        scale: 0.7 + 0.3 * panel.appear(0)
        readonly property real centre: width / 2

        Repeater {
            model: 3
            Rectangle {
                required property int index
                anchors.centerIn: parent
                width: 90 + index * 76
                height: width
                radius: width / 2
                color: "transparent"
                border.width: 1
                border.color: SettingsUi.alpha(SettingsUi.accent, 0.26 - index * 0.06)
            }
        }
        // the beam
        Shape {
            anchors.fill: parent
            visible: panel.on
            preferredRendererType: Shape.CurveRenderer
            RotationAnimation on rotation { running: radar.visible && panel.enabled && panel.on; loops: Animation.Infinite; from: 0; to: 360; duration: 4200 }
            ShapePath {
                strokeWidth: -1
                fillGradient: ConicalGradient {
                    centerX: radar.centre
                    centerY: radar.centre
                    angle: 90
                    GradientStop { position: 0; color: SettingsUi.alpha(SettingsUi.accent, 0.42) }
                    GradientStop { position: 0.2; color: SettingsUi.alpha(SettingsUi.accent, 0) }
                    GradientStop { position: 1; color: SettingsUi.alpha(SettingsUi.accent, 0) }
                }
                PathAngleArc { centerX: radar.centre; centerY: radar.centre; radiusX: 121; radiusY: 121; startAngle: 0; sweepAngle: 360 }
            }
        }
        // rings running outwards from the connection, quicker while connecting
        Repeater {
            model: 3
            Rectangle {
                id: ripple
                required property int index
                property real t: 0
                anchors.centerIn: parent
                width: 58 + 120 * t
                height: width
                radius: width / 2
                color: "transparent"
                border.width: 2 * (1 - t)
                border.color: SettingsUi.accent
                opacity: panel.busy || panel.current || panel.wired ? 0.7 * (1 - t) : 0
                SequentialAnimation {
                    running: radar.visible && panel.enabled && (panel.busy !== null || panel.current !== null || panel.wired !== null)
                    PauseAnimation { duration: ripple.index * 800 }
                    NumberAnimation { target: ripple; property: "t"; from: 0; to: 1; duration: 2400; easing.type: Easing.OutQuad; loops: Animation.Infinite }
                }
            }
        }
        Repeater {
            model: ScriptModel { values: panel.networks.filter(n => !n.connected).slice(0, 18) }
            Item {
                id: blip
                required property var modelData
                // always in the same direction, so that it can be found again
                readonly property real angle: { var h = 7; for (const c of modelData.name) h = (h * 31 + c.charCodeAt(0)) % 9973; return h / 9973 * 2 * Math.PI }
                readonly property bool lit: panel.hovered === modelData || panel.busy === modelData
                Spring { id: far; omega: 6; zeta: 0.7; target: 46 + 70 * (1 - Math.min(1, blip.modelData.signalStrength)); Component.onCompleted: value = 125 }
                x: radar.centre + Math.cos(angle) * far.value
                y: radar.centre + Math.sin(angle) * far.value
                Glow { anchors.centerIn: parent; width: 16; height: 16; radius: 8; color: SettingsUi.accent; opacity: blip.lit ? 0.9 : 0.35; soft: 12; Behavior on opacity { NumberAnimation { duration: 160 } } }
                Rectangle {
                    anchors.centerIn: parent
                    width: blip.modelData.known ? 9 : 6
                    height: width
                    radius: width / 2
                    color: Qt.lighter(SettingsUi.accent, 1.5)
                    scale: blip.lit ? 1.9 : 1
                    Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack; easing.overshoot: 3 } }
                }
                MouseArea {
                    anchors.centerIn: parent
                    width: 22
                    height: 22
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: panel.hovered = containsMouse ? blip.modelData : null
                    onClicked: panel.choose(blip.modelData)
                }
            }
        }
        // the middle: Wi-Fi on and off
        Glow { anchors.centerIn: core; width: 60; height: 60; radius: 30; color: SettingsUi.accent; opacity: panel.on ? 0.6 : 0; soft: 26; Behavior on opacity { NumberAnimation { duration: 300 } } }
        Rectangle {
            id: core
            anchors.centerIn: parent
            width: 58
            height: 58
            radius: 29
            color: panel.on || panel.wired ? SettingsUi.accent : SettingsUi.mix(SettingsUi.bgTint, SettingsUi.text, 0.18)
            Behavior on color { ColorAnimation { duration: 300 } }
            scale: press.pressed ? 0.88 : press.containsMouse ? 1.08 : 1
            Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack; easing.overshoot: 3 } }
            Text {
                anchors.centerIn: parent
                text: SettingsUi.glyph(panel.on ? 0xF05A9 : panel.wired ? 0xF0200 : 0xF05AA)
                font.family: SettingsUi.iconFont
                font.pixelSize: 26
                color: panel.on || panel.wired ? Theme.colors.darkText ?? "#111111" : SettingsUi.textDim
            }
            MouseArea { id: press; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; enabled: panel.wifi !== null; onClicked: Networking.wifiEnabled = !Networking.wifiEnabled }
        }
    }
    Column {
        x: 20
        y: 270
        width: 250
        spacing: 5
        opacity: panel.appear(2)
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: panel.hovered ? panel.hovered.name : panel.busy ? panel.busy.name : panel.current ? panel.current.name : panel.wired ? Lang.t("Wired connection")
                : !panel.wifi ? Lang.t("No Wi-Fi here") : !panel.on ? Lang.t("Wi-Fi is off") : Lang.t("Not connected")
            color: SettingsUi.text
            font.family: SettingsUi.font
            font.pixelSize: 16
            font.weight: Font.DemiBold
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: panel.hovered ? Math.round(panel.hovered.signalStrength * 100) + "%" + (panel.hovered.known ? "  ·  " + Lang.t("saved") : "")
                : panel.busy ? Lang.t("Connecting…") : panel.current ? Math.round(panel.current.signalStrength * 100) + "%  ·  " + panel.ip : panel.wired ? panel.ip : ""
            color: SettingsUi.textDim
            font.family: SettingsUi.font
            font.pixelSize: 12
        }
        Text {
            width: parent.width
            visible: panel.current !== null || panel.wired !== null
            horizontalAlignment: Text.AlignHCenter
            text: "↓ " + panel.speed(panel.down) + "    ↑ " + panel.speed(panel.up)
            color: SettingsUi.accent
            font.family: SettingsUi.font
            font.pixelSize: 12
            font.features: ({ "tnum": 1 })
        }
    }

    // ---- the list ----
    Item {
        x: 290
        y: 20
        width: panel.width - x - 20
        height: 32
        opacity: panel.appear(1)
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: Lang.t("Networks") + (panel.networks.length ? "  " + panel.networks.length : "")
            color: SettingsUi.text
            font.family: SettingsUi.font
            font.pixelSize: 15
            font.weight: Font.DemiBold
        }
        Row {
            anchors.right: parent.right
            spacing: 6
            PanelButton { glyph: SettingsUi.glyph(0xF0493); onClicked: panel.editor() }
            PanelButton { visible: panel.wifi !== null; on: panel.on; text: panel.on ? Lang.t("On") : Lang.t("Off"); onClicked: Networking.wifiEnabled = !Networking.wifiEnabled }
        }
    }
    Text {
        x: 290
        width: panel.width - x - 20
        y: 160
        visible: panel.networks.length === 0
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: Networking.backend === NetworkBackendType.None ? Lang.t("NetworkManager isn't running")
            : panel.on ? Lang.t("Looking around…") : ""
        color: SettingsUi.textDim
        font.family: SettingsUi.font
        font.pixelSize: 13
    }
    Flickable {
        id: list
        x: 290
        y: 60
        width: panel.width - x - 20
        height: panel.height - y - 16
        contentHeight: rows.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: rows
            width: parent.width
            spacing: 4
            move: Transition { NumberAnimation { property: "y"; duration: 260; easing.type: Easing.OutCubic } }
            Repeater {
                model: ScriptModel { values: panel.networks }
                Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool asks: panel.asking === modelData
                    width: rows.width
                    height: 42 + (asks ? 44 : 0)
                    Behavior on height { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    opacity: panel.appear(1 + Math.min(6, index))
                    transform: Translate { x: 24 * (1 - row.opacity) + shake.value }
                    clip: true
                    Connections {
                        target: row.modelData
                        function onConnectionFailed(reason) {
                            panel.failed = row.modelData
                            shaking.restart()
                            // a saved password that is wrong can be typed again
                            if (!panel.open(row.modelData) && !panel.company(row.modelData) && (reason === ConnectionFailReason.NoSecrets || reason === ConnectionFailReason.WifiAuthTimeout)) panel.asking = row.modelData
                        }
                    }
                    QtObject { id: shake; property real value: 0 }
                    SequentialAnimation {
                        id: shaking
                        loops: 3
                        NumberAnimation { target: shake; property: "value"; to: 7; duration: 45 }
                        NumberAnimation { target: shake; property: "value"; to: -7; duration: 90 }
                        NumberAnimation { target: shake; property: "value"; to: 0; duration: 45 }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 13
                        color: row.modelData.connected ? SettingsUi.alpha(SettingsUi.accent, 0.2) : SettingsUi.alpha(SettingsUi.text, row.asks || panel.hovered === row.modelData ? 0.09 : 0.03)
                        Behavior on color { ColorAnimation { duration: 160 } }
                    }
                    MouseArea {
                        width: parent.width
                        height: 42
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: panel.hovered = containsMouse ? row.modelData : null
                        onClicked: panel.choose(row.modelData)
                    }
                    Row {
                        x: 13
                        y: 13
                        height: 16
                        spacing: 2.5
                        Repeater {
                            model: 4
                            Rectangle {
                                required property int index
                                anchors.bottom: parent.bottom
                                width: 3.5
                                height: 5 + index * 3.6
                                radius: 1.7
                                color: SettingsUi.accent
                                opacity: index < panel.bars(row.modelData) ? 1 : 0.2
                                Behavior on opacity { NumberAnimation { duration: 300 } }
                            }
                        }
                    }
                    Text {
                        x: 48
                        y: 0
                        height: 42
                        width: right.x - x - 8
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: row.modelData.name
                        color: SettingsUi.text
                        font.family: SettingsUi.font
                        font.pixelSize: 13
                        font.weight: row.modelData.connected ? Font.DemiBold : Font.Normal
                    }
                    Row {
                        id: right
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        y: 6
                        height: 30
                        spacing: 6
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: text !== ""
                            text: row.modelData.stateChanging ? "…" : panel.failed === row.modelData ? Lang.t("didn't work")
                                : row.modelData.known && !row.modelData.connected && panel.hovered !== row.modelData ? Lang.t("saved") : ""
                            color: panel.failed === row.modelData ? SettingsUi.danger : SettingsUi.textDim
                            font.family: SettingsUi.font
                            font.pixelSize: 11
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !panel.open(row.modelData) && !row.modelData.connected
                            text: SettingsUi.glyph(0xF033E)
                            color: SettingsUi.textDim
                            font.family: SettingsUi.iconFont
                            font.pixelSize: 13
                        }
                        PanelButton {
                            visible: row.modelData.connected
                            implicitHeight: 28
                            text: Lang.t("Disconnect")
                            onClicked: row.modelData.disconnect()
                        }
                    }
                    // the password
                    Rectangle {
                        x: 8
                        y: 42
                        width: parent.width - 16
                        height: 36
                        radius: 18
                        visible: row.height > 44
                        color: SettingsUi.alpha(SettingsUi.text, 0.08)
                        border.width: 1
                        border.color: SettingsUi.alpha(SettingsUi.accent, input.activeFocus ? 0.8 : 0)
                        function go() {
                            if (input.text.length < 8 && row.modelData.security !== WifiSecurityType.StaticWep) { shaking.restart(); return }
                            panel.failed = null
                            row.modelData.connectWithPsk(input.text)
                            input.text = ""
                            panel.asking = null
                            panel.forceActiveFocus()
                        }
                        id: secret
                        TextInput {
                            id: input
                            x: 15
                            width: parent.width - 88
                            height: parent.height
                            verticalAlignment: TextInput.AlignVCenter
                            clip: true
                            echoMode: eye.shown ? TextInput.Normal : TextInput.Password
                            inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                            color: SettingsUi.text
                            font.family: SettingsUi.font
                            font.pixelSize: 13
                            onAccepted: secret.go()
                            Connections { target: row; function onAsksChanged() { if (row.asks) input.forceActiveFocus(); else { input.text = ""; eye.shown = false } } }
                            Text { visible: input.text === ""; anchors.verticalCenter: parent.verticalCenter; text: Lang.t("Password"); color: SettingsUi.textDim; font: input.font }
                        }
                        Row {
                            anchors.right: parent.right
                            anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            PanelButton { id: eye; property bool shown: false; implicitHeight: 28; glyph: SettingsUi.glyph(shown ? 0xF0209 : 0xF0208); onClicked: shown = !shown }
                            PanelButton { implicitHeight: 28; on: true; glyph: SettingsUi.glyph(0xF0054); onClicked: secret.go() }
                        }
                    }
                }
            }
        }
    }
}
