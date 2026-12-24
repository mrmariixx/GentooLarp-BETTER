import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.SystemTray

// System tray for the left side of the bar (StatusNotifierItem; using SystemTray
// makes this process the org.kde.StatusNotifierWatcher apps register with).
// Which icons sit on the bar is automatic: the `maxInline` highest-ranked ones; the
// rest overflow into a folder button whose dropdown (TrayPopup) shows them as a grid.
// Left click shows the app (or its menu when it only has one), right click opens
// its menu, middle click is the secondary action, wheel scrolls.
Item {
    id: tray

    signal menuRequested(var item, real x)     // x = icon centre in window coordinates
    signal folderRequested(real x)

    property var hoverItem: null               // for the tooltip
    property Item hoverIcon: null
    property bool folderOpen: false            // set by the bar, turns the chevron

    readonly property int maxInline: 4
    readonly property int slot: 26
    readonly property color accent: {
        const base = Qt.color(Theme.colors.barAccent ?? "#ffffff")
        return Qt.hsla(base.hslHue, base.hslSaturation, Math.max(base.hslLightness, 0.55), 1)
    }

    // Ranking (see inlineItems): pinned apps first, then apps in the order the tray
    // first saw them (kept across restarts). A newly started app takes a free slot or
    // goes to the folder; it never pushes an existing icon off. Idle ("Passive") items
    // and apps set to "always in folder" go to the folder. Pins/folds are optional
    // overrides from the app menu. State: ~/.cache/quickshell-tray.json
    property var folded: []
    property var pinned: []
    property var seen: []
    // Helper tray items merged into another app's menu instead of getting their own
    // icon, from `trayCompanions` in config.json.
    readonly property var companions: ShellConfig.trayCompanions
    readonly property var hiddenIds: {
        const ids = SystemTray.items.values.map(i => i.id)
        return Object.keys(companions).filter(k => ids.includes(k)).map(k => companions[k])
    }
    function companionOf(item) {
        const id = item ? companions[item.id] : undefined
        return id ? (SystemTray.items.values.find(i => i.id === id) ?? null) : null
    }
    function isCompanion(item) { return item !== null && item !== undefined && hiddenIds.includes(item.id) }
    readonly property var items: SystemTray.items.values.filter(i => !hiddenIds.includes(i.id))
    readonly property var inlineItems: {
        const key = i => {
            const p = pinned.indexOf(i.id)
            if (p >= 0) return p
            const s = seen.indexOf(i.id)
            return 1000 + (s >= 0 ? s : 9000)
        }
        return items
            .filter(i => pinned.includes(i.id) || (!folded.includes(i.id) && i.status !== Status.Passive))
            .sort((a, b) => key(a) - key(b))
            .slice(0, maxInline)
    }
    readonly property var folderItems: items.filter(i => !inlineItems.includes(i))
    readonly property bool folderAttention: folderItems.some(i => i.status === Status.NeedsAttention)
    readonly property int count: items.length

    function isFolded(item) { return item !== null && item !== undefined && folded.includes(item.id) }
    function isPinned(item) { return item !== null && item !== undefined && pinned.includes(item.id) }
    // App-menu footer: one override per state
    function footerLabel(item) {
        if (!item) return ""
        if (isPinned(item)) return "Unpin"
        if (isFolded(item)) return "Show on bar"
        return inlineItems.includes(item) ? "Move to folder" : "Pin to bar"
    }
    function footerGlyph(item) { return footerLabel(item) === "Move to folder" ? "\uF07B" : "\uF08D" }
    function footerAction(item) {
        if (!item) return
        const id = item.id
        if (isPinned(item)) pinned = pinned.filter(x => x !== id)
        else if (isFolded(item)) folded = folded.filter(x => x !== id)
        else if (inlineItems.includes(item)) folded = folded.concat([id])
        else {
            let p = pinned.concat([id])
            if (p.length > maxInline) p = p.slice(p.length - maxInline)   // oldest pin gives way
            pinned = p
        }
        save()
    }
    function save() { foldFile.setText(JSON.stringify({ pinned: pinned, folded: folded, seen: seen })) }
    // Remember every app's first appearance (the bar keeps its oldest apps)
    function noteSeen() {
        const fresh = items.map(i => i.id).filter(id => id && !seen.includes(id))
        if (!fresh.length) return
        seen = seen.concat(fresh).slice(-200)
        save()
    }
    property bool stateLoaded: false
    onItemsChanged: if (stateLoaded) noteSeen()
    FileView {
        id: foldFile
        path: Quickshell.env("HOME") + "/.cache/quickshell-tray.json"
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text())
                if (Array.isArray(d.folded)) tray.folded = d.folded
                if (Array.isArray(d.pinned)) tray.pinned = d.pinned
                if (Array.isArray(d.seen)) tray.seen = d.seen
            } catch (e) {}
            tray.stateLoaded = true
            tray.noteSeen()
        }
        onLoadFailed: { tray.stateLoaded = true; tray.noteSeen() }
    }

    // Show the app: ask it to, and bring back a window parked on special:tray by
    // `scripts/tray-park.sh park` (some apps can't unhide themselves on Wayland).
    function show(item) {
        item.activate()
        unpark(item)
    }
    function unpark(item) {
        Quickshell.execDetached([Quickshell.shellPath("scripts/tray-park.sh"), "unpark", item.id])
    }
    // Themed icon URLs the icon theme can't resolve would draw Qt's magenta checker.
    function usableIcon(src) {
        if (!src || !src.startsWith("image://icon/")) return src || ""
        const [name, path] = src.slice(13).split("?path=")
        // An icon from the app's own folder (IconThemePath)
        if (path && Quickshell.iconPath(name, true) === "") return Quickshell.iconPath(path + "/" + name.split("/").pop(), true)
        return name.startsWith("/") || Quickshell.iconPath(name, true) !== "" ? src : ""
    }
    function iconFor(item) { return item ? usableIcon(item.icon) : "" }
    function nameOf(item) { return item ? (item.tooltipTitle || item.title || item.id || "") : "" }
    function click(item, button, x) {
        if (button === Qt.MiddleButton) item.secondaryActivate()
        else if ((button === Qt.RightButton || item.onlyMenu) && item.hasMenu) menuRequested(item, x)
        else show(item)
    }

    implicitHeight: 24
    implicitWidth: row.width

    Row {
        id: row
        height: parent.height

        ListView {
            id: list
            width: contentWidth
            height: parent.height
            orientation: ListView.Horizontal
            interactive: false
            model: SystemTray.items

            delegate: Item {
                id: btn
                required property var modelData
                readonly property var trayItem: modelData

                // 0..1 while arriving / leaving; `onBar` springs between bar and folder
                property real appear: 0
                readonly property bool inline: tray.inlineItems.includes(trayItem)
                Spring { id: onBar; target: btn.inline ? 1 : 0; omega: 18; zeta: 1 }
                readonly property real presence: appear * onBar.value

                property real bump: 1
                // Keep the last good picture/initial so a leaving icon doesn't blank mid-animation.
                property string iconSource: ""
                property string initial: ""
                readonly property string liveIcon: tray.iconFor(trayItem)
                readonly property string liveInitial: tray.nameOf(trayItem).charAt(0).toUpperCase()
                onLiveIconChanged: if (liveIcon !== "") iconSource = liveIcon
                onLiveInitialChanged: if (liveInitial !== "") initial = liveInitial

                width: tray.slot * presence
                height: tray.height
                visible: presence > 0.002
                Component.onCompleted: {
                    iconSource = liveIcon
                    initial = liveInitial || "?"
                    onBar.snap()
                    appearAnim.start()
                }
                NumberAnimation on appear {
                    id: appearAnim
                    running: false
                    from: 0
                    to: 1
                    duration: 380
                    easing.type: Easing.OutCubic
                }
                ListView.onRemove: leave.start()
                SequentialAnimation {
                    id: leave
                    PropertyAction { target: btn; property: "ListView.delayRemove"; value: true }
                    ScriptAction { script: appearAnim.stop() }
                    NumberAnimation { target: btn; property: "appear"; to: 0; duration: 260; easing.type: Easing.InOutCubic }
                    PropertyAction { target: btn; property: "ListView.delayRemove"; value: false }
                }

                TrayGlyph {
                    id: holder
                    anchors.centerIn: parent
                    source: btn.iconSource
                    initial: btn.initial
                    accent: tray.accent
                    hovered: mouse.containsMouse
                    attention: btn.trayItem !== null && btn.trayItem.status === Status.NeedsAttention
                    opacity: Math.max(0, Math.min(1, (btn.presence - 0.15) / 0.55))
                             * (btn.trayItem !== null && btn.trayItem.status === Status.Passive && !mouse.containsMouse ? 0.55 : 1)
                    scale: mouse.pressed ? 0.78 : mouse.containsMouse ? 1.16 : 1
                    transform: Scale {
                        origin.x: 9
                        origin.y: 9
                        xScale: btn.bump * (0.2 + 0.8 * btn.presence)
                        yScale: btn.bump * (0.2 + 0.8 * btn.presence)
                    }
                    Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 } }
                }

                SequentialAnimation {
                    id: pop
                    NumberAnimation { target: btn; property: "bump"; to: 1.3; duration: 90; easing.type: Easing.OutQuad }
                    NumberAnimation { target: btn; property: "bump"; to: 1; duration: 340; easing.type: Easing.OutBack; easing.overshoot: 3 }
                }

                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    anchors.topMargin: -6
                    anchors.bottomMargin: -6
                    enabled: btn.trayItem !== null && btn.presence > 0.5
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onContainsMouseChanged: {
                        if (containsMouse) {
                            tray.hoverIcon = holder
                            tray.hoverItem = btn.trayItem
                        } else if (tray.hoverIcon === holder) {
                            tray.hoverItem = null
                            tray.hoverIcon = null
                        }
                    }
                    onClicked: mouse => {
                        if (!btn.trayItem) return
                        pop.restart()
                        tray.hoverItem = null
                        tray.hoverIcon = null
                        tray.click(btn.trayItem, mouse.button, btn.mapToItem(null, btn.width / 2, 0).x)
                    }
                    onWheel: wheel => {
                        if (!btn.trayItem) return
                        const horizontal = wheel.angleDelta.x !== 0 && wheel.angleDelta.y === 0
                        btn.trayItem.scroll(horizontal ? wheel.angleDelta.x : wheel.angleDelta.y, horizontal)
                    }
                }
                Component.onDestruction: if (tray.hoverIcon === holder) {
                    tray.hoverItem = null
                    tray.hoverIcon = null
                }
            }
        }

        // Folder button: appears once something is in the folder
        Item {
            id: folder
            Spring { id: folderShown; target: tray.folderItems.length ? 1 : 0; omega: 18; zeta: 1 }
            property real bump: 1
            width: (tray.slot + 2) * folderShown.value
            height: parent.height
            visible: folderShown.value > 0.002

            Item {
                anchors.centerIn: parent
                width: 20
                height: 20
                opacity: Math.max(0, Math.min(1, (folderShown.value - 0.15) / 0.55))
                scale: folderMouse.pressed ? 0.8 : folderMouse.containsMouse ? 1.14 : 1
                transform: Scale {
                    origin.x: 10
                    origin.y: 10
                    xScale: folder.bump * (0.2 + 0.8 * folderShown.value)
                    yScale: folder.bump * (0.2 + 0.8 * folderShown.value)
                }
                Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 } }

                Rectangle {
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    radius: 12
                    color: tray.accent
                    opacity: tray.folderOpen ? 0.6 : folderMouse.containsMouse ? 0.45 : 0.25
                    Behavior on opacity { NumberAnimation { duration: 180 } }
                    layer.enabled: true
                    layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 16 }
                }
                Rectangle {
                    anchors.fill: parent
                    radius: 10
                    color: Qt.alpha(tray.accent, tray.folderOpen ? 0.3 : 0.12)
                    border.width: 1
                    border.color: Qt.alpha(tray.accent, tray.folderOpen ? 0.9 : 0.5)
                    Behavior on color { ColorAnimation { duration: 180 } }
                    Behavior on border.color { ColorAnimation { duration: 180 } }
                }
                Text {
                    anchors.centerIn: parent
                    text: ""
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 9
                    color: Theme.colors.textPrimary ?? "#ffffff"
                    rotation: tray.folderOpen ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: 320; easing.type: Easing.OutBack } }
                }
                // How many apps are inside
                Rectangle {
                    x: 13
                    y: -5
                    width: Math.max(12, countText.implicitWidth + 6)
                    height: 12
                    radius: 6
                    // an app inside wants attention: badge turns warm and pulses
                    color: tray.folderAttention ? "#ff7a59" : tray.accent
                    Behavior on color { ColorAnimation { duration: 200 } }
                    scale: tray.folderOpen ? 0 : 1
                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width + 6; height: parent.height + 6; radius: height / 2
                        color: "transparent"
                        border.color: "#ff7a59"; border.width: 1.5
                        visible: tray.folderAttention
                        SequentialAnimation on opacity {
                            running: tray.folderAttention; loops: Animation.Infinite
                            NumberAnimation { from: 0.9; to: 0; duration: 1100; easing.type: Easing.OutCubic }
                        }
                    }
                    Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutBack; easing.overshoot: 3 } }
                    Text {
                        id: countText
                        anchors.centerIn: parent
                        text: tray.folderItems.length
                        color: Theme.colors.darkText ?? "#111111"
                        font.pixelSize: 8
                        font.bold: true
                    }
                }
            }

            SequentialAnimation {
                id: folderPop
                NumberAnimation { target: folder; property: "bump"; to: 1.3; duration: 90; easing.type: Easing.OutQuad }
                NumberAnimation { target: folder; property: "bump"; to: 1; duration: 340; easing.type: Easing.OutBack; easing.overshoot: 3 }
            }

            MouseArea {
                id: folderMouse
                anchors.fill: parent
                anchors.topMargin: -6
                anchors.bottomMargin: -6
                enabled: folderShown.value > 0.5
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    folderPop.restart()
                    tray.folderRequested(folder.mapToItem(null, folder.width / 2, 0).x)
                }
            }
        }
    }
}
