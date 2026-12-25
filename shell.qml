// Software-decode the small theme preview clips: setting up a hardware decoder
// stalls the UI for ~130ms every time a clip starts.
//@ pragma Env QT_FFMPEG_DECODING_HW_DEVICE_TYPES=,
// Nothing is ever encoded here: without this Qt starts CUDA just to look (~15 MB).
//@ pragma Env QT_FFMPEG_ENCODING_HW_DEVICE_TYPES=,
// Shared texture for small pictures; the default is as big as the screen. (These three stay in the bar:
// Quickshell starts programs with the environment it had itself.)
//@ pragma Env QSG_ATLAS_WIDTH=1024
//@ pragma Env QSG_ATLAS_HEIGHT=512
// Render at the monitor's refresh rate; the default loop ticks animations at 60Hz.
//@ pragma Env QSG_RENDER_LOOP=threaded

import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.Notifications
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects

PanelWindow {
    id: bar

    // The monitor from the settings while it is plugged in, else wherever Hyprland puts it.
    screen: Quickshell.screens.find(s => s.name === ShellConfig.monitor) ?? null
    // Hyprland closes the bar along with an unplugged monitor: open it again on one that is left.
    onClosed: reopen.restart()
    Connections {
        target: Quickshell
        function onScreensChanged() { reopen.restart() }
    }
    Timer {
        id: reopen
        interval: 400
        onTriggered: {
            if (bar.backingWindowVisible || !Quickshell.screens.length || bar.away) return
            bar.visible = false
            bar.visible = Qt.binding(() => !bar.away || bar.panelShown)
        }
    }

    anchors.top: true
    anchors.left: true
    anchors.right: true

    margins {
        top: 8
        left: 12
        right: 12
    }

    readonly property int barHeight: 36

    // The surface is always tall enough for the tallest panel: resizing it at the
    // end of the morph makes Hyprland stretch the bar over the old area for a few
    // frames. The reserved strip and the clickable area follow the bar shape.
    // Every pixel of it is paid for three times over in memory, so the screenshot editor, by far the
    // tallest, only adds its height once it is used: the frozen screen hides the change.
    implicitHeight: Math.max(Math.min(820, (screen ? screen.height : 1080) - 40), trayPopup.maxHeight, shotRoom) + 28
    property real shotRoom: 0
    readonly property real shotHeight: Math.round((screen ? screen.height : 1440) * 0.86)
    exclusiveZone: away ? 0 : barHeight
    // Game mode: the bar stays on the desktop. Behind a fullscreen game it goes away, with nothing to
    // draw, until a panel or a notification drops in from the top, over the game. In between there is
    // no surface that could cost frames.
    property bool gaming: false
    // Settled only while no panel is open: one takes the keyboard, and the game no longer counts as active then.
    property bool away: false
    readonly property bool awayWanted: gaming && covered
    function settleAway() { if (!panelShown) away = awayWanted }
    onAwayWantedChanged: Qt.callLater(settleAway)     // later: hiding the bar takes its screen away, which `covered` asks for
    onPanelShownChanged: Qt.callLater(settleAway)
    visible: !away || panelShown
    WlrLayershell.layer: away ? WlrLayer.Overlay : WlrLayer.Top
    function setGaming(on, whole) {
        if (gaming === on) return
        if (on) { trayPopup.close(); sysMenu.close() }
        gaming = on
        if (whole) gameState.setText(on ? Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") + "\n" : "")
        Quickshell.execDetached(["python3", themeHelper, on ? "pause" : "resume"])
        // off again: the config as it is
        if (whole) Quickshell.execDetached(on ? Hypr.gameModeCommand : ["sh", "-c", "sleep 0.2; hyprctl reload"])
        if (whole) addLocalNotification(Lang.t("Game mode"), on ? Lang.t("On") : Lang.t("Off"))
    }
    FileView {
        id: gameState
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/gentoolarp-gamemode"
        blockLoading: true
        printErrors: false
        // still on after a restart of the bar
        Component.onCompleted: if (text().trim() !== "" && text().trim() === Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")) bar.gaming = true
    }
    IpcHandler {
        target: "gamemode"
        function toggle(): void { bar.setGaming(!bar.gaming, true) }
        function on(): void { bar.setGaming(true, true) }
        function off(): void { bar.setGaming(false, true) }
        function get(): bool { return bar.gaming }
        // only the bar, for a script that takes care of the rest
        function bare(on: bool): void { bar.setGaming(on, false) }
    }
    // The tray and logo dropdowns hang below the bar, so they join the clickable area while open.
    mask: Region {
        item: shape
        Region { item: trayPopup.opened ? trayPopup.panel : null }
        Region { item: sysMenu.opened ? sysMenu.panel : null }
    }
    WlrLayershell.keyboardFocus: modalOpen || trayPopup.opened || sysMenu.opened ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    color: "transparent"

    // Theme switcher state
    property bool switcherOpen: false
    property var themeList: []
    property string currentTheme: ""
    property int themeCursor: 0
    property bool themeBusy: false
    property bool themeFailed: false
    readonly property string themeHelper: Quickshell.shellPath("theme-picker/themes.py")
    readonly property int themeIndex: themeList.length ? ((themeCursor % themeList.length) + themeList.length) % themeList.length : -1
    readonly property var themeChoice: themeIndex >= 0 ? themeList[themeIndex] : null
    // App launcher state
    property bool launcherOpen: false
    // Clipboard history state
    property bool clipboardOpen: false
    // Month calendar state (opened from the clock)
    property bool calendarOpen: false
    // Screenshot editor state; shotDoneOpen is the copied/saved pill after it
    property bool shotOpen: false
    property bool shotDoneOpen: false
    // Media island state
    property bool mediaOpen: false
    // "About this System" page (from the logo's dropdown)
    property bool sysinfoOpen: false
    // "audio", "network", "performance" or "previous" (settings from before the shell) while that one is open
    property string controlOpen: ""

    // Notification state
    property bool centerOpen: false
    property bool toastOpen: false
    property bool dnd: false
    property var liveNotifications: ({})    // id -> Notification, for dismissing and actions
    readonly property int toastTimeout: 5000

    // Volume and brightness readouts
    property bool osdOpen: false
    property var audioLevels: []            // 0..1 per bar of desktop audio, from cava
    readonly property real loudness: {
        var sum = 0
        for (var i = 0; i < audioLevels.length; i++) sum += audioLevels[i]
        return audioLevels.length ? sum / audioLevels.length : 0
    }

    // Whatever is behind a fullscreen window needn't be kept up to date (a maximized one leaves the bar in sight)
    readonly property bool covered: (Hyprland.monitorFor(screen)?.activeWorkspace?.hasFullscreen ?? false) && (ToplevelManager.activeToplevel?.fullscreen ?? false)

    // The panels, each in a slot that builds it when it opens and takes it down a while after it closed.
    // Out of sight there is nothing behind these names.
    readonly property var slots: ({ themes: themesSlot, apps: appsSlot, clips: clipsSlot, notifs: notifsSlot, toast: toastSlot,
        volume: volumeSlot, brightness: brightnessSlot, media: mediaSlot, sysinfo: sysinfoSlot, calendar: calendarSlot,
        shot: shotSlot, shotdone: shotDoneSlot, audio: audioSlot, network: networkSlot, performance: performanceSlot, previous: previousSlot })
    readonly property var readings: stats
    readonly property var carousel: themesSlot.item
    readonly property var launcher: appsSlot.item
    readonly property var clipboard: clipsSlot.item
    readonly property var center: notifsSlot.item
    readonly property var toast: toastSlot.item
    readonly property var osd: volumeSlot.item
    readonly property var sunOsd: brightnessSlot.item
    readonly property var calendar: calendarSlot.item
    readonly property var shot: shotSlot.item
    readonly property var shotDone: shotDoneSlot.item

    // Which panel the bar morphs into (a name from `slots`); kept while it closes.
    property string panel: "themes"
    // Panels that take the keyboard and close on an outside click; the toast and the volume and brightness readouts do neither.
    readonly property bool modalOpen: switcherOpen || launcherOpen || clipboardOpen || centerOpen || mediaOpen || sysinfoOpen || shotOpen || calendarOpen || controlOpen !== ""
    readonly property bool panelOpen: modalOpen || toastOpen || osdOpen || shotDoneOpen
    // 0 = status bar, 1 = panel; overshoots a little on the way out.
    readonly property real morph: Math.max(0, morphSpring.value)
    readonly property bool panelShown: panelOpen || morph > 0.0005

    // A screenshot being edited when another panel takes over waits underneath
    // and comes back, marks intact, once that panel closes.
    property bool shotParked: false
    onPanelOpenChanged: if (!panelOpen && shotParked) Qt.callLater(() => {
        if (!bar.panelOpen && bar.shotParked) bar.showPanel("shot")
    })

    function showPanel(name) {
        const fresh = !panelShown
        trayPopup.close()
        sysMenu.close()
        if (name === "shot" || name === "shotdone") shotParked = false
        else if (shotOpen) shotParked = true
        const built = slots[name].wake()
        panel = name
        // Opening from the bar starts at the panel's size; switching panels glides.
        if (fresh) {
            for (const key in slots) slots[key].snap()
            widthSpring.snap()
            heightSpring.snap()
        }
        switcherOpen = name === "themes"
        launcherOpen = name === "apps"
        clipboardOpen = name === "clips"
        centerOpen = name === "notifs"
        toastOpen = name === "toast"
        osdOpen = name === "volume" || name === "brightness"
        mediaOpen = name === "media"
        sysinfoOpen = name === "sysinfo"
        calendarOpen = name === "calendar"
        shotOpen = name === "shot"
        shotDoneOpen = name === "shotdone"
        controlOpen = ["audio", "network", "performance", "previous"].includes(name) ? name : ""
        if (modalOpen && built.reset) built.reset()
        else shape.forceActiveFocus()
    }
    function closePanel() {
        if (themeBusy) return
        switcherOpen = false
        launcherOpen = false
        clipboardOpen = false
        centerOpen = false
        toastOpen = false
        osdOpen = false
        mediaOpen = false
        sysinfoOpen = false
        calendarOpen = false
        shotOpen = false
        shotDoneOpen = false
        controlOpen = ""
    }
    function toggleControl(name) {
        if (themeBusy) return
        if (controlOpen === name) controlOpen = ""
        else showPanel(name)
    }

    Component.onCompleted: {
        Hypr.lua     // wakes it, so it knows the dialect before the first click
        applyEffects()
    }

    // The wallpaper, unless another program takes care of it
    Process {
        id: painter
        running: true
        command: ["python3", bar.themeHelper, "start"]
        stdout: SplitParser { onRead: wizardSoon.restart() }
        onExited: wizardSoon.restart()
    }
    readonly property string painterWanted: ShellConfig.wallpaper
    onPainterWantedChanged: painterSoon.restart()
    Connections {       // yin has to be told about a new monitor
        target: Quickshell
        enabled: bar.painterWanted === "yin"
        function onScreensChanged() { painterSoon.restart() }
    }
    Timer { id: painterSoon; interval: 300; onTriggered: painter.running = true }

    // First start after installing: the setup wizard (setup.py prepare leaves the note). It opens over
    // a still of the screen, so the wallpaper has to be there first; but it doesn't wait forever.
    property bool wizardDone: false
    Timer { id: wizardSoon; interval: 400; onTriggered: if (!bar.wizardDone) { bar.wizardDone = true; wizard.running = true } }
    Timer { interval: 8000; running: true; onTriggered: if (!bar.wizardDone) wizardSoon.start() }
    Process {
        id: wizard
        command: ["sh", "-c", '[ -e "${XDG_STATE_HOME:-$HOME/.local/state}/gentoolarp-shell/first-run" ] && exec qs -n -d -p "$1"', "sh", Quickshell.shellPath("setup.qml")]
    }

    // Settings from before the shell are asked about once: previous.json is there from then on. The
    // first login after installing belongs to the setup wizard; it is the next one's turn then.
    FileView {
        id: asked
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/gentoolarp-shell/previous.json"
        printErrors: false
        onLoadFailed: askSoon.start()
    }
    Timer { id: askSoon; interval: 5000; onTriggered: earlier.running = true }
    Process {
        id: earlier
        command: ["sh", "-c", '[ -e "$(dirname "$2")/first-run" ] || exec python3 "$1" scan', "sh", Quickshell.shellPath("previous.py"), asked.path]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const found = JSON.parse(text)
                    if (!found.asked && (found.sources.length || Object.keys(found.apps).length) && !bar.modalOpen && !bar.gaming) bar.showPanel("previous")
                } catch (e) {}      // the wizard's turn: nothing was said
            }
        }
    }

    // Blur and animations switched off in the performance center stay off over a reload of Hyprland's config
    function applyEffects() {
        if (!gaming && !(ShellConfig.blur && ShellConfig.animations)) Quickshell.execDetached(Hypr.effectsCommand(ShellConfig.blur, ShellConfig.animations))
    }
    readonly property string effects: ShellConfig.blur + " " + ShellConfig.animations
    onEffectsChanged: if (!gaming) { if (ShellConfig.blur && ShellConfig.animations) Quickshell.execDetached(["hyprctl", "reload"]); else effectsSoon.restart() }
    Timer { id: effectsSoon; interval: 50; onTriggered: if (ShellConfig.blur || ShellConfig.animations) Quickshell.execDetached(["hyprctl", "reload"]); else bar.applyEffects() }
    Connections {
        target: Hyprland
        function onRawEvent(event) { if (event.name === "configreloaded") bar.applyEffects() }
    }

    // Left alone: lock, and turn the screens off until something moves. A playing video holds both off.
    IdleMonitor {
        enabled: ShellConfig.lockAfter > 0
        timeout: Math.max(1, ShellConfig.lockAfter) * 60
        onIsIdleChanged: if (isIdle) Quickshell.execDetached([Quickshell.shellPath("scripts/lock")])
    }
    IdleMonitor {
        enabled: ShellConfig.screenOffAfter > 0
        timeout: Math.max(1, ShellConfig.screenOffAfter) * 60
        onIsIdleChanged: Hypr.screens(!isIdle)
    }

    // Volume and mute straight from PipeWire, for the default devices.
    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource
    PwObjectTracker { objects: [bar.sink, bar.source] }
    readonly property bool sinkReady: sink !== null && sink.ready && sink.audio !== null
    readonly property int volume: sinkReady ? Math.round(sink.audio.volume * 100) : 0
    readonly property bool volumeMuted: sinkReady && sink.audio.muted
    readonly property bool micReady: source !== null && source.ready && source.audio !== null
    readonly property bool micMuted: micReady ? source.audio.muted : micMutedPulse
    // Virtual microphones (noise suppression, EasyEffects) come without `audio`
    // here, so those go through wpctl and pactl instead.
    readonly property bool micIndirect: source !== null && source.ready && source.audio === null
    property bool micMutedPulse: false
    onMicIndirectChanged: if (micIndirect) micQuery.running = true
    Process {
        id: micQuery
        command: ["wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@"]
        stdout: StdioCollector { onStreamFinished: bar.micMutedPulse = text.includes("MUTED") }
        property bool again: false      // something changed while it was looking
        onExited: if (again) { again = false; Qt.callLater(() => micQuery.running = true) }
    }
    Process {
        running: bar.micIndirect
        command: ["pactl", "subscribe"]
        stdout: SplitParser { onRead: data => { if (data.includes("source")) { if (micQuery.running) micQuery.again = true; else micQuery.running = true } } }
    }

    // Volume keys and other apps get the big readout. A change made on the bar
    // itself shows right there instead (VolumeWave turns into a level line), so
    // the bar never morphs away from under the pointer.
    readonly property bool adjusting: adjustTimer.running
    property Item adjusted: null            // the wave or the sun
    Timer { id: adjustTimer; interval: 1200 }
    function adjust(item) {
        adjusted = item
        adjustTimer.restart()
    }
    // Startup and a switch to another output also "change" the volume; that is not news.
    onSinkChanged: sinkSettle.restart()
    onSinkReadyChanged: sinkSettle.restart()
    Timer { id: sinkSettle; interval: 500; running: true }
    onVolumeChanged: volumeMoved()
    onVolumeMutedChanged: volumeMoved()
    function volumeMoved() {
        if (sinkReady && !sinkSettle.running) showVolume()
    }

    function showVolume() {
        if (adjusting && adjusted === volumeWave) return
        showReadout("volume")
    }
    function showReadout(name, hold) {
        if (modalOpen) return
        if (!osdOpen || panel !== name) showPanel(name)
        osdTimer.interval = hold ?? 1600
        osdTimer.restart()
    }
    function nudgeVolume(steps) {
        if (!sinkReady) return
        // Never past 100%, but a level already boosted beyond it can be lowered from there.
        const now = sink.audio.volume
        sink.audio.volume = Math.max(0, Math.min(Math.max(1, now), now + steps * ShellConfig.volumeStep / 100))
    }
    // Brightness: scrolled on the bar it shows in the sun there; keys get the big one.
    Brightness {
        id: screens
        active: ShellConfig.brightness
        onKeyPressed: bar.showReadout("brightness")
    }
    function toggleMute() {
        if (sinkReady) sink.audio.muted = !sink.audio.muted
    }

    function toggleMedia() {
        if (themeBusy) return
        if (mediaOpen) mediaOpen = false
        else showPanel("media")
    }

    function toggleSysinfo() {
        if (themeBusy) return
        if (sysinfoOpen) sysinfoOpen = false
        else showPanel("sysinfo")
    }
    // Clock click: the month calendar.
    function toggleCalendar() {
        if (themeBusy) return
        if (calendarOpen) calendarOpen = false
        else showPanel("calendar")
    }
    // Open the calendar on a specific day (an entry in the Calendar tab).
    function openCalendarAt(key) {
        if (themeBusy) return
        showPanel("calendar")
        calendar.showDate(key)
    }
    // Open the notification panel straight on its Calendar tab.
    function openCalendarEvents() {
        if (themeBusy) return
        if (!centerOpen) showPanel("notifs")
        center.showTab(1)
    }
    // The logo's dropdown: System info, App menu, Shut down…
    function toggleSysMenu() {
        if (sysMenu.opened) {
            sysMenu.close()
            return
        }
        // from a script: it hangs from the bar, so not over a game, and not next to an open panel
        if (away || themeBusy || shotOpen) return
        closePanel()
        trayPopup.close()
        sysMenu.open(logoItem.mapToItem(null, logoItem.width / 2, 0).x)
    }

    function toggleMicMute() {
        if (micReady) source.audio.muted = !source.audio.muted
        else if (micIndirect) Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"])
    }

    function toggleCenter() {
        if (themeBusy) return
        if (centerOpen) centerOpen = false
        else showPanel("notifs")
    }
    function setDnd(on) {
        dnd = on
        if (on && toastOpen) toastOpen = false
        stateFile.setText(JSON.stringify({ dnd: on }))
    }
    function notificationsJson() {
        var out = []
        for (var i = 0; i < notifications.count; i++) {
            const e = notifications.get(i)
            var picture = e.picture
            // Inline images only exist inside this process; another one gets the app icon.
            if (picture.startsWith("image://qsimage")) {
                const n = liveNotifications[e.nid]
                picture = n ? Quickshell.iconPath(n.appIcon, true) : ""
            }
            out.push({ nid: e.nid, summary: e.summary, body: e.body, picture: picture, critical: e.critical, time: e.time })
        }
        return JSON.stringify(out)
    }

    function addNotification(n, quiet) {
        n.tracked = true
        forgetNotification(n.id)    // an app replacing its own notification reuses the id
        liveNotifications[n.id] = n
        const id = n.id
        n.closed.connect(() => bar.forgetNotification(id))
        for (const changed of [n.summaryChanged, n.bodyChanged, n.imageChanged, n.appIconChanged, n.urgencyChanged, n.actionsChanged])
            changed.connect(() => bar.notificationChanged(id))
        notifications.insert(0, notificationEntry(n))
        while (notifications.count > 60) dismissNotification(notifications.get(notifications.count - 1).nid)
        if (!quiet) popToast(notifications.get(0))
    }
    function notificationEntry(n) {
        // A themed picture that doesn't exist would be drawn as a magenta checker.
        const themed = n.image.startsWith("image://icon/")
        const picture = themed ? Quickshell.iconPath(n.image.slice(13), true) : n.image
        return {
            nid: n.id,
            summary: (n.summary !== "" ? n.summary : n.appName).slice(0, 500),
            body: safeBody(n.body),
            picture: picture !== "" ? picture : Quickshell.iconPath(n.appIcon, true),
            critical: n.urgency === NotificationUrgency.Critical,
            time: Date.now(),
            actions: JSON.stringify(n.actions.filter(a => a.identifier !== "default" && a.text !== "").map(a => ({ id: a.identifier, text: a.text })))
        }
    }
    // The body is shown as markup, and an <img> in it would load any file or URL. Nested or
    // unclosed ones survive the first replace, so whatever is left of them becomes text.
    function safeBody(body) {
        return body.slice(0, 4000).replace(/<\s*img\b[^>]*>/gi, "").replace(/<(?=\s*img)/gi, "&lt;")
    }
    property int toastId: 0         // the notification in the toast
    function popToast(e) {
        // Do not disturb only silences the popup; an open panel is never interrupted.
        if (dnd || modalOpen) return
        // the same one with new text changes in place
        toastSlot.wake().show(e.summary, e.body, e.critical, toastOpen && morph > 0.5 && toastId !== e.nid)
        toastId = e.nid
        showPanel("toast")
        if (!toast?.hovered) toastTimer.restart()
    }
    // An app replacing its own notification gets no new one: the one that is here changes, one
    // property at a time.
    property var changedNotifications: ({})
    function notificationChanged(id) {
        changedNotifications[id] = true
        Qt.callLater(refreshNotifications)
    }
    function refreshNotifications() {
        const ids = Object.keys(changedNotifications)
        changedNotifications = {}
        for (const id of ids) {
            const n = liveNotifications[id]
            var at = 0
            while (at < notifications.count && notifications.get(at).nid !== n?.id) at++
            if (!n || at === notifications.count) continue
            if (at > 0) notifications.move(at, 0, 1)
            notifications.set(0, notificationEntry(n))
            const entry = notifications.get(0)
            // a progress bar counting up announces itself once, and doesn't hold its toast open
            if (n.hints.value === undefined) popToast(entry)
            else if (toastOpen && toastId === n.id) toast?.show(entry.summary, entry.body, entry.critical, false)
        }
    }
    // A notice from the calendar (a marked day has arrived): it goes into the
    // notification history like any other, and pops a toast unless a panel is open.
    property int localNotificationId: 0
    function addLocalNotification(summary, body) {
        localNotificationId -= 1
        const id = localNotificationId
        notifications.insert(0, { nid: id, summary: summary, body: body, picture: "", critical: false, time: Date.now(), actions: "[]" })
        while (notifications.count > 60) dismissNotification(notifications.get(notifications.count - 1).nid)
        popToast(notifications.get(0))
    }
    function calendarEventDue(key, label) {
        const when = Lang.date(calendarStore.dateFor(key), "ddd d MMM")
        const text = label && label.trim() !== "" ? label.trim() : ""
        addLocalNotification(Lang.t("Calendar: ") + when, text)
    }

    function forgetNotification(id) {
        delete liveNotifications[id]
        for (var i = 0; i < notifications.count; i++) {
            if (notifications.get(i).nid === id) {
                notifications.remove(i)
                return
            }
        }
    }
    function dismissNotification(id) {
        const n = liveNotifications[id]
        if (n) n.dismiss()
        forgetNotification(id)
    }
    function activateNotification(id) {
        const n = liveNotifications[id]
        const action = n ? n.actions.find(a => a.identifier === "default") : null
        if (action) {
            action.invoke()
            centerOpen = false
        }
        dismissNotification(id)
    }
    // One of the buttons an app put on its notification.
    function invokeNotification(id, identifier) {
        const n = liveNotifications[id]
        const action = n ? n.actions.find(a => a.identifier === identifier) : null
        if (!action) return
        const stays = n.resident    // it asked to be kept after its buttons are used
        action.invoke()
        centerOpen = false
        if (!stays) dismissNotification(id)
    }
    function clearNotifications() {
        clearing.before = Date.now()
        clearing.restart()
    }

    ListModel { id: notifications }

    NotificationServer {
        id: notificationServer
        actionsSupported: true
        bodySupported: true
        bodyMarkupSupported: true
        imageSupported: true
        onNotification: n => bar.addNotification(n, n.lastGeneration)
        // Notifications kept across a config reload come back into the history.
        Component.onCompleted: trackedNotifications.values.forEach(n => bar.addNotification(n, true))
    }

    FileView {
        id: stateFile
        path: Quickshell.env("HOME") + "/.cache/quickshell-notifications.json"
        printErrors: false
        onLoaded: {
            try {
                bar.dnd = JSON.parse(text()).dnd === true
            } catch (e) {}
        }
    }

    Timer {
        id: osdTimer
        interval: 1600
        // Stays while the pointer is on it, for scrolling there
        onTriggered: {
            if (osd?.hovered || sunOsd?.hovered) restart()
            else bar.osdOpen = false
        }
    }
    Timer {
        id: toastTimer
        interval: bar.toastTimeout
        running: bar.toastOpen && !(bar.toast?.hovered ?? false)
        onTriggered: if (!bar.toast?.hovered) bar.toastOpen = false
    }
    // Clear all: cards leave one by one, top first.
    Timer {
        id: clearing
        property double before: 0    // ones that arrive meanwhile stay
        interval: 45
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            for (var i = 0; i < notifications.count; i++) {
                if (notifications.get(i).time > before) continue
                bar.dismissNotification(notifications.get(i).nid)
                return
            }
            stop()
        }
    }
    function toggleLauncher() {
        if (themeBusy) return
        if (launcherOpen) launcherOpen = false
        else showPanel("apps")
    }

    // A fresh screenshot (from scripts/screenshot) opens in the editor.
    function openShot(path) {
        if (themeBusy) return false
        shotRoom = shotHeight
        if (!shotSlot.wake().load(path)) return false
        showPanel("shot")
        return true
    }
    // After copy or save the editor glides into the confirmation pill.
    function shotExporting(kind) {
        shotDoneSlot.wake().start(kind)
        showPanel("shotdone")
        shotDoneTimer.stop()
    }
    function shotExported(ok, path) {
        if (shot && path.startsWith(shot.cacheDir + "/")) shotCopyFile = path
        shotDoneSlot.wake().finish(ok, path)
        if (!shotDoneOpen) showPanel("shotdone")
        shotDoneTimer.interval = ok ? 1700 : 3000
        shotDoneTimer.restart()
    }
    Timer {
        id: shotDoneTimer
        onTriggered: bar.closeShotDone()
    }
    // A shot that couldn't be written goes back to the editor, marks and all.
    function closeShotDone() {
        if (shotDoneOpen && shotDone?.phase === 2) showPanel("shot")
        else shotDoneOpen = false
    }
    // Nothing is left in the cache: the shot goes once the editor is closed for good
    // (not while it waits behind another panel), a copied PNG once the pill has shown it.
    readonly property bool shotInUse: shotOpen || shotParked || shotDoneOpen
    onShotInUseChanged: if (!shotInUse) Qt.callLater(() => { if (!bar.shotInUse) shot?.discard() })
    property string shotCopyFile: ""
    onShotDoneOpenChanged: if (!shotDoneOpen && shotCopyFile !== "") {
        Quickshell.execDetached(["rm", "-f", shotCopyFile])
        shotCopyFile = ""
    }

    function toggleClipboard() {
        if (themeBusy) return
        if (clipboardOpen) clipboardOpen = false
        else showPanel("clips")
    }

    function showCurrentTheme() {
        const i = themeList.findIndex(t => t.name === currentTheme)
        themeCursor = Math.max(0, i)
        rollSpring.snap()
    }
    function toggleSwitcher() {
        if (themeBusy) return
        if (switcherOpen) {
            switcherOpen = false
            return
        }
        if (!panelShown || panel !== "themes") showCurrentTheme()
        themeFailed = false
        catalogProc.running = true
        showPanel("themes")
    }
    function closeSwitcher() {
        if (!themeBusy) switcherOpen = false
    }
    function moveTheme(step) {
        if (themeBusy || !themeList.length || step === 0) return
        themeFailed = false
        if (themeList.length >= 3) themeCursor += step
        else themeCursor = Math.max(0, Math.min(themeList.length - 1, themeCursor + step))
    }
    function applyTheme() {
        if (themeBusy || !themeChoice) return
        if (themeChoice.name === currentTheme) {
            switcherOpen = false
            return
        }
        themeBusy = true
        themeFailed = false
        applyProc.command = ["python3", themeHelper, "apply", themeChoice.name]
        applyProc.running = true
    }

    Spring {
        id: morphSpring
        target: bar.panelOpen ? 1 : 0
        omega: bar.panelOpen ? 15 : 19
        zeta: bar.panelOpen ? 0.74 : 1
    }
    Spring {
        id: rollSpring
        target: bar.themeCursor
        omega: 17
        zeta: 0.8
    }

    Process {
        id: catalogProc
        command: ["python3", bar.themeHelper, "list"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text)
                    if (result.error) throw new Error(result.error)
                    const themes = result.themes.sort((a, b) => a.name.localeCompare(b.name))
                    const names = t => t.map(e => e.name + e.preview + e.video).join("|")
                    // Follow the applied theme unless the user has already rolled away from it.
                    const follow = !bar.themeChoice || bar.themeChoice.name === bar.currentTheme
                    const changed = names(themes) !== names(bar.themeList)
                    if (changed) bar.themeList = themes
                    if (changed || (follow && result.current !== bar.currentTheme)) {
                        bar.currentTheme = result.current
                        const i = themes.findIndex(t => t.name === result.current)
                        bar.themeCursor = Math.max(0, i)
                        if (changed) rollSpring.snap()
                    }
                    bar.currentTheme = result.current
                } catch (e) {
                    console.warn("theme switcher: could not load themes:", e.message)
                }
            }
        }
    }
    Process {
        id: applyProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text)
                    if (!result.ok) throw new Error(result.error || "theme switch failed")
                    bar.currentTheme = result.name
                    closeTimer.start()
                } catch (e) {
                    bar.themeFailed = true
                    console.warn("theme switcher:", e.message)
                }
                bar.themeBusy = false
            }
        }
    }
    Timer {
        id: closeTimer
        interval: 420
        onTriggered: bar.switcherOpen = false
    }

    MediaState {
        id: mediaState
        watched: bar.morph > 0.001 && bar.panel === "media"
    }

    CalendarStore {
        id: calendarStore
        onEventDue: (key, label) => bar.calendarEventDue(key, label)
    }

    WallpaperFade {}
    WallpaperPicker {
        id: papers
        fontFamily: bar.fontFamily
    }
    // The password prompt, when Hyprland's part of the shell asks for it: a process of its own took 30 MB more
    LazyLoader {
        active: Quickshell.env("GENTOOLARP_POLKIT") === "1"
        PolkitPrompt {}
    }
    RegionSelect {
        id: freeze
        hold: morphSpring.driver.running || widthSpring.driver.running || heightSpring.driver.running
        onCaptured: path => bar.openShot(path)
    }

    IpcHandler {
        target: "themes"
        function toggle(): void { bar.toggleSwitcher() }
        function close(): void { bar.closeSwitcher() }
        function next(): void { bar.moveTheme(1) }
        function prev(): void { bar.moveTheme(-1) }
        function apply(): void { bar.applyTheme() }
    }
    IpcHandler {
        target: "papers"
        function toggle(): void { if (!papers.open) { trayPopup.close(); sysMenu.close(); bar.closePanel() } papers.toggle() }
        function close(): void { papers.close() }
        function next(): void { papers.step(1) }
        function prev(): void { papers.step(-1) }
        function filter(name: string): void { papers.choose(name) }
        function search(text: string): void { papers.query = text }
        function found(): string { return papers.items.map(p => p.name).join("\n") }
        function apply(): void { papers.put(papers.items[papers.cursor]?.path) }
    }
    // For admin.py
    IpcHandler {
        target: "shell"
        function reload(): void { Qt.callLater(() => Quickshell.reload(false)) }
        // options to show but not save, as JSON; {} goes back to the saved ones
        function preview(json: string): void { try { ShellConfig.trial = JSON.parse(json) } catch (e) {} }
    }
    // For the brightness keys: up, down, or set to a percentage
    IpcHandler {
        target: "brightness"
        function up(): void { screens.nudge(1); if (screens.available) bar.showReadout("brightness") }
        function down(): void { screens.nudge(-1); if (screens.available) bar.showReadout("brightness") }
        function set(percent: int): void { screens.set(percent); if (screens.available) bar.showReadout("brightness") }
        function get(): string { return screens.available ? String(screens.level) : screens.blocked ? Lang.t("no access") : "none" }
    }
    IpcHandler {
        target: "launcher"
        function toggle(): void { bar.toggleLauncher() }
        function close(): void { bar.launcherOpen = false }
    }
    IpcHandler {
        target: "clipboard"
        function toggle(): void { bar.toggleClipboard() }
        function close(): void { bar.clipboardOpen = false }
        function clear(): void { clipsSlot.wake().clearAll() }
    }
    IpcHandler {
        target: "screenshot"
        function open(path: string): bool { return bar.openShot(path) }
        function close(): void { bar.shotParked = false; bar.shotOpen = false }
        // Frozen-screen picker: <prefix>.json plus <prefix>-<monitor>.ppm from the script.
        function select(prefix: string): bool { return freeze.start(prefix) }
        function copy(): void { if (bar.shotOpen) shot.exportAs("copy") }
        function save(): void { if (bar.shotOpen) shot.exportAs("save") }
        function expand(): void { if (bar.shotOpen) shot.toggleExpanded() }
    }
    IpcHandler {
        target: "media"
        function toggle(): void { bar.toggleMedia() }
        function open(): void { if (!bar.mediaOpen) bar.toggleMedia() }
        function close(): void { bar.mediaOpen = false }
        function playPause(): void { mediaState.toggle() }
        function next(): void { mediaState.next() }
        function prev(): void { mediaState.prev() }
    }
    IpcHandler {
        target: "audio"
        function toggle(): void { bar.toggleControl("audio") }
        function close(): void { if (bar.controlOpen === "audio") bar.controlOpen = "" }
    }
    IpcHandler {
        target: "network"
        function toggle(): void { bar.toggleControl("network") }
        function close(): void { if (bar.controlOpen === "network") bar.controlOpen = "" }
    }
    IpcHandler {
        target: "performance"
        function toggle(): void { bar.toggleControl("performance") }
        function close(): void { if (bar.controlOpen === "performance") bar.controlOpen = "" }
    }
    // Settings from before the shell: keep them or not
    IpcHandler {
        target: "previous"
        function toggle(): void { bar.toggleControl("previous") }
        function close(): void { if (bar.controlOpen === "previous") bar.controlOpen = "" }
    }
    IpcHandler {
        target: "sysinfo"
        function toggle(): void { bar.toggleSysinfo() }
        function close(): void { bar.sysinfoOpen = false }
    }
    IpcHandler {
        target: "calendar"
        function toggle(): void { bar.toggleCalendar() }
        function open(): void { if (!bar.calendarOpen) bar.toggleCalendar() }
        function close(): void { bar.calendarOpen = false }
        function next(): void { if (bar.calendarOpen) calendar.shiftMonth(1) }
        function prev(): void { if (bar.calendarOpen) calendar.shiftMonth(-1) }
        function today(): void { if (bar.calendarOpen) calendar.goToday() }
        // For scripts and testing: manage marks, open a day, force the due check.
        function mark(key: string): void { calendarStore.add(key) }
        function unmark(key: string): void { calendarStore.remove(key) }
        function select(key: string): void { bar.openCalendarAt(key) }
        function note(key: string, text: string): void { calendarStore.setNote(key, text) }
        function check(): void { calendarStore.checkDue(new Date()) }
        function clear(): void { calendarStore.clear() }
    }
    // The logo's dropdown (power actions are deliberately not exposed here)
    IpcHandler {
        target: "sysmenu"
        function toggle(): void { bar.toggleSysMenu() }
        function close(): void { sysMenu.close() }
    }
    // For scripts and testing: list tray items, open one's menu, activate one.
    IpcHandler {
        target: "tray"
        function list(): string {
            return JSON.stringify(SystemTray.items.values.map(i => ({ id: i.id, title: i.title, tooltip: i.tooltipTitle, status: i.status, hasMenu: i.hasMenu, onlyMenu: i.onlyMenu, icon: i.icon, onBar: trayIcons.inlineItems.includes(i), label: trayIcons.footerLabel(i) })))
        }
        // Run an app's bar/folder override (what its menu footer row does)
        function footer(index: int): void {
            const item = SystemTray.items.values[index]
            if (item) trayIcons.footerAction(item)
        }
        function menu(index: int): void {
            const item = SystemTray.items.values[index]
            if (item) trayPopup.openMenu(item, trayIcons.mapToItem(null, 13, 0).x)
        }
        function folder(): void { trayPopup.openFolder(trayIcons.mapToItem(null, trayIcons.width - 13, 0).x) }
        function activate(index: int): void {
            const item = SystemTray.items.values[index]
            if (item) item.activate()
        }
        function close(): void { trayPopup.close() }
    }
    IpcHandler {
        target: "notifications"
        function toggle(): void { bar.toggleCenter() }
        function open(): void { if (!bar.centerOpen) bar.toggleCenter() }       // "show" is taken by qs ipc itself
        function hide(): void { bar.centerOpen = false }
        function dnd(): void { bar.setDnd(!bar.dnd) }
        function clear(): void { bar.clearNotifications() }
        function dismiss(nid: int): void { bar.dismissNotification(nid) }
        // The history as JSON, for the lock screen's cards.
        function list(): string { return bar.notificationsJson() }
        // Open the panel on its Calendar tab.
        function calendar(): void { bar.openCalendarEvents() }
        function tab(index: int): void { notifsSlot.wake().showTab(index) }
    }

    // A grab that starts in the same moment the bar takes the keyboard is cleared
    // at once. Opening from the plain bar waits for the morph; a panel that takes
    // over from a toast or the volume readout is already past it, hence the delay.
    onModalOpenChanged: if (modalOpen) grabDelay.restart()
    Timer { id: grabDelay; interval: 200 }

    // Clicking anywhere outside the open panel dismisses it; the screenshot
    // editor stays put, so a stray click doesn't throw away the annotations.
    HyprlandFocusGrab {
        windows: [bar]
        active: trayPopup.opened && trayPopup.shown > 0.6
        onCleared: trayPopup.close()
    }
    HyprlandFocusGrab {
        windows: [bar]
        active: sysMenu.opened && sysMenu.shown > 0.6
        onCleared: sysMenu.close()
    }
    HyprlandFocusGrab {
        windows: [bar]
        active: bar.modalOpen && !bar.shotOpen && bar.morph > 0.6 && !grabDelay.running
        // while a theme is being applied the panel stays, and has to notice the next click too
        onCleared: bar.themeBusy ? grabDelay.restart() : bar.closePanel()
    }

    property string fontFamily: "JetBrainsMono Nerd Font"

    property bool colonVisible: true
    property var currentTime: new Date()
    property string currentDay: ""

    Timer {
        interval: 1000
        running: !bar.covered
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!ShellConfig.lite) colonVisible = !colonVisible
            else if (!colonVisible) colonVisible = true
            const d = new Date()
            // Nothing shows seconds: whatever hangs on the time is worked out once a minute
            if (d.getMinutes() === currentTime.getMinutes() && Math.abs(d - currentTime) < 60000 && currentDay !== "") return
            currentTime = d
            const day = Qt.formatDate(d, "yyyy-MM-dd")
            if (day !== currentDay) {
                currentDay = day
                calendarStore.checkDue(d)
            }
        }
    }

    SystemStats {
        id: stats
        active: ShellConfig.stats && !bar.away && !bar.covered || bar.controlOpen === "performance"
        interval: bar.controlOpen === "performance" ? 1000 : 2000
    }

    // Desktop audio levels for the volume wave
    Process {
        id: cavaProc
        command: ["cava", "-p", Quickshell.shellPath("cava.conf")]
        running: wanted
        // in game mode only while something shows it
        readonly property bool wanted: !bar.gaming && !bar.covered && !ShellConfig.lite || bar.mediaOpen || bar.controlOpen === "audio" || bar.osdOpen && bar.panel === "volume"
        onWantedChanged: { running = wanted; if (!wanted) bar.audioLevels = [] }
        stdout: SplitParser {
            property string last: ""
            onRead: data => {
                if (data === last && bar.audioLevels.length) return       // a held or silent frame draws nothing new
                last = data
                var silent = true
                const levels = data.split(";").slice(0, 10).map(v => {
                    const level = parseInt(v) / 100 || 0
                    if (level > 0) silent = false
                    return level
                })
                // Silence arrives sixty times a second too; only the first frame of it is news.
                if (!silent || bar.loudness > 0) bar.audioLevels = levels
            }
        }
        onStarted: cavaRestart.since = Date.now()
        onExited: { bar.audioLevels = []; if (wanted) cavaRestart.start() }
    }
    // Comes back after an audio server restart; waits longer each time if it keeps dying.
    Timer {
        id: cavaRestart
        property double since: 0
        property int wait: 3000
        interval: wait
        onTriggered: {
            wait = Date.now() - since > 30000 ? 3000 : Math.min(60000, wait * 2)
            cavaProc.running = cavaProc.wanted
        }
    }

    // Tooltip: a small glass pill that drops out under the hovered part of the bar
    // (outside the input mask, so it never catches the pointer). Tray icons bring
    // their app's name; anything else on the bar with `hovered` and `hint` its hint.
    property Item hintItem: null
    component Hint: Connections {
        required property Item item
        target: item
        function onHoveredChanged() {
            if (item.hovered) bar.hintItem = item
            else if (bar.hintItem === item) bar.hintItem = null
        }
    }
    Item {
        id: tip
        readonly property Item target: bar.adjusting ? bar.adjusted : ShellConfig.tooltips ? trayIcons.hoverIcon ?? bar.hintItem : null
        readonly property string wanted: target === null ? ""
            : target === trayIcons.hoverIcon ? trayIcons.nameOf(trayIcons.hoverItem) : (target.hint ?? "")
        property bool shown: false
        property string label: ""            // kept while the pill fades out
        property real centre: 0
        onWantedChanged: if (wanted !== "") label = wanted
        onTargetChanged: {
            if (target === null) {
                tipDelay.stop()
                shown = false
                return
            }
            centre = target.mapToItem(null, target.width / 2, 0).x
            if (bar.adjusting) shown = true  // feedback, so no delay
            else if (!shown) tipDelay.restart()
        }
        Connections {
            target: bar
            function onAdjustingChanged() { if (bar.adjusting) tip.shown = true }
        }
        Timer {
            id: tipDelay
            interval: 140                // along with the pop of what it is about
            onTriggered: tip.shown = tip.target !== null && tip.wanted !== ""
        }
        readonly property bool visibleNow: shown && !bar.panelShown && !trayPopup.opened && !sysMenu.opened

        width: tipText.implicitWidth + 26
        height: 26
        x: Math.max(4, Math.min(bar.width - width - 4, centre - width / 2))
        y: bar.barHeight + (visibleNow ? 8 : 2)
        opacity: visibleNow ? 1 : 0
        scale: visibleNow ? 1 : 0.85
        visible: opacity > 0.01
        transformOrigin: Item.Top
        Behavior on x { enabled: tip.visible; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutBack } }

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Theme.colors.barBackground ?? Theme.colors.barAccent
            opacity: (Theme.colors.barBackgroundOpacity ?? 0.4) + 0.2
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.14)
        }
        Text {
            id: tipText
            anchors.centerIn: parent
            text: tip.label
            textFormat: Text.PlainText
            color: Theme.colors.textPrimary ?? "#ffffff"
            font.pixelSize: 11
        }
    }

    // Tray dropdown: app menus and the tray folder, in a glass card under the icon
    TrayPopup {
        id: trayPopup
        anchors.fill: parent
        z: 10
        tray: trayIcons
        fontFamily: bar.fontFamily
        topY: bar.barHeight + 8
    }

    // Logo dropdown: System info, App menu, and the expanding Shut down… rows
    SystemMenu {
        id: sysMenu
        anchors.fill: parent
        z: 10
        fontFamily: bar.fontFamily
        topY: bar.barHeight + 8
        onSystemInfo: {
            logo.popOnReturn = true
            bar.showPanel("sysinfo")
        }
        onAppMenu: {
            logo.popOnReturn = true
            bar.showPanel("apps")
        }
        onPerformance: {
            logo.popOnReturn = true
            bar.showPanel("performance")
        }
        onPrevious: {
            logo.popOnReturn = true
            bar.showPanel("previous")
        }
    }

    // Bar shape: full-width strip that morphs into a centred panel (theme switcher,
    // app launcher, clipboard history, notification center or notification toast)
    ClippingRectangle {
        id: shape
        color: "transparent"
        radius: 22 + 10 * Math.min(1, bar.morph)

        readonly property real panelWidth: widthSpring.value
        readonly property real panelHeight: heightSpring.value
        // Panel contents fade in over the second half of the morph.
        readonly property real contentShown: Math.max(0, Math.min(1, (bar.morph - 0.3) / 0.6))

        Spring {
            id: widthSpring
            target: bar.slots[bar.panel].wide
            omega: 17
        }
        Spring {
            id: heightSpring
            target: bar.slots[bar.panel].tall
            omega: 17
        }

        component PanelSlot: Loader {
            id: slot
            property bool chosen: false     // the panel the bar is, or was last
            property bool busy: false       // needed out of sight too
            property bool swells: false     // grows a little along with the bar
            // the size the bar takes for it
            property real wide: item ? item.implicitWidth : 300
            property real tall: item ? item.implicitHeight : 100
            readonly property real mix: Math.max(0, fade.value)     // they crossfade when switching
            readonly property bool needed: busy || bar.panelShown && (chosen || mix > 0.001)

            active: false
            anchors.horizontalCenter: parent.horizontalCenter
            transformOrigin: Item.Top
            scale: swells ? 0.9 + 0.1 * bar.morph : 1
            opacity: shape.contentShown * mix
            visible: bar.morph > 0.001 && mix > 0.001

            function wake() {
                active = true
                if (!needed) linger.restart()
                return item
            }
            function snap() { fade.snap() }
            onNeededChanged: if (needed) linger.stop(); else linger.restart()
            Spring { id: fade; target: slot.chosen ? 1 : 0; omega: 20; zeta: 1 }
            // opened again soon after, it is still there
            Timer { id: linger; interval: 15000; onTriggered: if (!slot.needed) { slot.active = false; sweep.restart() } }
        }
        // what a panel leaves behind goes at once, not at some later time
        Timer { id: sweep; interval: 1000; onTriggered: gc() }

        // without a bar to grow out of, panels drop in from above
        width: bar.away ? panelWidth : bar.width + (panelWidth - bar.width) * bar.morph
        height: bar.away ? panelHeight : bar.barHeight + (panelHeight - bar.barHeight) * bar.morph
        x: (bar.width - width) / 2
        y: bar.away ? -(panelHeight + 12) * (1 - bar.morph) : 0
        focus: true

        Keys.enabled: bar.switcherOpen || bar.centerOpen
        Keys.onPressed: event => {
            event.accepted = true
            if (bar.centerOpen) {
                if (event.key === Qt.Key_Escape) bar.centerOpen = false
                else event.accepted = false
                return
            }
            switch (event.key) {
            case Qt.Key_Escape: bar.closeSwitcher(); break
            case Qt.Key_Left: case Qt.Key_Up: case Qt.Key_H: case Qt.Key_K: bar.moveTheme(-1); break
            case Qt.Key_Right: case Qt.Key_Down: case Qt.Key_L: case Qt.Key_J: case Qt.Key_Tab: bar.moveTheme(1); break
            case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: bar.applyTheme(); break
            default: event.accepted = false
            }
        }

        // Background, tinted towards the theme under the cursor while open
        Rectangle {
            anchors.fill: parent
            color: bar.switcherOpen && bar.themeChoice
                   ? (bar.themeChoice.colors.barBackground ?? bar.themeChoice.colors.barAccent)
                   : (Theme.colors.barBackground ?? Theme.colors.barAccent)
            opacity: (Theme.colors.barBackgroundOpacity ?? 0.4) + 0.12 * Math.min(1, bar.morph)
            radius: shape.radius
            Behavior on color { ColorAnimation { duration: 380; easing.type: Easing.OutCubic } }
        }
        // The control panels have small text: darker glass, whatever the wallpaper behind it
        Rectangle {
            anchors.fill: parent
            color: Qt.darker(SettingsUi.bgTint, 1.6)
            opacity: 0.5 * Math.min(1, bar.morph) * controlShade.value
            visible: opacity > 0
            radius: shape.radius
            Spring { id: controlShade; omega: 14; target: ["audio", "network", "performance", "previous"].includes(bar.panel) ? 1 : 0 }
        }

        MouseArea {
            property real travel: 0
            anchors.fill: parent
            enabled: bar.switcherOpen
            onWheel: event => {
                travel += event.angleDelta.y !== 0 ? event.angleDelta.y : -event.angleDelta.x
                const steps = travel > 0 ? Math.floor(travel / 120) : Math.ceil(travel / 120)
                travel -= steps * 120
                bar.moveTheme(-steps)
            }
        }

        PanelSlot {
            id: themesSlot
            chosen: bar.panel === "themes"
            swells: true
            wide: Math.min(bar.width - 96, (item?.implicitWidth ?? 600) + 68)
            tall: (item?.implicitHeight ?? 300) + 56
            sourceComponent: ThemeCarousel {
                width: themesSlot.wide
                height: themesSlot.tall
                enabled: bar.switcherOpen
                reveal: bar.morph
                themes: bar.themeList
                current: bar.currentTheme
                busy: bar.themeBusy
                failed: bar.themeFailed
                position: rollSpring.value
                onPicked: step => step === 0 ? bar.applyTheme() : bar.moveTheme(step)
            }
        }

        PanelSlot {
            id: appsSlot
            chosen: bar.panel === "apps"
            swells: true
            wide: Math.min(bar.width - 96, item?.implicitWidth ?? 600)
            sourceComponent: AppLauncher {
                maxWidth: bar.screen ? bar.screen.width - 120 : Infinity     // before the bar has its size
                width: appsSlot.wide
                height: implicitHeight
                enabled: bar.launcherOpen
                reveal: bar.morph
                fontFamily: bar.fontFamily
                onDismissed: bar.launcherOpen = false
            }
        }

        PanelSlot {
            id: clipsSlot
            chosen: bar.panel === "clips"
            sourceComponent: ClipboardHistory {
                width: implicitWidth
                height: shape.height
                enabled: bar.clipboardOpen
                reveal: bar.morph
                fontFamily: bar.fontFamily
                onDismissed: bar.clipboardOpen = false
            }
        }

        PanelSlot {
            id: notifsSlot
            chosen: bar.panel === "notifs"
            sourceComponent: NotificationCenter {
                width: implicitWidth
                height: shape.height
                enabled: bar.centerOpen
                reveal: bar.morph
                fontFamily: bar.fontFamily
                history: notifications
                now: bar.currentTime
                dnd: bar.dnd
                store: calendarStore
                onDndToggled: bar.setDnd(!bar.dnd)
                onCleared: bar.clearNotifications()
                onDismissed: nid => bar.dismissNotification(nid)
                onActivated: nid => bar.activateNotification(nid)
                onInvoked: (nid, identifier) => bar.invokeNotification(nid, identifier)
                onEventActivated: key => bar.openCalendarAt(key)
                onMarksCleared: calendarStore.clear()
            }
        }

        PanelSlot {
            id: toastSlot
            chosen: bar.panel === "toast"
            sourceComponent: NotificationToast {
                width: shape.width
                height: shape.height
                enabled: bar.toastOpen
                fontFamily: bar.fontFamily
                onOpened: { bar.showPanel("notifs"); bar.center.showTab(0) }
                onClosed: bar.toastOpen = false
            }
        }

        PanelSlot {
            id: volumeSlot
            chosen: bar.panel === "volume"
            swells: true
            sourceComponent: VolumeOsd {
                width: implicitWidth
                height: implicitHeight
                enabled: bar.osdOpen && bar.panel === "volume"
                fontFamily: bar.fontFamily
                volume: bar.volume
                muted: bar.volumeMuted
                loudness: bar.loudness
                levels: bar.audioLevels
                onScrolled: steps => bar.nudgeVolume(steps)
                onClicked: bar.toggleMute()
            }
        }

        PanelSlot {
            id: brightnessSlot
            chosen: bar.panel === "brightness"
            swells: true
            sourceComponent: BrightnessOsd {
                width: implicitWidth
                height: implicitHeight
                enabled: bar.osdOpen && bar.panel === "brightness"
                fontFamily: bar.fontFamily
                value: screens.level
                onScrolled: steps => {
                    screens.nudge(steps)
                    bar.showReadout("brightness")
                }
                onClicked: bar.osdOpen = false
            }
        }

        PanelSlot {
            id: mediaSlot
            chosen: bar.panel === "media"
            // Keep the progress wash and glows inside the moving glass outline.
            anchors.fill: parent
            sourceComponent: MediaPanel {
                radius: shape.radius
                enabled: bar.mediaOpen
                reveal: bar.morph
                fontFamily: bar.fontFamily
                media: mediaState
                levels: bar.audioLevels
                volume: bar.volume
                muted: bar.volumeMuted
                onScrolled: steps => bar.nudgeVolume(steps)
                onDismissed: bar.mediaOpen = false
            }
        }

        PanelSlot {
            id: sysinfoSlot
            chosen: bar.panel === "sysinfo"
            swells: true
            sourceComponent: SystemInfo {
                width: implicitWidth
                height: implicitHeight
                enabled: bar.sysinfoOpen
                reveal: shape.contentShown
                maxHeight: (bar.screen ? bar.screen.height : 1080) - 16
                fontFamily: bar.fontFamily
                onDismissed: bar.sysinfoOpen = false
            }
        }

        PanelSlot {
            id: calendarSlot
            chosen: bar.panel === "calendar"
            swells: true
            sourceComponent: Calendar {
                width: implicitWidth
                height: implicitHeight
                enabled: bar.calendarOpen
                reveal: bar.morph
                fontFamily: bar.fontFamily
                now: bar.currentTime
                store: calendarStore
                onDismissed: bar.calendarOpen = false
            }
        }

        // The editor lays itself out in the panel's gliding size, so the picture
        // follows it when the panel grows, and shrinks away into the pill.
        PanelSlot {
            id: shotSlot
            chosen: bar.panel === "shot"
            swells: true
            busy: bar.shotInUse
            sourceComponent: ScreenshotEditor {
                width: shape.panelWidth
                height: shape.panelHeight
                enabled: bar.shotOpen
                reveal: bar.morph
                fontFamily: bar.fontFamily
                // The screen reports a rounded-up scale (2 for 1.5); Hyprland knows the real one.
                pixelRatio: Hyprland.monitorFor(bar.screen)?.scale ?? 1
                maxWidth: Math.min(bar.width - 96, 2200)
                maxHeight: bar.shotHeight
                onDismissed: bar.shotOpen = false
                onExporting: kind => bar.shotExporting(kind)
                onExported: (ok, path) => bar.shotExported(ok, path)
            }
        }

        PanelSlot {
            id: shotDoneSlot
            chosen: bar.panel === "shotdone"
            busy: bar.shotDoneOpen
            sourceComponent: ShotDone {
                width: implicitWidth
                height: implicitHeight
                enabled: bar.shotDoneOpen
                fontFamily: bar.fontFamily
                onClicked: bar.closeShotDone()
            }
        }

        PanelSlot {
            id: audioSlot
            chosen: bar.panel === "audio"
            swells: true
            sourceComponent: AudioPanel {
                width: implicitWidth
                height: implicitHeight
                enabled: bar.controlOpen === "audio"
                reveal: bar.morph
                levels: bar.audioLevels
                loudness: bar.loudness
                onDismissed: bar.controlOpen = ""
            }
        }

        PanelSlot {
            id: networkSlot
            chosen: bar.panel === "network"
            swells: true
            sourceComponent: NetworkPanel {
                width: implicitWidth
                height: implicitHeight
                enabled: bar.controlOpen === "network"
                reveal: bar.morph
                onDismissed: bar.controlOpen = ""
            }
        }

        PanelSlot {
            id: performanceSlot
            chosen: bar.panel === "performance"
            swells: true
            sourceComponent: PerformancePanel {
                width: implicitWidth
                height: implicitHeight
                enabled: bar.controlOpen === "performance"
                reveal: bar.morph
                stats: bar.readings
                gaming: bar.gaming
                onGameMode: on => bar.setGaming(on, true)
                onDismissed: bar.controlOpen = ""
            }
        }

        PanelSlot {
            id: previousSlot
            chosen: bar.panel === "previous"
            swells: true
            sourceComponent: PreviousPanel {
                width: implicitWidth
                height: implicitHeight
                enabled: bar.controlOpen === "previous"
                reveal: bar.morph
                onDismissed: bar.controlOpen = ""
            }
        }

        // Status bar contents, kept at full width and dissolved as the shape closes in
        Item {
            id: barContent
            readonly property real shown: Math.max(0, 1 - bar.morph / 0.38)
            width: bar.width
            height: bar.barHeight
            anchors.horizontalCenter: parent.horizontalCenter
            transformOrigin: Item.Top
            scale: 0.96 + 0.04 * shown
            opacity: shown
            visible: shown > 0 && !bar.away

            // A click on empty bar space closes the tray or logo dropdown. Kept at
            // the bottom so the clock, tray and workspace hit areas above it keep
            // their pointing-hand cursors.
            MouseArea {
                anchors.fill: parent
                enabled: trayPopup.opened || sysMenu.opened
                onPressed: {
                    trayPopup.close()
                    sysMenu.close()
                }
            }

            // Workspace lights, centred
            Workspaces {
                anchors.centerIn: parent
                count: ShellConfig.workspaces
                onClicked: {
                    trayPopup.close()
                    sysMenu.close()
                }
            }

            // Clock, beside the logo: time and date in one plain line. Click it
            // to open the month calendar.
            Item {
                id: clock
                readonly property bool hovered: clockMouse.containsMouse
                readonly property string hint: Lang.t("Calendar")
                Hint { item: clock }
                scale: hovered ? 1.06 : 1
                Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 } }
                anchors.left: parent.left
                anchors.leftMargin: 46
                anchors.verticalCenter: parent.verticalCenter
                width: clockRow.implicitWidth
                Behavior on width { enabled: turnOver.running; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                height: clockRow.implicitHeight

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -8
                    radius: 10
                    color: Qt.rgba(1, 1, 1, 0.08)
                    opacity: clockMouse.containsMouse ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 150 } }
                }

                Row {
                    id: clockRow
                    spacing: 12

                    component ClockText: Text {
                        color: Theme.colors.textPrimary
                        font.pixelSize: 12
                        font.family: fontFamily
                    }

                    // changing between 12 and 24 hours dips out of sight for a moment
                    property bool day24: true
                    readonly property bool wanted24: ShellConfig.clock24h
                    onWanted24Changed: if (day24 !== wanted24) turnOver.restart()
                    Component.onCompleted: day24 = wanted24
                    SequentialAnimation {
                        id: turnOver
                        ParallelAnimation {
                            NumberAnimation { target: clockRow; property: "opacity"; to: 0; duration: 130; easing.type: Easing.InQuad }
                            NumberAnimation { target: clockRow; property: "y"; to: -6; duration: 130; easing.type: Easing.InQuad }
                        }
                        ScriptAction { script: { clockRow.day24 = clockRow.wanted24; clockRow.y = 6 } }
                        ParallelAnimation {
                            NumberAnimation { target: clockRow; property: "opacity"; to: 1; duration: 220; easing.type: Easing.OutCubic }
                            NumberAnimation { target: clockRow; property: "y"; to: 0; duration: 320; easing.type: Easing.OutBack }
                        }
                    }

                    Row {
                        ClockText { text: clockRow.day24 ? Qt.formatDateTime(currentTime, "HH") : String(currentTime.getHours() % 12 || 12) }
                        ClockText {
                            text: ":"
                            // at once: a fade keeps the bar and the blur behind it drawing for a third of the time
                            opacity: colonVisible ? 1.0 : 0.3
                        }
                        ClockText { text: Qt.formatDateTime(currentTime, "mm") + (clockRow.day24 ? "" : currentTime.getHours() < 12 ? " AM" : " PM") }
                    }
                    ClockText { text: Lang.date(currentTime, "ddd d MMM") }
                }

                MouseArea {
                    id: clockMouse
                    anchors.fill: parent
                    anchors.margins: -8
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: bar.toggleCalendar()
                }
            }

            // System tray, after the clock: up to four icons, the rest in a folder
            Rectangle {
                id: trayDivider
                anchors.left: clock.right
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                width: 1
                height: 14
                color: Theme.colors.dividerColor
                opacity: trayIcons.count ? 0.2 : 0
                Behavior on opacity { NumberAnimation { duration: 250 } }
            }
            TrayIcons {
                id: trayIcons
                anchors.left: trayDivider.right
                anchors.leftMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                folderOpen: trayPopup.opened && trayPopup.stack.length > 0 && trayPopup.stack[0].kind === "folder"
                onMenuRequested: (item, x) => { sysMenu.close(); trayPopup.openMenu(item, x) }
                onFolderRequested: x => { sysMenu.close(); trayPopup.openFolder(x) }
            }

            component Divider: Rectangle {
                implicitWidth: 1
                implicitHeight: 14
                Layout.alignment: Qt.AlignVCenter
                color: Theme.colors.dividerColor ?? "#ffffff"
                opacity: 0.2
            }

            RowLayout {
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6

                // Distro logo: opens the dropdown (System info, App menu, Settings, Shut down…)
                Item {
                    id: logoItem
                    readonly property bool hovered: logoMouse.containsMouse
                    readonly property string hint: Lang.t("Menu")
                    Hint { item: logoItem }
                    implicitWidth: 18
                    implicitHeight: 18
                    Layout.alignment: Qt.AlignVCenter

                    Item {
                        id: logo
                        anchors.fill: parent
                        Image {
                            anchors.fill: parent
                            source: Distro.picture
                            sourceSize.width: 36
                            sourceSize.height: 36
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            onStatusChanged: if (status === Image.Error) { const bad = Distro.picture; Qt.callLater(() => Distro.broken = Distro.broken.concat(bad)) }
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: Distro.picture === ""
                            text: Distro.glyph
                            color: Theme.colors.textPrimary ?? "#ffffff"
                            font.family: bar.fontFamily
                            font.pixelSize: 17
                        }
                        property real bump: 1
                        // Set by a click; the logo pops again when the bar comes back
                        property bool popOnReturn: false
                        scale: logoMouse.pressed ? 0.75 : logoMouse.containsMouse || sysMenu.opened ? 1.15 : 1
                        // The pop runs on its own transform so the scale Behavior doesn't smear it
                        transform: Scale { origin.x: logo.width / 2; origin.y: logo.height / 2; xScale: logo.bump; yScale: logo.bump }
                        Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutBack; easing.overshoot: 3 } }
                    }

                    MouseArea {
                        id: logoMouse
                        anchors.fill: parent
                        anchors.margins: -6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            logoPop.restart()
                            bar.toggleSysMenu()
                        }
                    }
                    // Click pop: swell past full size, then settle, inside the bar as it
                    // fades away. Same timing as the workspace dots' pop.
                    SequentialAnimation {
                        id: logoPop
                        NumberAnimation { target: logo; property: "bump"; to: 1.35; duration: 90; easing.type: Easing.OutQuad }
                        NumberAnimation { target: logo; property: "bump"; to: 1; duration: 340; easing.type: Easing.OutBack; easing.overshoot: 3 }
                    }
                    Connections {
                        target: barContent
                        function onVisibleChanged() {
                            if (!barContent.visible || !logo.popOnReturn) return
                            logo.popOnReturn = false
                            logoPop.restart()
                        }
                    }
                }

                Divider {}

                Item { Layout.fillWidth: true }

                // Readings. A narrow screen drops the least telling ones first, so
                // they never run into the workspaces.
                Reveal {
                    shown: ShellConfig.statMemory && bar.width > 1100
                    StatPill {
                        id: ramPill
                        onClicked: bar.toggleControl("performance")
                        text: "RAM " + stats.memory + "%"
                        hint: stats.memoryUsed.toFixed(1) + " / " + stats.memoryTotal.toFixed(1) + " GiB"
                        color: Theme.colors.ramPill ?? Theme.colors.skyBlue
                        glow: Theme.colors.ramGlow ?? Theme.colors.skyBlue
                        Hint { item: ramPill }
                    }
                    Divider { anchors.verticalCenter: parent.verticalCenter }
                }
                Reveal {
                    shown: ShellConfig.statCpu && bar.width > 1200
                    StatPill {
                        id: cpuPill
                        onClicked: bar.toggleControl("performance")
                        text: "CPU " + stats.cpu + "%"
                        hint: Lang.t("Processor load")
                        color: stats.cpu > 80 ? Theme.colors.critRed : stats.cpu > 50 ? Theme.colors.warnYellow : Theme.colors.pillTeal
                        glow: stats.cpu > 80 ? Theme.colors.critRed : stats.cpu > 50 ? Theme.colors.warnYellow : Theme.colors.goodGreen
                        Hint { item: cpuPill }
                    }
                    Divider { anchors.verticalCenter: parent.verticalCenter }
                }
                Reveal {
                    shown: ShellConfig.statTemp && stats.hasTemp && bar.width > (batteryPart.shown ? 1480 : 1320)
                    StatPill {
                        id: tempPill
                        onClicked: bar.toggleControl("performance")
                        text: stats.temperature + "°C"
                        hint: Lang.t("CPU temperature")
                        color: stats.temperature > 80 ? Theme.colors.critRed : stats.temperature > 70 ? Theme.colors.warnYellow : Theme.colors.pillTeal
                        glow: stats.temperature > 80 ? Theme.colors.critRed : stats.temperature > 70 ? Theme.colors.warnYellow : Theme.colors.goodGreen
                        Hint { item: tempPill }
                    }
                    Divider { anchors.verticalCenter: parent.verticalCenter }
                }
                // Laptops only; stays when the other readings are switched off
                Reveal {
                    id: batteryPart
                    // the setup wizard shows one on a computer without: "drain" runs it down and up again
                    readonly property string sample: stats.hasBattery ? "" : ShellConfig.trial.batterySample ?? ""
                    property real sampleLevel: 82
                    shown: ShellConfig.battery && (stats.hasBattery || sample !== "")
                    onSampleChanged: if (sample !== "drain") sampleLevel = 82
                    SequentialAnimation {
                        running: batteryPart.sample === "drain"
                        loops: Animation.Infinite
                        PauseAnimation { duration: 900 }
                        NumberAnimation { target: batteryPart; property: "sampleLevel"; to: 4; duration: 9000 }
                        PauseAnimation { duration: 900 }
                        NumberAnimation { target: batteryPart; property: "sampleLevel"; to: 100; duration: 2200; easing.type: Easing.InOutQuad }
                    }
                    BatteryPill {
                        id: batteryPill
                        level: batteryPart.sample ? Math.round(batteryPart.sampleLevel) : stats.battery
                        charging: !batteryPart.sample && stats.charging
                        lively: batteryPart.sample === "drain"
                        hint: Lang.t("Battery") + (batteryPart.sample || !stats.batteryState || stats.batteryState === "Unknown" ? "" : ", " + Lang.lower(Lang.t(stats.batteryState)))
                        Hint { item: batteryPill }
                    }
                    Divider { anchors.verticalCenter: parent.verticalCenter }
                }

                // Brightness, when a screen here can be controlled
                Reveal {
                    shown: screens.available
                    leftPadding: 4
                    gap: 6
                    SunDot {
                        id: sunDot
                        brightness: screens.level
                        onHoveredChanged: if (hovered) screens.refresh()
                        onScrolled: steps => {
                            bar.adjust(sunDot)
                            screens.nudge(steps)
                        }
                        onClicked: bar.showReadout("brightness", 3200)
                        Hint { item: sunDot }
                    }
                    Item { width: 0; height: 1 }
                    Divider { anchors.verticalCenter: parent.verticalCenter }
                }

                // Volume wave
                VolumeWave {
                    id: volumeWave
                    Layout.alignment: Qt.AlignVCenter
                    Layout.leftMargin: 6
                    Layout.rightMargin: 4
                    adjusting: bar.adjusting && bar.adjusted === volumeWave
                    fontFamily: bar.fontFamily
                    levels: bar.audioLevels
                    volume: bar.volume
                    muted: bar.volumeMuted
                    onScrolled: steps => {
                        bar.adjust(volumeWave)
                        bar.nudgeVolume(steps)
                    }
                    onClicked: bar.toggleControl("audio")
                    onMuteClicked: {
                        bar.adjust(volumeWave)
                        bar.toggleMute()
                    }
                    onOpened: bar.toggleMedia()
                    Hint { item: volumeWave }
                }

                Divider {}

                // The network. In a file of its own: a Quickshell without Networking only misses the icon
                Loader {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.rightMargin: visible ? 4 : -6
                    visible: item?.there ?? false
                    source: "WifiIcon.qml"
                    onLoaded: {
                        wifiHint.item = item
                        item.clicked.connect(() => bar.toggleControl("network"))
                        item.rightClicked.connect(() => bar.toggleControl("network"))
                    }
                    Hint { id: wifiHint; item: micIcon }
                }

                // Microphone indicator (click toggles mute)
                StatusIcon {
                    id: micIcon
                    Layout.alignment: Qt.AlignVCenter
                    hint: micMuted ? Lang.t("Mic muted") : Lang.t("Mic on")
                    Hint { item: micIcon }
                    icon: micMuted ? "\uF131" : "\uF130"
                    tint: micMuted ? Theme.colors.critRed : Theme.colors.goodGreen
                    fontFamily: bar.fontFamily
                    onClicked: bar.toggleMicMute()
                    onRightClicked: bar.toggleMicMute()
                }

                // Notifications: bell when on, crossed bell under do not disturb.
                // Click toggles DND, right click opens the notification center.
                StatusIcon {
                    id: bellIcon
                    Layout.alignment: Qt.AlignVCenter
                    hint: bar.dnd ? Lang.t("Do not disturb") : Lang.t("Notifications")
                    Hint { item: bellIcon }
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    icon: bar.dnd ? "\uF1F6" : "\uF0F3"
                    tint: bar.dnd ? Theme.colors.critRed : Theme.colors.goodGreen
                    fontFamily: bar.fontFamily
                    onClicked: bar.setDnd(!bar.dnd)
                    onRightClicked: bar.toggleCenter()
                }
            }
        }
    }
}
