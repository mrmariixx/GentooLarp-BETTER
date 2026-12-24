import QtQuick
import Quickshell

// Dropdown under the distro logo, in the tray menus' smoked glass: System info,
// App menu, Settings (opens the separate settings.qml window), and a "Shut down…"
// row that expands in place into Power off, Restart and Log out. All three need a
// second click (or Enter) within 3s, so a stray click never ends the session.
// Keyboard: ↑/↓, Enter, →/← expand/collapse the power rows, Esc.
Item {
    id: menu

    property string fontFamily: ""
    property real topY: 44                   // card top, in window coordinates

    property bool opened: false
    property real anchorX: 0
    property bool expanded: false
    property int cursor: -1
    property string armed: ""                // power action waiting for its second click

    signal systemInfo()
    signal appMenu()
    signal performance()
    signal previous()

    readonly property Item panel: card       // for the bar's input mask
    readonly property real shown: openness.value
    readonly property real maxHeight: topY + 460

    readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"
    readonly property color textDim: Qt.alpha(textColor, 0.62)
    readonly property color textFaint: Qt.alpha(textColor, 0.38)
    readonly property color hoverColor: Qt.alpha(textColor, 0.06)
    readonly property color lineColor: Qt.alpha(textColor, 0.08)
    readonly property color bgTint: Qt.color(Theme.colors.bgDark ?? "#101010")
    readonly property color red: {
        const base = Qt.color(Theme.colors.critRed ?? "#d60404")
        return Qt.hsla(base.hslHue, Math.max(base.hslSaturation, 0.6), Math.max(base.hslLightness, 0.6), 1)
    }
    readonly property string uiFont: "Inter"

    // Rows in keyboard order; the power ones only count while expanded.
    readonly property var actions: [
        { id: "info",     label: Lang.t("System info"),    glyph: String.fromCodePoint(0xF02FD) },
        { id: "apps",     label: Lang.t("App menu"),       glyph: String.fromCodePoint(0xF003B) },
        { id: "performance", label: Lang.t("Performance"),  glyph: String.fromCodePoint(0xF04C5) },
        { id: "previous", label: Lang.t("Earlier settings"), glyph: String.fromCodePoint(0xF02DA) },
        { id: "settings", label: Lang.t("Settings"),       glyph: String.fromCodePoint(0xF0493) },
        { id: "power",    label: Lang.t("Shut down…"),     glyph: String.fromCodePoint(0xF0425) },
        { id: "poweroff", label: Lang.t("Power off"),      glyph: String.fromCodePoint(0xF0425), confirm: Lang.t("Power off?") },
        { id: "reboot",   label: Lang.t("Restart"),        glyph: String.fromCodePoint(0xF0709), confirm: Lang.t("Restart?") },
        { id: "logout",   label: Lang.t("Log out"),        glyph: String.fromCodePoint(0xF0343), confirm: Lang.t("Log out?") }
    ]
    readonly property int powerRow: 5        // "Shut down…"; what comes after it is folded into it
    readonly property int navCount: expanded ? actions.length : powerRow + 1

    function toggle(x) {
        if (opened) close()
        else open(x)
    }
    function open(x) {
        const fresh = !opened || openness.value < 0.3
        anchorX = x
        expanded = false
        armed = ""
        cursor = -1
        opened = true
        keys.forceActiveFocus()
        if (fresh) {
            openness.value = Math.min(openness.value, 0.4)
            reveal.snap()
            Qt.callLater(() => { w.snap(); xs.snap() })
        }
    }
    function close() {
        opened = false
        armed = ""
    }

    function setExpanded(on) {
        expanded = on
        armed = ""
        if (!on && cursor > powerRow) cursor = powerRow
    }

    function run(command) { Quickshell.execDetached(command) }

    function activate(i) {
        const a = actions[i]
        if (!a || (i > powerRow && !expanded)) return
        switch (a.id) {
        case "info": close(); systemInfo(); return
        case "apps": close(); appMenu(); return
        case "performance": close(); performance(); return
        case "previous": close(); previous(); return
        case "settings": close(); openSettings(); return
        case "power": setExpanded(!expanded); return
        }
        // Power off / Restart / Log out: the first click arms, the second runs.
        if (armed !== a.id) {
            armed = a.id
            disarm.restart()
            return
        }
        armed = ""
        close()
        if (a.id === "poweroff" || a.id === "reboot") run(["sh", "-c", powerScript, "sh", a.id])
        // Quits Hyprland, which ends the session and
        // drops back to whatever started it (a display manager's greeter or the TTY)
        else if (a.id === "logout") run(Hypr.logoutCommand)
    }
    // systemd's loginctl has no power verbs and elogind has no systemctl.
    readonly property string powerScript: '[ -d /run/systemd/system ] && exec systemctl "$1"; exec loginctl "$1"'
    // The settings window is its own Quickshell process (settings.qml next to shell.qml):
    // raise it if it's already open, start it otherwise.
    readonly property string settingsPath: Quickshell.shellPath("settings.qml")   // Qt.resolvedUrl gives qs:@/… here
    function openSettings() {
        run(["sh", "-c", 'qs -p "$1" ipc call settings raise >/dev/null 2>&1 || MALLOC_CONF=narenas:1,background_thread:true,dirty_decay_ms:1000,muzzy_decay_ms:0 exec qs -p "$1" -d >/dev/null 2>&1', "sh", settingsPath])
    }

    function move(step) {
        const n = navCount
        cursor = cursor < 0 ? (step > 0 ? 0 : n - 1) : (cursor + step + n) % n
    }

    Timer {
        id: disarm
        interval: 3000
        onTriggered: menu.armed = ""
    }
    // Moving to another row cancels a pending confirmation.
    onCursorChanged: if (armed !== "" && (cursor < 0 || actions[cursor].id !== armed)) armed = ""

    Spring { id: openness; omega: 22; zeta: 0.82; target: menu.opened ? 1 : 0 }
    Spring { id: reveal; omega: 20; zeta: 0.92; target: menu.expanded ? 1 : 0 }

    FontMetrics { id: metrics; font.family: menu.uiFont; font.pixelSize: 14 }
    readonly property real menuWidth: {
        var widest = 0
        for (const a of actions) widest = Math.max(widest, metrics.advanceWidth(a.confirm ?? a.label) + (actions.indexOf(a) > powerRow ? 14 : 0))
        return Math.round(Math.max(230, Math.min(340, widest + 80)))
    }

    Spring { id: w; omega: 20; zeta: 0.9; target: menu.menuWidth }
    Spring { id: xs; omega: 20; zeta: 0.9; target: Math.max(6, Math.min(menu.width - w.target - 6, menu.anchorX - 24)) }

    Item {
        id: keys
        focus: menu.opened
        Keys.onPressed: event => {
            event.accepted = true
            switch (event.key) {
            case Qt.Key_Escape:
                if (menu.armed !== "") menu.armed = ""
                else menu.close()
                break
            case Qt.Key_Up: case Qt.Key_K: case Qt.Key_Backtab: menu.move(-1); break
            case Qt.Key_Down: case Qt.Key_J: case Qt.Key_Tab: menu.move(1); break
            case Qt.Key_Right: case Qt.Key_L:
                if (menu.cursor === menu.powerRow && !menu.expanded) {
                    menu.setExpanded(true)
                    menu.cursor = menu.powerRow + 1
                }
                break
            case Qt.Key_Left: case Qt.Key_H:
                if (menu.expanded && menu.cursor >= menu.powerRow) {
                    menu.setExpanded(false)
                    menu.cursor = menu.powerRow
                }
                break
            case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space:
                if (!event.isAutoRepeat) menu.activate(menu.cursor)    // holding it must not confirm
                break
            default: event.accepted = false
            }
        }
    }

    Item {
        id: card
        x: xs.value
        y: menu.topY
        width: w.value
        height: col.implicitHeight + 12
        visible: openness.value > 0.01
        transformOrigin: Item.TopLeft
        scale: 0.86 + 0.14 * openness.value
        opacity: Math.min(1, openness.value * 1.4)

        Rectangle {
            anchors.fill: parent
            radius: 16
            color: Qt.alpha(Qt.darker(menu.bgTint, 3), 0.6)
        }
        Rectangle {
            anchors.fill: parent
            radius: 16
            color: "transparent"
            border.width: 1
            border.color: Qt.alpha(menu.textColor, 0.12)
        }

        Column {
            id: col
            x: 6
            y: 6
            width: card.width - 12

            Row_ { index: 0 }
            Row_ { index: 1 }
            Row_ { index: 2 }
            Row_ { index: 3 }
            Row_ { index: 4 }
            Item {
                width: parent.width
                height: 9
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width - 16
                    height: 1
                    color: menu.lineColor
                }
            }
            Row_ { index: 5 }

            // The power rows: the box grows with the spring and they drop in one by one
            Item {
                id: sub
                width: parent.width
                height: subCol.implicitHeight * reveal.value
                visible: reveal.value > 0.002
                clip: true

                Column {
                    id: subCol
                    width: parent.width
                    Row_ { index: 6; indent: 14 }
                    Row_ { index: 7; indent: 14 }
                    Row_ { index: 8; indent: 14 }
                }
            }
        }
    }

    component Row_: Item {
        id: row
        property int index: 0
        property real indent: 0
        readonly property var action: menu.actions[index]
        readonly property bool lit: menu.cursor === index
        readonly property bool isArmed: menu.armed === action.id
        readonly property bool isPower: action.id === "power"
        // Staggered drop-in of the power rows as the box opens
        readonly property real step: index > menu.powerRow ? Math.max(0, Math.min(1, reveal.value * 1.6 - (index - menu.powerRow - 1) * 0.16)) : 1

        width: parent ? parent.width : 0
        height: 38
        opacity: step
        transform: Translate { y: (1 - row.step) * -8 }

        Rectangle {
            anchors.fill: parent
            radius: 10
            color: row.isArmed ? Qt.alpha(menu.red, 0.2) : menu.hoverColor
            opacity: row.lit || row.isArmed ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 100 } }
            Behavior on color { ColorAnimation { duration: 160 } }
        }

        Text {
            id: glyph
            x: 10 + row.indent
            width: 18
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignHCenter
            text: row.action.glyph
            font.family: menu.fontFamily
            font.pixelSize: 16
            color: row.isArmed ? menu.red : menu.textDim
            Behavior on color { ColorAnimation { duration: 160 } }
        }

        Text {
            anchors.left: glyph.right
            anchors.leftMargin: 8
            anchors.right: chevron.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            text: row.isArmed ? row.action.confirm : row.action.label
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: row.isArmed ? menu.red : menu.textColor
            font.family: menu.uiFont
            font.pixelSize: 14
            Behavior on color { ColorAnimation { duration: 160 } }
        }

        // Expand arrow on "Shut down…", turns as the power rows open
        Text {
            id: chevron
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            visible: row.isPower
            width: visible ? 16 : 0
            horizontalAlignment: Text.AlignHCenter
            text: String.fromCodePoint(0xF0140)
            rotation: 180 * reveal.value
            font.family: menu.fontFamily
            font.pixelSize: 16
            color: menu.textFaint
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPositionChanged: menu.cursor = row.index
            onContainsMouseChanged: if (!containsMouse && menu.cursor === row.index) menu.cursor = -1
            onClicked: menu.activate(row.index)
        }
    }
}
