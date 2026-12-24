import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.SystemTray

// Dropdown under the tray (same feel as the YT Music player's context menu):
// a small glass card that springs open from the icon. Pages: the tray folder
// (a grid of the apps that don't fit on the bar) and app menus; submenus and
// "folder → app menu" slide in with a back row, and the card's size springs
// between pages. Keyboard: arrows, Enter, ←/Backspace back, Esc.
Item {
    id: pop

    property var tray: null                  // TrayIcons
    property string fontFamily: ""
    property real topY: 44                   // card top, in window coordinates

    property bool opened: false
    property real anchorX: 0
    property var stack: []                   // [{ kind: "folder"|"menu", item, entry, title }]
    property int cursor: -1

    readonly property Item panel: card       // for the bar's input mask
    readonly property real shown: openness.value
    readonly property real maxHeight: topY + 560
    readonly property var page: stack.length ? stack[stack.length - 1] : null
    readonly property bool folderPage: page !== null && page.kind === "folder"
    readonly property var menuItem: page !== null && page.kind === "menu" ? page.item : null
    readonly property bool menuRoot: menuItem !== null && !page.entry
    readonly property var current: menuItem ? (page.entry ? page.entry : menuItem.menu) : null
    readonly property var entries: current && opener.children ? opener.children.values : []
    readonly property var apps: tray ? tray.folderItems : []
    readonly property int cols: Math.max(1, Math.min(5, apps.length))
    // Footer row on an app's top menu: optional override of the automatic bar/folder choice
    readonly property string foldLabel: !menuRoot || !tray || tray.isCompanion(menuItem) ? "" : tray.footerLabel(menuItem)
    // Companion app's menu as a submenu row (TrayIcons.companions), then the fold row
    readonly property var companion: menuRoot && tray ? tray.companionOf(menuItem) : null
    readonly property int compIndex: companion ? entries.length : -1
    readonly property int footIndex: entries.length + (companion ? 1 : 0)
    readonly property int navCount: folderPage ? apps.length : footIndex + (foldLabel !== "" ? 1 : 0)

    // Same palette as the YT Music player's menu (ytm/Ui.qml, ytm/Frost.qml)
    readonly property color textColor: Theme.colors.textPrimary ?? "#ffffff"
    readonly property color textDim: Qt.alpha(textColor, 0.62)
    readonly property color textFaint: Qt.alpha(textColor, 0.38)
    readonly property color hoverColor: Qt.alpha(textColor, 0.06)
    readonly property color lineColor: Qt.alpha(textColor, 0.08)
    readonly property color bgTint: Qt.color(Theme.colors.bgDark ?? "#101010")
    readonly property color accent: {
        const base = Qt.color(Theme.colors.barAccent ?? "#4e832c")
        return Qt.hsla(base.hslHue, Math.max(base.hslSaturation, 0.45), Math.max(base.hslLightness, 0.62), 1)
    }
    readonly property string uiFont: "Inter"
    readonly property string chevronLeft: String.fromCodePoint(0xF0141)
    readonly property string chevronRight: String.fromCodePoint(0xF0142)
    readonly property bool anyMarks: entries.some(e => e && !e.isSeparator && (iconOf(e) !== "" || e.buttonType !== QsMenuButtonType.None))

    function iconOf(e) { return e && tray ? tray.usableIcon(e.icon) : "" }
    // Quickshell has already taken out DBusMenu's access key marks; a "_" left is a real one.
    function clean(text) { return text || "" }

    function openMenu(item, x) {
        if (opened && stack.length === 1 && menuItem === item) close()
        else start(x, [{ kind: "menu", item: item, entry: null, title: tray.nameOf(item) }])
    }
    function openFolder(x) {
        if (opened && stack.length && stack[0].kind === "folder") close()
        else start(x, [{ kind: "folder", title: "Tray" }])
    }
    function start(x, s) {
        const fresh = !opened || openness.value < 0.3
        anchorX = x
        stack = s
        cursor = -1
        opened = true
        keys.forceActiveFocus()
        if (fresh) {
            openness.value = Math.min(openness.value, 0.4)
            Qt.callLater(() => { w.snap(); h.snap(); xs.snap() })
        } else slide.restart()
    }
    function close() { opened = false }

    property int slideDir: 1
    function go(s, dir) {
        slideDir = dir
        stack = s
        cursor = -1
        slide.restart()
    }
    function back() {
        if (stack.length > 1) go(stack.slice(0, -1), -1)
        else close()
    }
    function enterSub(e) {
        go(stack.concat([{ kind: "menu", item: menuItem, entry: e, title: clean(e.text) }]), 1)
    }
    function openAppMenu(item) {
        if (!item || !item.hasMenu) return
        go(stack.concat([{ kind: "menu", item: item, entry: null, title: tray.nameOf(item) }]), 1)
    }

    function activate(i) {
        if (folderPage) {
            const app = apps[i]
            if (!app) return
            if (app.onlyMenu && app.hasMenu) {
                openAppMenu(app)
                return
            }
            tray.show(app)
            close()
            return
        }
        if (i === compIndex) {
            openAppMenu(companion)
            return
        }
        if (i === footIndex && foldLabel !== "") {
            tray.footerAction(menuItem)
            close()
            return
        }
        const e = entries[i]
        if (!e || e.isSeparator || !e.enabled) return
        if (e.hasChildren) {
            enterSub(e)
            return
        }
        e.triggered()
        // "Open …"/"Show …" also brings back a window parked on special:tray
        if (/^\s*(open|show|restore)\b/i.test(clean(e.text))) tray.unpark(menuItem)
        close()
    }
    function usable(i) {
        if (folderPage) return i >= 0 && i < apps.length
        if (i === compIndex) return true
        if (i === footIndex) return foldLabel !== ""
        const e = entries[i]
        return e && !e.isSeparator && e.enabled
    }
    function move(step) {
        const n = navCount
        if (!n) return
        var i = cursor
        for (var tries = 0; tries < n; tries++) {
            i = i < 0 ? (step > 0 ? 0 : n - 1) : (i + step + n) % n
            if (usable(i)) {
                cursor = i
                return
            }
        }
    }

    // Close when an app on the open page goes away, or the folder empties
    Connections {
        target: SystemTray.items
        function onValuesChanged() {
            if (!pop.opened) return
            const live = SystemTray.items.values
            if (pop.stack.some(p => p.kind === "menu" && !live.includes(p.item))) pop.close()
            else if (pop.folderPage && !pop.apps.length) pop.close()
        }
    }

    QsMenuOpener {
        id: opener
        menu: pop.current
    }
    // Keep every menu level on the stack open, one opener per depth: a level that
    // stays on the stack keeps the same menu, so it is never closed in between
    // (closing a parent makes Quickshell drop its entries: empty submenu).
    function handleAt(i) {
        const p = stack[i]
        return p && p.kind === "menu" ? (p.entry ? p.entry : p.item.menu) : null
    }
    QsMenuOpener { menu: pop.handleAt(0) }
    QsMenuOpener { menu: pop.handleAt(1) }
    QsMenuOpener { menu: pop.handleAt(2) }
    QsMenuOpener { menu: pop.handleAt(3) }
    QsMenuOpener { menu: pop.handleAt(4) }

    Spring { id: openness; omega: 22; zeta: 0.82; target: pop.opened ? 1 : 0 }
    // Forget the pages once the card has gone (releases the app's menu)
    Connections {
        target: openness
        function onValueChanged() {
            if (!pop.opened && openness.value < 0.01 && pop.stack.length) pop.stack = []
        }
    }

    FontMetrics { id: metrics; font.family: pop.uiFont; font.pixelSize: 14 }
    readonly property real menuWidth: {
        var widest = metrics.advanceWidth(page ? page.title : "") + 70
        for (const e of entries) {
            if (!e || e.isSeparator) continue
            widest = Math.max(widest, metrics.advanceWidth(clean(e.text)) + (anyMarks ? 26 : 0) + (e.hasChildren ? 28 : 0) + 44)
        }
        if (foldLabel !== "") widest = Math.max(widest, metrics.advanceWidth(foldLabel) + 70)
        return Math.round(Math.max(250, Math.min(380, widest)))
    }
    readonly property real folderWidth: Math.max(150, cols * 48 + 20)

    Spring { id: w; omega: 20; zeta: 0.9; target: pop.folderPage ? pop.folderWidth : pop.menuWidth }
    Spring { id: h; omega: 20; zeta: 0.9; target: col.implicitHeight + 12 }
    Spring { id: xs; omega: 20; zeta: 0.9; target: Math.max(6, Math.min(pop.width - w.target - 6, pop.anchorX - 24)) }

    // Keyboard, while the bar holds the keyboard for the open card
    Item {
        id: keys
        focus: pop.opened
        Keys.onPressed: event => {
            event.accepted = true
            const grid = pop.folderPage
            switch (event.key) {
            case Qt.Key_Escape: pop.close(); break
            case Qt.Key_Left: case Qt.Key_H:
                if (grid && pop.cursor > 0) pop.move(-1)
                else pop.back()
                break
            case Qt.Key_Backspace: pop.back(); break
            case Qt.Key_Up: case Qt.Key_K: case Qt.Key_Backtab: pop.move(grid ? -pop.cols : -1); break
            case Qt.Key_Down: case Qt.Key_J: case Qt.Key_Tab: pop.move(grid ? pop.cols : 1); break
            case Qt.Key_Right: case Qt.Key_L:
                if (grid) pop.move(1)
                else {
                    const e = pop.entries[pop.cursor]
                    if (pop.cursor === pop.compIndex) pop.openAppMenu(pop.companion)
                    else if (e && e.hasChildren && e.enabled) pop.enterSub(e)
                }
                break
            case Qt.Key_Menu:
                if (grid && pop.apps[pop.cursor]) pop.openAppMenu(pop.apps[pop.cursor])
                break
            case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space:
                if (grid && (event.modifiers & Qt.ShiftModifier) && pop.apps[pop.cursor]) pop.openAppMenu(pop.apps[pop.cursor])
                else pop.activate(pop.cursor)
                break
            default: event.accepted = false
            }
        }
    }

    Item {
        id: card
        x: xs.value
        y: pop.topY
        width: w.value
        height: h.value
        visible: openness.value > 0.01
        transformOrigin: Item.TopLeft
        scale: 0.86 + 0.14 * openness.value
        opacity: Math.min(1, openness.value * 1.4)

        // The folder is bar-coloured glass; app menus are smoked glass like the
        // player's menu (dark tint from the theme's darkest colour over Hyprland's
        // blur). They crossfade when the folder slides into an app's menu.
        Spring { id: smoke; target: pop.folderPage ? 0 : 1; omega: 18; zeta: 1 }
        Connections {
            target: pop
            function onOpenedChanged() { if (pop.opened) smoke.snap() }
        }
        Rectangle {
            anchors.fill: parent
            radius: 16
            color: Theme.colors.barBackground ?? Theme.colors.barAccent
            opacity: (1 - smoke.value) * Math.min(0.85, (Theme.colors.barBackgroundOpacity ?? 0.4) + 0.25)
        }
        Rectangle {
            anchors.fill: parent
            radius: 16
            color: Qt.alpha(Qt.darker(pop.bgTint, 3), 0.6)
            opacity: smoke.value
        }
        Rectangle {
            anchors.fill: parent
            radius: 16
            color: "transparent"
            border.width: 1
            border.color: Qt.alpha(pop.textColor, 0.12)
        }

        Item {
            anchors.fill: parent
            clip: true

            Column {
                id: col
                x: 6
                y: 6
                width: card.width - 12

                // Back row on inner pages
                Item {
                    width: parent.width
                    height: pop.stack.length > 1 ? 38 : 0
                    visible: height > 0
                    Rectangle {
                        anchors.fill: parent
                        radius: 10
                        color: pop.hoverColor
                        opacity: backMouse.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 100 } }
                    }
                    Text {
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: pop.chevronLeft
                        font.family: pop.fontFamily
                        font.pixelSize: 18
                        color: pop.textDim
                    }
                    Text {
                        x: 36
                        width: parent.width - 44
                        anchors.verticalCenter: parent.verticalCenter
                        text: pop.page ? pop.page.title : ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.family: pop.uiFont
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: pop.textDim
                    }
                    MouseArea {
                        id: backMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pop.back()
                    }
                }

                Item {
                    id: content
                    width: parent.width
                    height: pop.folderPage ? folderBox.height : rows.height
                    transform: Translate { id: shift }
                    NumberAnimation on opacity { id: fadeIn; running: false; from: 0; to: 1; duration: 220 }
                    SequentialAnimation {
                        id: slide
                        ScriptAction { script: fadeIn.restart() }
                        NumberAnimation { target: shift; property: "x"; from: 26 * pop.slideDir; to: 0; duration: 300; easing.type: Easing.OutCubic }
                    }

                    // Folder: grid of apps, with the hovered one's name underneath
                    Column {
                        id: folderBox
                        visible: pop.folderPage
                        width: parent.width
                        topPadding: 4

                        Grid {
                            anchors.horizontalCenter: parent.horizontalCenter
                            columns: pop.cols
                            Repeater {
                                model: pop.folderPage ? pop.apps : []
                                Item {
                                    id: cell
                                    required property var modelData
                                    required property int index
                                    readonly property bool lit: pop.cursor === index
                                    width: 48
                                    height: 44
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: 2
                                        radius: 12
                                        color: Qt.rgba(1, 1, 1, 0.08)
                                        opacity: cell.lit ? 1 : 0
                                        Behavior on opacity { NumberAnimation { duration: 100 } }
                                    }
                                    TrayGlyph {
                                        anchors.centerIn: parent
                                        size: 22
                                        source: pop.tray.iconFor(cell.modelData)
                                        initial: pop.tray.nameOf(cell.modelData).charAt(0).toUpperCase()
                                        accent: pop.accent
                                        hovered: cell.lit
                                        attention: cell.modelData.status === Status.NeedsAttention
                                        opacity: cell.modelData.status === Status.Passive && !cell.lit ? 0.55 : 1
                                        scale: cellMouse.pressed ? 0.8 : cell.lit ? 1.12 : 1
                                        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 } }
                                    }
                                    MouseArea {
                                        id: cellMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                        onPositionChanged: pop.cursor = cell.index
                                        onContainsMouseChanged: if (!containsMouse && pop.cursor === cell.index) pop.cursor = -1
                                        onClicked: mouse => {
                                            const app = cell.modelData
                                            if (mouse.button === Qt.MiddleButton) app.secondaryActivate()
                                            else if ((mouse.button === Qt.RightButton || app.onlyMenu) && app.hasMenu) pop.openAppMenu(app)
                                            else {
                                                pop.tray.show(app)
                                                pop.close()
                                            }
                                        }
                                        onWheel: wheel => cell.modelData.scroll(wheel.angleDelta.y, false)
                                    }
                                }
                            }
                        }
                        Text {
                            width: parent.width
                            height: 24
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: pop.apps[pop.cursor] ? pop.tray.nameOf(pop.apps[pop.cursor])
                                : pop.apps.length + (pop.apps.length === 1 ? " more app" : " more apps")
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: pop.textColor
                            opacity: pop.apps[pop.cursor] ? 0.85 : 0.45
                            font.pixelSize: 11
                            Behavior on opacity { NumberAnimation { duration: 120 } }
                        }
                    }

                    // App menu
                    Column {
                        id: rows
                        visible: !pop.folderPage
                        width: parent.width

                        Repeater {
                            model: pop.folderPage ? null : opener.children
                            MenuRow {
                                required property var modelData
                                required property int index
                                entry: modelData
                                rowIndex: index
                            }
                        }
                        Text {
                            visible: !pop.entries.length && pop.foldLabel === "" && !pop.companion
                            width: parent.width
                            height: 34
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: "Nothing here"
                            color: pop.textFaint
                            font.family: pop.uiFont
                            font.pixelSize: 13
                        }
                        // Bar / folder toggle under the app's own items
                        Item {
                            visible: (pop.foldLabel !== "" || pop.companion !== null) && pop.entries.length > 0
                            width: parent.width
                            height: 9
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 16
                                height: 1
                                color: pop.lineColor
                            }
                        }
                        MenuRow {
                            visible: pop.companion !== null
                            rowIndex: pop.compIndex
                            label: pop.companion ? pop.tray.nameOf(pop.companion) : ""
                            sub: true
                        }
                        MenuRow {
                            visible: pop.foldLabel !== ""
                            rowIndex: pop.footIndex
                            label: pop.foldLabel
                            glyph: pop.tray ? pop.tray.footerGlyph(pop.menuItem) : ""
                        }
                    }
                }
            }
        }
    }

    // One row of a menu: a DBusMenu entry, or (entry null) a built-in action
    component MenuRow: Item {
        id: mrow
        property var entry: null
        property int rowIndex: -1
        property string label: entry ? pop.clean(entry.text) : ""
        property string glyph: ""
        property bool sub: false
        readonly property bool separator: entry !== null && entry.isSeparator
        readonly property bool enabledRow: entry === null || entry.enabled
        readonly property bool lit: pop.cursor === rowIndex && !separator
        readonly property bool checkable: entry !== null && entry.buttonType !== QsMenuButtonType.None
        readonly property bool radio: entry !== null && entry.buttonType === QsMenuButtonType.RadioButton
        readonly property bool checked: entry !== null && entry.checkState === Qt.Checked
        readonly property string icon: pop.iconOf(entry)

        width: parent ? parent.width : 0
        height: separator ? 9 : 38

        Rectangle {
            visible: mrow.separator
            anchors.centerIn: parent
            width: parent.width - 16
            height: 1
            color: pop.lineColor
        }

        Item {
            visible: !mrow.separator
            anchors.fill: parent
            opacity: mrow.enabledRow ? 1 : 0.35

            Rectangle {
                anchors.fill: parent
                radius: 10
                color: pop.hoverColor
                opacity: mrow.lit ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 100 } }
            }

            Item {
                id: mark
                x: 10
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18

                Text {
                    anchors.centerIn: parent
                    visible: mrow.glyph !== ""
                    text: mrow.glyph
                    font.family: pop.fontFamily
                    font.pixelSize: 15
                    color: pop.textDim
                }
                IconImage {
                    anchors.centerIn: parent
                    implicitSize: 16
                    visible: source !== "" && !mrow.checkable
                    source: mrow.icon
                    asynchronous: true
                }
                Rectangle {
                    id: box
                    anchors.centerIn: parent
                    visible: mrow.checkable
                    width: 15
                    height: 15
                    radius: mrow.radio ? 7.5 : 4.5
                    color: mrow.checked ? pop.accent : "transparent"
                    border.width: 1
                    border.color: mrow.checked ? pop.accent : pop.textFaint
                    Behavior on color { ColorAnimation { duration: 160 } }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -4
                        radius: width / 2
                        color: pop.accent
                        opacity: mrow.checked ? 0.45 : 0
                        z: -1
                        layer.enabled: true
                        layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 12 }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: !mrow.radio
                        text: "\uF00C"
                        font.family: pop.fontFamily
                        font.pixelSize: 9
                        color: Theme.colors.darkText ?? "#111111"
                        scale: mrow.checked ? 1 : 0
                        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 } }
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        visible: mrow.radio
                        width: 6
                        height: 6
                        radius: 3
                        color: Theme.colors.darkText ?? "#111111"
                        scale: mrow.checked ? 1 : 0
                        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 } }
                    }
                }
            }

            Text {
                anchors.left: mark.right
                anchors.leftMargin: 8
                anchors.right: chevron.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                text: mrow.label
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: pop.textColor
                font.family: pop.uiFont
                font.pixelSize: 14
            }

            Text {
                id: chevron
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                visible: mrow.sub || (mrow.entry !== null && mrow.entry.hasChildren)
                width: visible ? 16 : 0
                text: pop.chevronRight
                font.family: pop.fontFamily
                font.pixelSize: 16
                color: pop.textFaint
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: !mrow.separator && mrow.enabledRow
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPositionChanged: pop.cursor = mrow.rowIndex
            onContainsMouseChanged: if (!containsMouse && pop.cursor === mrow.rowIndex) pop.cursor = -1
            onClicked: pop.activate(mrow.rowIndex)
        }
    }
}
