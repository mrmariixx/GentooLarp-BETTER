import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io

// "About this System" page inside the morphed bar, laid out like KDE's Info
// Center page: the distro's logo (Gentoo's 3D one, Exherbo's zebrapig) over its name, version and
// website, then Software / Hardware / System facts in a form with right-aligned
// labels, and a button that copies them as text. Facts come from sysinfo.py.
Item {
    id: info

    property real reveal: 1
    property string fontFamily: ""
    signal dismissed()

    property var facts: null
    readonly property string helper: Quickshell.shellPath("sysinfo.py")
    readonly property string logo: Distro.portrait

    readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"
    readonly property color textDim: Qt.alpha(textColor, 0.68)
    readonly property color lineColor: Qt.alpha(textColor, 0.1)
    readonly property color accent: {
        const base = Qt.color(Theme.colors.barAccent ?? "#4e832c")
        return Qt.hsla(base.hslHue, Math.max(base.hslSaturation, 0.45), Math.max(base.hslLightness, 0.62), 1)
    }
    // Links read as links on any theme: the accent's hue, kept light
    readonly property color linkColor: Qt.hsla(accent.hslHue, Math.min(1, accent.hslSaturation + 0.1), 0.82, 1)
    readonly property string uiFont: "Inter"

    // x of the line between labels and values; the form is centred on the page
    readonly property real formCentre: Math.round((width - labelWidth - 300) / 2 + labelWidth)
    readonly property real labelWidth: {
        var widest = 0
        if (facts) for (const s of facts.sections) for (const r of s.rows) widest = Math.max(widest, labelMetrics.advanceWidth(r[0] + ":"))
        return Math.ceil(Math.max(120, widest))
    }
    FontMetrics { id: labelMetrics; font.family: info.uiFont; font.pixelSize: 13 }

    property real maxHeight: 2000
    readonly property bool compact: maxHeight < 830     // a short screen gets a smaller logo

    implicitWidth: 600
    implicitHeight: body.implicitHeight + 50

    function reset() {
        copied = false
        proc.running = true
        forceActiveFocus()
    }

    // KDE's "Copy" text: one "Label: value" line per fact.
    property bool copied: false
    function copyText() {
        if (!facts) return
        var lines = ["Operating System: " + facts.name + (facts.version ? " " + facts.version : "")]
        for (const s of facts.sections) {
            lines.push("")
            lines.push(s.title)
            for (const r of s.rows) lines.push(r[0] + ": " + r[1])
        }
        Quickshell.execDetached(["wl-copy", "--", lines.join("\n")])
        copied = true
        copiedTimer.restart()
    }
    Timer {
        id: copiedTimer
        interval: 1800
        onTriggered: info.copied = false
    }

    Process {
        id: proc
        command: ["python3", info.helper]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    info.facts = JSON.parse(text)
                } catch (e) {
                    console.warn("system info:", e.message)
                }
            }
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) info.dismissed()
        else if (event.key === Qt.Key_C && (event.modifiers & Qt.ControlModifier)) info.copyText()
        else return
        event.accepted = true
    }

    Column {
        id: body
        y: 26
        width: parent.width
        spacing: 0

        // The logo floats gently over a soft glow in the theme's accent
        Item {
            id: logoBox
            width: parent.width
            height: info.compact ? 78 : 150
            // Drops in with the morph, then keeps bobbing slowly
            scale: 0.8 + 0.2 * info.reveal
            opacity: info.reveal
            property real bob: 0
            SequentialAnimation on bob {
                running: info.visible
                loops: Animation.Infinite
                NumberAnimation { from: 0; to: 1; duration: 2600; easing.type: Easing.InOutSine }
                NumberAnimation { from: 1; to: 0; duration: 2600; easing.type: Easing.InOutSine }
            }

            Rectangle {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 10
                width: info.compact ? 80 : 130
                height: info.compact ? 60 : 110
                radius: height / 2
                color: info.accent
                opacity: 0.28 + 0.08 * logoBox.bob
                layer.enabled: true
                layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 64 }
            }
            Image {
                id: logoImage
                visible: info.logo !== ""
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -4 * logoBox.bob
                width: info.compact ? 72 : 140
                height: width
                source: info.logo
                sourceSize.width: 280
                sourceSize.height: 280
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
                rotation: -2 + 4 * logoBox.bob
                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: Qt.rgba(0, 0, 0, 0.45)
                    shadowBlur: 0.8
                    shadowVerticalOffset: 6
                }
            }
            // No picture for this distro: its glyph from the Nerd Font
            Text {
                visible: info.logo === ""
                anchors.centerIn: parent
                text: Distro.glyph
                font.family: info.fontFamily
                font.pixelSize: info.compact ? 56 : 96
                color: info.textColor
            }
        }

        Item { width: 1; height: 14 }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: info.facts ? info.facts.name + (info.facts.version ? "  <font color='" + info.textDim + "'>" + info.facts.version + "</font>" : "") : "…"
            textFormat: Text.StyledText
            color: info.textColor
            font.family: info.uiFont
            font.pixelSize: 22
            font.weight: Font.DemiBold
        }

        Item { width: 1; height: 4 }

        // Website, like KDE's link under the name
        Text {
            id: link
            visible: info.facts !== null && info.facts.url !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            text: info.facts ? info.facts.url.replace(/^https?:\/\//, "").replace(/\/$/, "") : ""
            textFormat: Text.PlainText
            color: info.linkColor
            font.family: info.uiFont
            font.pixelSize: 13
            font.underline: linkMouse.containsMouse
            MouseArea {
                id: linkMouse
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Quickshell.execDetached({ command: ["xdg-open", info.facts.url], environment: ShellConfig.appEnv })
                    info.dismissed()
                }
            }
        }

        Item { width: 1; height: 18 }

        Repeater {
            model: info.facts ? info.facts.sections : []

            Column {
                id: section
                required property var modelData
                required property int index
                width: body.width
                // Sections settle in one after another as the panel opens
                readonly property real step: Math.max(0, Math.min(1, info.reveal * 1.8 - 0.5 - index * 0.15))
                opacity: step
                transform: Translate { y: (1 - section.step) * 10 }

                Rectangle {
                    visible: section.index > 0
                    x: 36
                    width: parent.width - 72
                    height: 1
                    color: info.lineColor
                }
                Item { width: 1; height: section.index > 0 ? 12 : 0 }

                // Form: labels right-aligned to a centre line, values to its right
                Item {
                    width: parent.width
                    height: 22
                    Text {
                        x: info.formCentre - width
                        anchors.verticalCenter: parent.verticalCenter
                        text: section.modelData.title
                        color: info.textColor
                        font.family: info.uiFont
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                    }
                }
                Repeater {
                    model: section.modelData.rows
                    Item {
                        id: fact
                        required property var modelData
                        width: body.width
                        height: Math.max(22, value.implicitHeight + 4)
                        Text {
                            x: info.formCentre - width
                            y: 3
                            text: fact.modelData[0] + ":"
                            textFormat: Text.PlainText
                            color: info.textDim
                            font.family: info.uiFont
                            font.pixelSize: 13
                        }
                        Text {
                            id: value
                            x: info.formCentre + 10
                            y: 3
                            width: body.width - x - 28
                            text: fact.modelData[1]
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: info.textColor
                            font.family: info.uiFont
                            font.pixelSize: 13
                        }
                    }
                }
                Item { width: 1; height: 12 }
            }
        }

        Item { width: 1; height: 4 }

        // Copy to clipboard
        Item {
            width: parent.width
            height: 34
            opacity: info.facts ? 1 : 0
            Rectangle {
                id: copyButton
                anchors.horizontalCenter: parent.horizontalCenter
                width: copyRow.implicitWidth + 28
                height: 32
                radius: 16
                color: Qt.alpha(info.accent, copyMouse.containsMouse ? 0.3 : 0.18)
                border.width: 1
                border.color: Qt.alpha(info.accent, 0.55)
                scale: copyMouse.pressed ? 0.94 : 1
                Behavior on color { ColorAnimation { duration: 140 } }
                Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                Row {
                    id: copyRow
                    anchors.centerIn: parent
                    spacing: 8
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: info.copied ? String.fromCodePoint(0xF012C) : String.fromCodePoint(0xF018F)
                        font.family: info.fontFamily
                        font.pixelSize: 15
                        color: info.textColor
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: info.copied ? "Copied" : "Copy"
                        color: info.textColor
                        font.family: info.uiFont
                        font.pixelSize: 13
                    }
                }
                MouseArea {
                    id: copyMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: info.copyText()
                }
            }
        }
    }
}
